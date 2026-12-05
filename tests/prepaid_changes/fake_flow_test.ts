// G-23 (D-143, D-144, A7.3) against the local fake Stripe (tests/stripe_fake; never Stripe): an upgrade confirmed while
// the early bill's credit waits. The billing worker's own send step sends each stored command to the fake. Fake
// business, people and card only (SEC-4).
//   ZP_DB=<db> deno test --no-lock --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read fake_flow_test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import { startFakeStripe } from "../stripe_fake/fake_stripe.ts";
import { stripeClient } from "../../web/supabase/functions/_shared/stripe.ts";
import { type Rpc, sendOutboxRow } from "../../web/supabase/functions/_shared/billingWorker.ts";

type Json = Record<string, any>;
const DB = Deno.env.get("ZP_DB") ?? "";
if (!/^zp[cde]_[a-z0-9_]*$/.test(DB)) throw new Error("REFUSED: this test runs only on a zpc_, zpd_ or zpe_ test database");
const PG_HOST = Deno.env.get("ZPG_HOST") ?? "/var/lib/postgresql/zella-sec", PG_PORT = Deno.env.get("ZPG_PORT") ?? "55433";
if (!/^\/[A-Za-z0-9/._-]+$/.test(PG_HOST) || !/^[0-9]{1,5}$/.test(PG_PORT)) throw new Error("REFUSED: ZPG_HOST must be a local socket directory");
const psql = async (db: string, text: string) => {
  const out = await new Deno.Command("psql", { args: ["-h", PG_HOST, "-p", PG_PORT, "-U", "postgres", "-d", db, "-qtAX", "-v", "ON_ERROR_STOP=1", "-c", text] }).output();
  if (!out.success) throw new Error(new TextDecoder().decode(out.stderr));
  return new TextDecoder().decode(out.stdout).trim();
};
// the isolated test server only (the same check as tests/lib/isolated_guard.sh)
const dir = await psql("postgres", "select case when inet_server_addr() is null then current_setting('data_directory') end");
if (dir !== "/var/lib/postgresql/zella-sec/data") throw new Error("REFUSED: not the isolated test server");
const sql = (text: string) => psql(DB, text);
const lit = (v: unknown) => `$j$${JSON.stringify(v).replaceAll("$j$", "")}$j$::jsonb`;

const fake = startFakeStripe();
const stripe = stripeClient({ secretKey: "sk_test_prepaid_bills", baseUrl: fake.url });
const rpc: Rpc = (fn, args) => {
  if (fn !== "zella_billing_outbox_result") throw new Error(`not in this test's worker: ${fn}`);
  return sql(`select public.zella_billing_outbox_result((a->>'p_id')::uuid, (a->>'p_ok')::boolean, a->>'p_stripe_id', a->'p_response', a->>'p_error',
              (a->>'p_retryable')::boolean, (a->>'p_conflict')::boolean, (a->>'p_attempt')::int) from (select ${lit(args)} a) s`);
};
// sends every waiting command of the business to the fake Stripe, oldest first, until none is left
async function work(biz: string) {
  for (let round = 0; round < 12; round++) {
    const ids = (await sql(`select string_agg(id::text, ',' order by created_at) from public.billing_outbox where business_id = '${biz}' and status = 'pending'`)).split(",").filter(Boolean);
    if (!ids.length) return;
    for (const id of ids) {
      const rows = JSON.parse(await sql(`select coalesce(jsonb_agg(to_jsonb(t)), '[]') from public.zella_billing_outbox_claim(1, '${id}') t`)) as Json[];
      if (rows[0]) await sendOutboxRow(rpc, stripe, rows[0] as any);
    }
  }
}
let evn = 0;
// an event for a Stripe object: the object is fetched from the fake (fetch before grant) and applied
async function deliver(type: string, id: string): Promise<string> {
  const obj = await stripe.get(`/v1/invoices/${id}`, { expand: ["payments"] });
  const ev = `evt_fake_prepaid_${++evn}`;
  await sql(`select public.zella_stripe_event_store(jsonb_build_object('id', '${ev}', 'type', '${type}', 'livemode', false, 'created', extract(epoch from now())::bigint,
             'data', jsonb_build_object('object', jsonb_build_object('id', '${id}', 'object', 'invoice'))), false)`);
  const eid = await sql(`select id from public.billing_events where external_event_id = '${ev}'`);
  await sql(`update public.billing_events set next_attempt_at = now() where id = '${eid}'`);
  return sql(`select public.zella_stripe_apply_event('${eid}', ${lit(obj)}, false)`);
}
const bill = (biz: string, col: string) => sql(`select ${col} from public.prepaid_bills where business_id = '${biz}'`);

// a business paying monthly through the fake, automatic payment off, renewal 5 days from now
async function business(name: string): Promise<{ biz: string; sub: string; customer: string }> {
  const biz = await sql(`insert into public.businesses (name, onboarding_status, timezone, industry_id) values ('${name}', 'active', 'America/Chicago',
                         (select id from public.industries where slug = 'beauty-salon')) returning id`);
  const planId = await sql(`insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
                            phone_numbers, locations, languages, idempotency_key, values_hash, created_by)
                            values ('${biz}', 1, 'apex', 'monthly', 109900, 0, 100, 100, 100, 5, 1, 1, array['en'], 'prepaid-fake-${biz}', 'h',
                            (select user_id from public.platform_admins where role = 'zella_owner' limit 1)) returning id`);
  const customer = (await stripe.post("/v1/customers", { metadata: { business_id: biz } }, `customer:${biz}`)).id as string;
  const price = (await stripe.post("/v1/prices", { unit_amount: 109900, currency: "usd", recurring: { interval: "month" }, product: "prod_fake" }, `price:${planId}`)).id as string;
  const cs = await stripe.post("/v1/checkout/sessions", { mode: "subscription", customer, ui_mode: "custom", return_url: "https://app.example.com/r", line_items: [{ price, quantity: 1 }] }, `checkout:${biz}`);
  const sub = fake.completeCheckout(cs.id as string).subscription as string;
  await stripe.post(`/v1/subscriptions/${sub}`, { collection_method: "send_invoice", days_until_due: 3 }, `autopay:${sub}:1:1`);
  const end = Number(await sql("select extract(epoch from now() + interval '5 days')::bigint"));
  const so = fake.objects.get(sub)!; so.items.data[0].current_period_start = end - 30 * 86400; so.items.data[0].current_period_end = end;
  await sql(`select public.zella_stripe_link_add('${customer}', 'customer', '${biz}', false); select public.zella_stripe_link_add('${sub}', 'subscription', '${biz}', false, 'checkout', null, null);
             select public.zella_stripe_link_add('${price}', 'price', '${biz}', false, 'plan_price', '${planId}', 109900);
             insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
             values ('${biz}', 'active', 'monthly', 'stripe', '${sub}', to_timestamp(${end - 30 * 86400}), to_timestamp(${end}),
                     jsonb_build_object('stripe_item', '${so.items.data[0].id}', 'stripe_price', '${price}', 'collection_method', 'send_invoice'));
             select public.zella_billing_open_period('${biz}', now())`);
  return { biz, sub, customer };
}

const OWNER = "d1000000-0000-0000-0000-000000000001";   // a fake person from tests/locations/lib.sh loc_people
const asOwner = (stmt: string) => sql(`begin; select set_config('request.jwt.claims', json_build_object('sub', '${OWNER}', 'role', 'authenticated', 'aal', 'aal2')::text, true) is null;
  set local role authenticated; ${stmt}; commit;`);

Deno.test("an upgrade while the credit waits: the credit is deleted first, the upgrade's invoice never carries it, and it comes back once", async () => {
  await sql("update public.platform_settings set value = 'true' where key = 'payments_live'");
  const A = await business("Test Fake Change Salon");
  await sql(`insert into public.business_members (business_id, user_id, role, status) values ('${A.biz}', '${OWNER}', 'owner', 'active')`);
  await sql("select public.zella_prepaid_bill_sweep(50)");
  await work(A.biz);
  const credit1 = await bill(A.biz, "stripe_credit_item_id");
  assertEquals(await bill(A.biz, "status || credit_status"), "openplaced");
  // a previewed upgrade to a $1,299 plan (its Price at the fake, linked to a new plan version)
  const np = await sql(`insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
      'version', p.version + 1, 'idempotency_key', 'g23f-' || p.id, 'price_cents', 129900))).* from public.business_plans p where p.business_id = '${A.biz}' order by version desc limit 1 returning id`);
  const price2 = (await stripe.post("/v1/prices", { unit_amount: 129900, currency: "usd", recurring: { interval: "month" }, product: "prod_fake" }, `price:${np}`)).id as string;
  await sql(`select public.zella_stripe_link_add('${price2}', 'price', '${A.biz}', false, 'plan_price', '${np}', 129900)`);
  const change = await sql(`insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, proration_date, preview_total_minor,
      preview_expires_at, created_by, reason) select '${A.biz}', s.id, (select id from public.business_plans where business_id = '${A.biz}' and id <> '${np}' order by version desc limit 1),
      '${np}', 'up', 'previewed', extract(epoch from now())::bigint, 3000, now() + interval '15 minutes', '${OWNER}', 'Test upgrade' from public.subscriptions s where s.business_id = '${A.biz}' returning id`);
  await asOwner(`select public.zella_owner_plan_change_confirm('${A.biz}', '${change}')`);
  const before = fake.requests.length;
  const oldInvoices = new Set([...fake.objects.values()].filter((o) => o.object === "invoice").map((o) => o.id));
  await work(A.biz);
  const sent = fake.requests.slice(before).map((r) => `${r.method} ${r.path.split("/").slice(2, 3)[0]}`);
  // the order at Stripe: the credit deleted, then the upgrade, then the credit re-created
  assertEquals(sent, ["DELETE invoiceitems", "POST subscriptions", "POST invoiceitems"]);
  assertEquals(fake.objects.has(credit1), false);
  const subInvoices = [...fake.objects.values()].filter((o) => o.object === "invoice" && !oldInvoices.has(o.id) && o.parent?.subscription_details?.subscription === A.sub);
  assertEquals(subInvoices.length, 1);   // only the upgrade's own invoice was made while the credit was away
  assert(!subInvoices[0].lines.data.some((l: Json) => l.parent?.invoice_item_details), "the upgrade's invoice carries no credit");
  const pending = [...fake.objects.values()].filter((o) => o.object === "invoiceitem" && o.amount < 0 && !o.invoice);
  assertEquals(pending.map((o) => [o.amount, o.subscription]), [[-109900, A.sub]]);   // exactly one credit, back for the bill's total
  assertEquals(await bill(A.biz, "status || credit_status || credit_r"), "openplaced1");
  // the same commands again (the worker retried): Stripe replays them, never a second credit (BIL-3)
  const row = JSON.parse(await sql(`select to_jsonb(o) from public.billing_outbox o where business_id = '${A.biz}' and kind = 'prepay_credit_r'`));
  assertEquals((await stripe.post(row.path, row.body, row.idempotency_key)).id, await bill(A.biz, "stripe_credit_item_id"));
  assertEquals([...fake.objects.values()].filter((o) => o.object === "invoiceitem" && o.amount < 0 && !o.invoice).length, 1);
  // the renewal carries exactly one credit: the re-created one, for the bill's total
  const r = fake.finalizeAndPay(fake.renew(A.sub).id);
  assertEquals(r.lines.data.filter((l: Json) => l.parent?.invoice_item_details).map((l: Json) => [l.amount, l.parent.invoice_item_details.invoice_item]),
    [[-109900, await bill(A.biz, "stripe_credit_item_id")]]);
});

Deno.test({ name: "cleanup", sanitizeOps: false, sanitizeResources: false, fn: async () => { await fake.stop(); } });
