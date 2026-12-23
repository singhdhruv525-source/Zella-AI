// The owner's money rules R1, R2 and R7 of 3 Dec 2026 against the fake Stripe (tests/stripe_fake; never Stripe). The
// billing worker's own send step (_shared/billingWorker.ts sendOutboxRow) sends each stored command to the fake and
// records its answer in the ISOLATED database that tests/extra_line_money_rules/run.sh built; invoices are fetched
// from the fake and applied through the real event pipeline. Fake business, people and card only (SEC-4).
//   ZX_DB=<db> deno test --no-lock --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read fake_flow_test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import { startFakeStripe } from "../stripe_fake/fake_stripe.ts";
import { stripeClient } from "../../web/supabase/functions/_shared/stripe.ts";
import { type Rpc, sendOutboxRow } from "../../web/supabase/functions/_shared/billingWorker.ts";

type Json = Record<string, any>;
const DB = Deno.env.get("ZX_DB") ?? "";
if (!/^zxrules[a-z0-9_]*$/.test(DB)) throw new Error("REFUSED: this test runs only on a zxrules test database");
const PG_HOST = Deno.env.get("ZPG_HOST") ?? "/var/lib/postgresql/zella-sec", PG_PORT = Deno.env.get("ZPG_PORT") ?? "55433";
if (!/^\/[A-Za-z0-9/._-]+$/.test(PG_HOST) || !/^[0-9]{1,5}$/.test(PG_PORT)) throw new Error("REFUSED: ZPG_HOST must be a local socket directory");
const psql = async (db: string, text: string) => {
  const out = await new Deno.Command("psql", { args: ["-h", PG_HOST, "-p", PG_PORT, "-U", "postgres", "-d", db, "-qtAX", "-v", "ON_ERROR_STOP=1", "-c", text] }).output();
  if (!out.success) throw new Error(new TextDecoder().decode(out.stderr));
  return new TextDecoder().decode(out.stdout).trim();
};
// the isolated test server only (the same check as tests/lib/isolated_guard.sh)
const dir = await psql("postgres", "select case when inet_server_addr() is null then current_setting('data_directory') end");
if (!["/var/lib/postgresql/zella-sec/data", "/var/lib/postgresql/zella-sec17/data"].includes(dir)) throw new Error("REFUSED: not the isolated test server");
const sql = (text: string) => psql(DB, text);
const lit = (v: unknown) => `$j$${JSON.stringify(v).replaceAll("$j$", "")}$j$::jsonb`;
// as a signed in person (code verified session)
const as = (user: string, text: string) =>
  sql(`begin; select set_config('request.jwt.claims', json_build_object('sub','${user}','role','authenticated','aal','aal2')::text, true) is null; set local role authenticated; ${text}; commit;`)
    .then((o) => o.split("\n").filter((x) => x !== "f").join("\n"));

// ZX_STATE=before runs an earlier version of the schedule, whose phases[iterations] the real Stripe refuses (sandbox, 22 Dec
// 2026): only there is the fake told to take it. On production now it refuses it, as Stripe does.
const OLD = Deno.env.get("ZX_STATE") === "before";
const fake = startFakeStripe({ oldSchedules: OLD });
const stripe = stripeClient({ secretKey: "sk_test_extra_rules", baseUrl: fake.url });
// the worker's two database calls, through psql instead of the backend's RPC endpoint
const rpc: Rpc = (fn, args) => {
  if (fn !== "zella_billing_outbox_result") throw new Error(`not in this test's worker: ${fn}`);
  return sql(`select public.zella_billing_outbox_result((a->>'p_id')::uuid, (a->>'p_ok')::boolean, a->>'p_stripe_id', a->'p_response', a->>'p_error',
              (a->>'p_retryable')::boolean, (a->>'p_conflict')::boolean, (a->>'p_attempt')::int) from (select ${lit(args)} a) s`);
};
async function claim(id: string): Promise<Json | null> {
  const rows = JSON.parse(await sql(`select coalesce(jsonb_agg(to_jsonb(t)), '[]') from public.zella_billing_outbox_claim(1, '${id}') t`)) as Json[];
  return rows[0] ?? null;
}
// sends every waiting command of the business to the fake Stripe, oldest first, until none is left
async function work(biz: string) {
  for (let round = 0; round < 10; round++) {
    const ids = (await sql(`select string_agg(id::text, ',' order by created_at) from public.billing_outbox where business_id = '${biz}' and status = 'pending'`)).split(",").filter(Boolean);
    if (!ids.length) return;
    for (const id of ids) { const row = await claim(id); if (row) await sendOutboxRow(rpc, stripe, row as any); }
  }
}
let evn = 0;
async function deliver(type: string, obj: Json): Promise<string> {
  const ev = `evt_fake_rules_${++evn}`;
  await sql(`select public.zella_stripe_event_store(jsonb_build_object('id', '${ev}', 'type', '${type}', 'livemode', false, 'created', extract(epoch from now())::bigint,
             'data', jsonb_build_object('object', jsonb_build_object('id', '${obj.id}', 'object', '${obj.object}'))), false)`);
  const id = await sql(`select id from public.billing_events where external_event_id = '${ev}'`);
  await sql(`update public.billing_events set next_attempt_at = now() where id = '${id}'`);
  return sql(`select public.zella_stripe_apply_event('${id}', ${lit(obj)}, false)`);
}
const line = (id: string, col: string) => sql(`select ${col} from public.billing_extra_lines where id = '${id}'`);

const OWNER = "d1000000-0000-0000-0000-000000000005", ZV_OWNER = "d1000000-0000-0000-0000-000000000007";
let biz = "", main = "", subId = "", customer = "";

Deno.test("setup: a business paying through the fake Stripe", async () => {
  biz = await sql(`insert into public.businesses (name, onboarding_status, timezone) values ('Test Fake Flow Spa', 'active', 'America/New_York') returning id`);
  await sql(`update public.businesses set industry_id = (select id from public.industries where slug = 'beauty-salon') where id = '${biz}';
             insert into public.business_members (business_id, user_id, role, status) values ('${biz}', '${OWNER}', 'owner', 'active');
             insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, created_by)
             values ('${biz}', 1, 'apex', 'monthly', 109900, 0, 100, 100, 100, 5, 3, 3, array['en'], 'fake-rules-plan-1', 'h', '${ZV_OWNER}')`);
  main = await sql(`select id from public.locations where business_id = '${biz}' and is_main`);
  const price = await stripe.post("/v1/prices", { currency: "usd", unit_amount: 109900, recurring: { interval: "month" }, product: "prod_fake_rules" }, "fake-rules-price-1");
  const cs = await stripe.post("/v1/checkout/sessions", { mode: "subscription", line_items: [{ price: price.id, quantity: 1 }], success_url: "https://app.example.test/ok", cancel_url: "https://app.example.test/no" }, "fake-rules-cs-1");
  const done = fake.completeCheckout(cs.id);
  const sub = fake.objects.get(done.subscription)!;
  subId = sub.id; customer = sub.customer;
  const item = sub.items.data[0];
  await sql(`select public.zella_stripe_link_add('${customer}', 'customer', '${biz}', false); select public.zella_stripe_link_add('${subId}', 'subscription', '${biz}', false, 'checkout', null, null);
             select public.zella_stripe_link_add('${price.id}', 'price', '${biz}', false, 'plan_price', (select id from public.business_plans where business_id = '${biz}' and version = 1), 109900);
             insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
             values ('${biz}', 'active', 'monthly', 'stripe', '${subId}', to_timestamp(${item.current_period_start}), to_timestamp(${item.current_period_end}),
                     jsonb_build_object('stripe_item', '${item.id}', 'stripe_price', '${price.id}'));
             select public.zella_billing_open_period('${biz}', now());
             update public.platform_settings set value = 'true' where key = 'payments_live'`);
  assertEquals(sub.status, "active");
});

// asks for an extra number, approves it and gets Stripe's (the fake's) amount; returns the line id
async function quoted(reason: string): Promise<string> {
  const id = JSON.parse(await as(OWNER, `select public.zella_extra_number_request('${biz}', '${main}', '${reason}')`)).line_id;
  await as(ZV_OWNER, `select public.zella_extra_line_decide('${id}', true, 'Owner approves')`);
  await work(biz);
  assertEquals(await line(id, "status"), "previewed");
  return id;
}
const confirm = async (id: string) =>
  JSON.parse(await as(OWNER, `select public.zella_owner_extra_line_confirm('${biz}', '${id}', ${await line(id, "proration_date")})`));

Deno.test("R1 R2: cancelled while the update is on its way; the invoice Stripe makes for it is voided at once", async () => {
  fake.setCard(customer, "auth");   // the bank wants the owner to confirm: the invoice stays open
  const id = await quoted("Front desk line");
  assertEquals((await confirm(id)).changed, true);
  const upd = await sql(`select id from public.billing_outbox where kind = 'extra_update' and local_id = '${id}'`);
  const row = await claim(upd);                                   // the worker has it, Stripe hasn't answered yet
  assert(row);
  assertEquals(JSON.parse(await as(OWNER, `select public.zella_owner_extra_line_cancel('${biz}', '${id}')`)).status, "cancelled");
  await sendOutboxRow(rpc, stripe, row as any);                  // Stripe's answer arrives: an open invoice for the cancelled line
  const sub = fake.objects.get(subId)!, inv = fake.objects.get(sub.latest_invoice)!;
  assertEquals(inv.parent.subscription_details.metadata.zella_extra_attempt, `${id}:1`, "R1: Stripe's invoice carries the attempt key");
  assertEquals(inv.status, "open");
  assertEquals(await sql(`select idempotency_key from public.billing_outbox where kind = 'extra_void' and local_id = '${id}'`), `extra_void:${id}:${inv.id}`);
  await work(biz);                                                // the void goes to the fake Stripe
  assertEquals(fake.objects.get(inv.id)!.status, "void", "R2: voided at Stripe, it can't be paid");
  assertEquals(await line(id, "status || ',' || stripe_invoice_id"), `cancelled,${inv.id}`);
  assertEquals(sub.items.data.length, 1, "nothing was added to the subscription");
  fake.setCard(customer, "ok");
});

Deno.test("R1 R7: two paid extras; releasing one during a scheduled downgrade takes it out of the next phase", async () => {
  const a = await quoted("Second line");
  await confirm(a); await work(biz);
  let sub = fake.objects.get(subId)!;
  const invA = fake.objects.get(sub.latest_invoice)!;
  assertEquals(invA.status, "paid");
  assertEquals(await deliver("invoice.paid", await stripe.get(`/v1/invoices/${invA.id}`)), "applied");
  assertEquals(await line(a, "status"), "active", "R1: the current attempt's invoice is granted");
  const b = await quoted("Third line");
  await confirm(b); await work(biz);
  sub = fake.objects.get(subId)!;
  assertEquals(await deliver("invoice.paid", await stripe.get(`/v1/invoices/${sub.latest_invoice}`)), "applied");
  assertEquals(await line(b, "status"), "active");
  const extraPrice = await line(a, "stripe_price");
  const extraItem = () => fake.objects.get(subId)!.items.data.find((x: Json) => x.price.id === extraPrice);
  assertEquals(Number(extraItem()?.quantity), 2, "Stripe's item has the 2 paid extras");

  // a sign-up add-on Stripe bills on the same subscription (audit S1): it must stay through the downgrade
  const addon = await stripe.post("/v1/prices", { currency: "usd", unit_amount: 2000, recurring: { interval: "month" }, product: "prod_fake_rules" }, "fake-rules-price-addon");
  if (!OLD) {
    const first = sub.items.data[0];
    sub.items.data.push({ ...first, id: "si_fake_addon", price: fake.objects.get(addon.id), quantity: 1 });
    await sql(`with c as (insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
                 select '${biz}', id, 'pay', 'paid', 1000, 0, 'fake-rules-checkout' from public.business_plans where business_id = '${biz}' and version = 1 returning id),
               a as (insert into public.billing_checkout_plan_addons (checkout_id, business_id, addon_code, catalog_version, quantity, unit_minor, billing_interval)
                 select id, '${biz}', 'extra_user', 'v-test', 1, 2000, 'monthly' from c returning id)
               select public.zella_stripe_link_add('${addon.id}', 'price', '${biz}', false, 'plan_addon_price', id, 2000) from a`);
  }
  // a downgrade, scheduled the way zella_stripe_after_schedule does it: both phases list the active extras
  const p2 = await stripe.post("/v1/prices", { currency: "usd", unit_amount: 59900, recurring: { interval: "month" }, product: "prod_fake_rules" }, "fake-rules-price-2");
  const ch = await sql(`insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, created_by)
             values ('${biz}', 2, 'apex', 'monthly', 59900, 0, 100, 100, 100, 5, 3, 3, array['en'], 'fake-rules-plan-2', 'h', '${ZV_OWNER}');
             select public.zella_stripe_link_add('${p2.id}', 'price', '${biz}', false, 'plan_price', (select id from public.business_plans where business_id = '${biz}' and version = 2), 59900);
             insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, reason)
             select '${biz}', s.id, (select id from public.business_plans where business_id = '${biz}' and version = 1), (select id from public.business_plans where business_id = '${biz}' and version = 2),
                    'down', 'preparing', 'Fewer calls now' from public.subscriptions s where s.business_id = '${biz}' returning id`);
  const chId = ch.split("\n").pop()!;
  await sql(`select public.zella_billing_outbox_add('${biz}', 'schedule', 'downgrade:${chId}', 'POST', '/v1/subscription_schedules', jsonb_build_object('from_subscription', '${subId}'), 'plan_change', '${chId}')`);
  await work(biz);
  assertEquals(await sql(`select status from public.billing_plan_changes where id = '${chId}'`), "scheduled");
  const sched = [...fake.objects.values()].find((o) => o.object === "subscription_schedule" && o.subscription === subId)!;
  const qty = (phase: number) => Number(sched.phases[phase].items.find((x: Json) => x.price === extraPrice)?.quantity ?? 0);
  assertEquals([qty(0), qty(1)], [2, 2], "the schedule's phases keep both paid extras");
  const kept = () => fake.objects.get(sched.id)!.phases.map((p: Json) => p.items.some((x: Json) => x.price === addon.id));
  if (!OLD) {
    assertEquals(kept(), [true, true], "the add-on is in the current phase and in the next one");
    assert(fake.objects.get(subId)!.items.data.some((x: Json) => x.price.id === addon.id), "the add-on is still on the subscription");
  }

  const invoicesBefore = [...fake.objects.values()].filter((o) => o.object === "invoice").length;
  assertEquals(JSON.parse(await as(OWNER, `select public.zella_extra_number_release('${a}', 'Not needed any more')`)).status, "ending");
  await work(biz);
  assertEquals(Number(extraItem()?.quantity), 1, "the live subscription drops to 1");
  const after = fake.objects.get(sched.id)!;
  assertEquals([Number(after.phases[0].items.find((x: Json) => x.price === extraPrice)?.quantity), Number(after.phases[1].items.find((x: Json) => x.price === extraPrice)?.quantity)], [1, 1],
    "R7: the released extra is out of the next phase, so it can't come back");
  assertEquals(after.phases[1].items.find((x: Json) => x.price === p2.id)?.quantity, "1", "the lower plan stays in the next phase");
  assertEquals([...fake.objects.values()].filter((o) => o.object === "invoice").length, invoicesBefore, "nothing invoiced or prorated by the release");
  const upd = fake.requests.filter((r) => r.path === `/v1/subscription_schedules/${sched.id}`).pop()!;
  assertEquals(upd.body.proration_behavior, "none");
  if (!OLD) {
    assertEquals(kept(), [true, true], "releasing an extra keeps the add-on in both phases");
    const bodies = fake.requests.filter((r) => r.path.startsWith("/v1/subscription_schedules/")).map((r) => JSON.stringify(r.body));
    assert(bodies.length >= 2 && !bodies.some((b) => b.includes("iterations")), "no schedule sent has phases[iterations]");
  }
});

Deno.test({ name: "cleanup", sanitizeOps: false, sanitizeResources: false, fn: async () => { await fake.stop(); } });
