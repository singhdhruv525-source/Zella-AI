// The downgrade through the billing worker's own send step and the fake Stripe (tests/stripe_fake; never Stripe), which
// takes schedules as the sandbox did on 22 Dec 2026: phases[iterations] refused, an item left out of the current phase
// taken off the subscription. The isolated database and the business are tests/stripe_schedule_phases/run.sh's.
//   ZS_DB=<db> ZS_BIZ=<business> ZS_N=<n> ZS_OWNER=<user> deno test --no-lock --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read flow_test.ts
import { assertEquals } from "jsr:@std/assert@1";
import { startFakeStripe } from "../stripe_fake/fake_stripe.ts";
import { stripeClient } from "../../web/supabase/functions/_shared/stripe.ts";
import { type Rpc, sendOutboxRow } from "../../web/supabase/functions/_shared/billingWorker.ts";

// deno-lint-ignore no-explicit-any
type Json = Record<string, any>;
const DB = Deno.env.get("ZS_DB") ?? "", BIZ = Deno.env.get("ZS_BIZ") ?? "", N = Deno.env.get("ZS_N") ?? "", OWNER = Deno.env.get("ZS_OWNER") ?? "";
if (!/^zssp_[a-z0-9_]*$/.test(DB)) throw new Error("REFUSED: this test runs only on a zssp test database");
const PG_HOST = Deno.env.get("ZPG_HOST") ?? "/var/lib/postgresql/zella-sec", PG_PORT = Deno.env.get("ZPG_PORT") ?? "55433";
if (!/^\/[A-Za-z0-9/._-]+$/.test(PG_HOST) || !/^[0-9]{1,5}$/.test(PG_PORT)) throw new Error("REFUSED: ZPG_HOST must be a local socket directory");
const psql = async (db: string, text: string) => {
  const out = await new Deno.Command("psql", { args: ["-h", PG_HOST, "-p", PG_PORT, "-U", "postgres", "-d", db, "-qtAX", "-v", "ON_ERROR_STOP=1", "-c", text] }).output();
  if (!out.success) throw new Error(new TextDecoder().decode(out.stderr));
  return new TextDecoder().decode(out.stdout).trim();
};
const dir = await psql("postgres", "select case when inet_server_addr() is null then current_setting('data_directory') end");
if (!["/var/lib/postgresql/zella-sec/data", "/var/lib/postgresql/zella-sec17/data"].includes(dir)) throw new Error("REFUSED: not the isolated test server");
const sql = (text: string) => psql(DB, text);
const lit = (v: unknown) => `$j$${JSON.stringify(v).replaceAll("$j$", "")}$j$::jsonb`;

const fake = startFakeStripe();
const stripe = stripeClient({ secretKey: "sk_test_schedule_phases", baseUrl: fake.url });
const rpc: Rpc = (fn, args) => {
  if (fn !== "zella_billing_outbox_result") throw new Error(`not in this test's worker: ${fn}`);
  return sql(`select public.zella_billing_outbox_result((a->>'p_id')::uuid, (a->>'p_ok')::boolean, a->>'p_stripe_id', a->'p_response', a->>'p_error',
              (a->>'p_retryable')::boolean, (a->>'p_conflict')::boolean, (a->>'p_attempt')::int) from (select ${lit(args)} a) s`);
};
async function work() {
  for (let round = 0; round < 10; round++) {
    const ids = (await sql(`select string_agg(id::text, ',' order by created_at) from public.billing_outbox where business_id = '${BIZ}' and status = 'pending'`)).split(",").filter(Boolean);
    if (!ids.length) return;
    for (const id of ids) {
      const rows = JSON.parse(await sql(`select coalesce(jsonb_agg(to_jsonb(t)), '[]') from public.zella_billing_outbox_claim(1, '${id}') t`)) as Json[];
      // deno-lint-ignore no-explicit-any
      if (rows[0]) await sendOutboxRow(rpc, stripe, rows[0] as any);
    }
  }
}
const now = Math.floor(Date.now() / 1000), end = now + 86400;
const put = (o: Json) => fake.objects.set(o.id, o);
for (const [p, amount] of [[`price_A${N}`, 2000], [`price_${N}`, 49900], [`price_X${N}`, 1500]] as const) put({ id: p, object: "price", unit_amount: amount, recurring: { interval: "month" } });
put({ id: `prod_${N}`, object: "product" });
put({ id: `cus_${N}`, object: "customer", email: "billing-test@example.com" });
const SUB = `sub_${N}`;
put({ id: SUB, object: "subscription", customer: `cus_${N}`, status: "active", metadata: {}, schedule: null, cancel_at_period_end: false, collection_method: "charge_automatically",
  items: { data: [[`price_A${N}`, 1], [`price_${N}`, 1], [`price_X${N}`, 2]].map(([p, quantity], i) => ({ id: `si_${i}`, object: "subscription_item", price: fake.objects.get(p as string), quantity,
    current_period_start: now - 2500000, current_period_end: end })) } });
const items = () => fake.objects.get(SUB)!.items.data.map((i: Json) => [i.price.id, i.quantity]);
const all = [[`price_A${N}`, 1], [`price_${N}`, 1], [`price_X${N}`, 2]];

Deno.test("the fake refuses phases[iterations], as the sandbox did", async () => {
  const s = await stripe.post("/v1/subscription_schedules", { from_subscription: SUB }, "flow-probe-1") as Json;
  let refused = "";
  try {
    await stripe.post(`/v1/subscription_schedules/${s.id}`, { phases: [{ items: [{ price: `price_${N}`, quantity: 1 }], iterations: 1 }] }, "flow-probe-2");
  } catch (e) { refused = (e as { code: string }).code; }
  assertEquals(refused, "parameter_unknown");
  await stripe.post(`/v1/subscription_schedules/${s.id}/release`, {}, "flow-probe-3");
  assertEquals(items(), all);
});

Deno.test("a downgrade: scheduled, and every item stays on the subscription", async () => {
  const id = await sql(`select public.zella_plan_change_begin('${BIZ}', 'core', 'owner', 'Owner chose it in Settings', '${OWNER}') ->> 'change_id'`);
  await work();
  assertEquals(await sql(`select status from public.billing_plan_changes where id = '${id}'`), "scheduled");
  assertEquals(items(), all, "the add-on and both extras are still billed this period");
  const sched = fake.objects.get(fake.objects.get(SUB)!.schedule)!;
  const low = await sql(`select to_stripe_price from public.billing_plan_changes where id = '${id}'`);
  assertEquals(sched.phases[1].items.map((i: Json) => [i.price, Number(i.quantity)]), [[`price_A${N}`, 1], [low, 1], [`price_X${N}`, 2]]);
  // the owner keeps the plan after all: released, and the next try works
  await sql(`select public.zella_plan_change_release('${id}', 'Changed my mind', '${OWNER}')`);
  await work();
  assertEquals([await sql(`select status from public.billing_plan_changes where id = '${id}'`), fake.objects.get(SUB)!.schedule], ["cancelled", null]);
});

Deno.test("an item we don't know at Stripe: no phases sent, the schedule released, the subscription untouched", async () => {
  put({ id: "price_stranger", object: "price", unit_amount: 100, recurring: { interval: "month" } });
  fake.objects.get(SUB)!.items.data.push({ id: "si_9", object: "subscription_item", price: fake.objects.get("price_stranger"), quantity: 1, current_period_start: now - 2500000, current_period_end: end });
  const before = items();
  const id = await sql(`select public.zella_plan_change_begin('${BIZ}', 'core', 'owner', 'Owner chose it in Settings', '${OWNER}') ->> 'change_id'`);
  await work();
  assertEquals([await sql(`select status from public.billing_plan_changes where id = '${id}'`), fake.objects.get(SUB)!.schedule, items()], ["failed", null, before]);
});

Deno.test({ name: "cleanup", sanitizeOps: false, sanitizeResources: false, fn: async () => { await fake.stop(); } });
