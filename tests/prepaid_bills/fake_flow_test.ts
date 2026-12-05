// The 7-day early bill (D-138, A7.2) against the local fake Stripe (tests/stripe_fake; never Stripe). The billing
// worker's own send step (_shared/billingWorker.ts sendOutboxRow) sends each stored command to the fake and records its
// answer in the ISOLATED database tests/prepaid_bills/run.sh built; invoices are fetched from the fake and applied
// through the real event pipeline. Fake business, people and card only (SEC-4).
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

let A: { biz: string; sub: string; customer: string };

Deno.test("the early bill: invoice, item, credit, finalize at the fake Stripe, each with its own key", async () => {
  await sql("update public.platform_settings set value = 'true' where key = 'payments_live'");
  A = await business("Test Fake Prepaid Salon");
  await sql("select public.zella_prepaid_bill_sweep(50)");
  await work(A.biz);
  const inv = await bill(A.biz, "stripe_invoice_id");
  const fi = fake.objects.get(inv)!;
  assertEquals([fi.status, fi.total, fi.collection_method, fi.lines.data.length], ["open", 109900, "send_invoice", 1]);   // only its own item
  const credit = fake.objects.get(await bill(A.biz, "stripe_credit_item_id"))!;
  assertEquals([credit.amount, credit.subscription, credit.invoice], [-109900, A.sub, null]);   // pending, on our subscription
  const keys = fake.requests.filter((r) => r.key?.startsWith("prepay:")).map((r) => r.key!.split(":").pop());
  assertEquals(keys, ["invoice", "item", "credit", "finalize"]);
  assertEquals(await bill(A.biz, "status || credit_status"), "openplaced");
  assertEquals(await deliver("invoice.finalized", inv), "applied");
});

Deno.test("the same credit command again: Stripe replays it, never a second credit (BIL-3)", async () => {
  const row = JSON.parse(await sql(`select to_jsonb(o) from public.billing_outbox o where business_id = '${A.biz}' and kind = 'prepay_credit'`));
  const again = await stripe.post(row.path, row.body, row.idempotency_key);
  assertEquals(again.id, await bill(A.biz, "stripe_credit_item_id"));
  assertEquals([...fake.objects.values()].filter((o) => o.object === "invoiceitem" && o.amount < 0).length, 1);
});

Deno.test("paid early with the bill's own PaymentIntent; Stripe's renewal is $0 and opens the period", async () => {
  const inv = await bill(A.biz, "stripe_invoice_id");
  const withSecret = await stripe.get(`/v1/invoices/${inv}`, { expand: ["confirmation_secret"] });
  assert(withSecret.confirmation_secret);
  const pi = (fake.objects.get(inv)!.payments.data[0].payment.payment_intent) as string;
  fake.confirmIntent(pi);
  assertEquals(await deliver("invoice.paid", inv), "applied");
  assertEquals(await bill(A.biz, "status"), "paid");
  // Stripe renews: our pending credit lands on the renewal invoice only, which totals $0 and is paid without a charge
  const r = fake.renew(A.sub);
  const paid = fake.finalizeAndPay(r.id);
  assertEquals([paid.total, paid.status, paid.lines.data.length], [0, "paid", 2]);
  assertEquals(await deliver("invoice.paid", r.id), "applied");
  const start = Number(await bill(A.biz, "extract(epoch from period_start)::bigint"));
  assertEquals(await sql(`select extract(epoch from current_period_start)::bigint from public.subscriptions where business_id = '${A.biz}'`), String(start));
  assertEquals(await bill(A.biz, "credit_status || (granted_at is not null)"), "appliedtrue");
  assertEquals(await sql(`select count(*) from public.billing_email_intents where business_id = '${A.biz}' and dedupe_key like '%${r.id}%'`), "0");
});

Deno.test("automatic payment turned on with the bill unpaid: voided and the credit deleted at the fake; the renewal is the full price", async () => {
  const B = await business("Test Fake Prepaid Barber");
  await sql("select public.zella_prepaid_bill_sweep(50)");
  await work(B.biz);
  const inv = await bill(B.biz, "stripe_invoice_id"), credit = await bill(B.biz, "stripe_credit_item_id");
  await sql(`update public.subscriptions set metadata = metadata || '{"collection_method":"charge_automatically"}' where business_id = '${B.biz}'`);
  await work(B.biz);
  assertEquals(fake.objects.get(inv)!.status, "void");
  assertEquals(fake.objects.has(credit), false);
  assertEquals(await bill(B.biz, "status || credit_status"), "voiddeleted");
  const r = fake.renew(B.sub);
  assertEquals(fake.finalizeAndPay(r.id).total, 109900);   // Stripe charges at renewal (D-136); no credit left behind
});

Deno.test("withdrawn with its item on the draft: the draft and then its item are deleted at the fake; the renewal is the plan price only", async () => {
  const C = await business("Test Fake Prepaid Florist");
  await sql("select public.zella_prepaid_bill_sweep(50)");
  // the invoice and its item only (the credit not sent yet)
  for (const kind of ["prepay_invoice", "prepay_item"]) {
    const id = await sql(`select id from public.billing_outbox where business_id = '${C.biz}' and kind = '${kind}' and status = 'pending'`);
    const rows = JSON.parse(await sql(`select coalesce(jsonb_agg(to_jsonb(t)), '[]') from public.zella_billing_outbox_claim(1, '${id}') t`)) as Json[];
    await sendOutboxRow(rpc, stripe, rows[0] as any);
  }
  const item = await bill(C.biz, "stripe_item_id");
  assert(fake.objects.get(item)!.invoice);
  await sql(`update public.subscriptions set metadata = metadata || '{"cancel_at_period_end":false,"collection_method":"charge_automatically"}' where business_id = '${C.biz}'`);
  await work(C.biz);
  assertEquals(fake.objects.has(item), false);   // not left pending, where the renewal would charge it
  assertEquals(await bill(C.biz, "status || invoice_state || (item_deleted_at is not null)"), "voiddeletedtrue");
  const r = fake.renew(C.sub);
  assertEquals(fake.finalizeAndPay(r.id).total, 109900);   // the plan price, never plus the early bill's item
});

Deno.test("the item created at the fake but its reply lost (CodeAnt on #703): the draft is not deleted, so the item never returns to pending", async () => {
  const D = await business("Test Fake Prepaid Tailor");
  await sql("select public.zella_prepaid_bill_sweep(50)");
  const send = async (kind: string) => {
    const id = await sql(`select id from public.billing_outbox where business_id = '${D.biz}' and kind = '${kind}' and status = 'pending'`);
    const rows = JSON.parse(await sql(`select coalesce(jsonb_agg(to_jsonb(t)), '[]') from public.zella_billing_outbox_claim(1, '${id}') t`)) as Json[];
    return { id, row: rows[0] };
  };
  const i = await send("prepay_invoice"); await sendOutboxRow(rpc, stripe, i.row as any);
  const inv = await bill(D.biz, "stripe_invoice_id");
  // the item: Stripe creates it (the same request the worker sends), and the reply never comes back
  const it = await send("prepay_item");
  const made = await stripe.post(it.row.path, it.row.body, it.row.idempotency_key);
  assertEquals([fake.objects.get(made.id)!.invoice, await bill(D.biz, "coalesce(stripe_item_id, 'none')")], [inv, "none"]);
  // past Stripe's idempotency window, the outbox claim holds it as lost (no failure step runs)
  await sql(`update public.billing_outbox set first_sent_at = now() - interval '24 hours', lease_until = now() - interval '1 minute' where id = '${it.id}'`);
  await sql(`select count(*) from public.zella_billing_outbox_claim(1, '${it.id}')`);
  await sql("select public.zella_prepaid_bill_sweep(50)");
  await work(D.biz);
  assertEquals(await bill(D.biz, "status"), "failed");
  assertEquals(fake.requests.filter((r) => r.method === "DELETE" && r.path === `/v1/invoices/${inv}`).length, 0);
  assertEquals([fake.objects.get(inv)!.status, fake.objects.get(made.id)!.invoice], ["draft", inv]);   // still on the draft, never pending
  const detail = await sql(`select detail from public.platform_alerts where kind = 'prepaid_item_unknown' and business_id = '${D.biz}' and severity = 'urgent'`);
  assert(detail.includes(it.row.idempotency_key) && detail.includes(inv), detail);
});

Deno.test("the fake refuses an owner-paid invoice with no due date and leaves no invoice behind", async () => {
  const count = () => [...fake.objects.values()].filter((o) => o.object === "invoice" && o.customer === A.customer).length;
  const before = count();
  const res = await fetch(`${fake.url}/v1/invoices`, { method: "POST", headers: { authorization: "Bearer sk_test_prepaid_bills", "content-type": "application/x-www-form-urlencoded", "idempotency-key": "fake-400-no-due-date" },
    body: new URLSearchParams({ customer: A.customer, collection_method: "send_invoice" }) });
  await res.body?.cancel();
  assertEquals(res.status, 400);
  assertEquals(count(), before);
});

// Stripe's create-invoice contract (stripe-node 23.2.0 InvoiceCreateParams, OpenAPI v2602): due_date and days_until_due
// are "Valid only for invoices where collection_method=send_invoice", and collection_method defaults to
// charge_automatically (CodeAnt round 11 on #703)
Deno.test("the fake refuses due_date or days_until_due without send_invoice and leaves no invoice behind", async () => {
  const count = () => [...fake.objects.values()].filter((o) => o.object === "invoice" && o.customer === A.customer).length;
  const before = count();
  const due = String(Math.floor(Date.now() / 1000) + 86400);
  for (const [key, body] of [["fake-400-due-auto", { customer: A.customer, collection_method: "charge_automatically", due_date: due }],
                             ["fake-400-due-default", { customer: A.customer, due_date: due }],
                             ["fake-400-days-auto", { customer: A.customer, collection_method: "charge_automatically", days_until_due: "3" }]] as const) {
    const res = await fetch(`${fake.url}/v1/invoices`, { method: "POST", headers: { authorization: "Bearer sk_test_prepaid_bills", "content-type": "application/x-www-form-urlencoded", "idempotency-key": key },
      body: new URLSearchParams(body as Record<string, string>) });
    await res.body?.cancel();
    assertEquals([key, res.status], [key, 400]);
  }
  assertEquals(count(), before);
});

Deno.test({ name: "cleanup", sanitizeOps: false, sanitizeResources: false, fn: async () => { await fake.stop(); } });
