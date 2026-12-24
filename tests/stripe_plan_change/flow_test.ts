// Upgrade and downgrade end to end through the fake Stripe (never Stripe):
//   on production now: tests/stripe_e2e/run.sh; alone: tests/stripe_pipeline/flow.sh tests/stripe_plan_change/flow_test.ts --production
import { assert, assertEquals } from "jsr:@std/assert@1";
import { startFakeStripe } from "../stripe_fake/fake_stripe.ts";
import { stripeClient } from "../../web/supabase/functions/_shared/stripe.ts";
import { rpcClient, runWorkerOnce } from "../../web/supabase/functions/_shared/billingWorker.ts";
import { consentHash, consentText } from "../../web/supabase/functions/_shared/paymentConsent.js";
import { ANON_KEY, atPaymentStep, BACKEND, newBusiness, SERVER_KEY, sql, tokenFor } from "../stripe_pipeline/helpers.ts";

const SECRET = "whsec_plan_change_test_only";
// this suite runs an earlier version of the schedule (its files are named above): the real Stripe refuses that version's
// phases[iterations] (sandbox, 22 Dec 2026), so the fake is told to take it here. Today's: tests/stripe_schedule_phases
const fake = startFakeStripe({ oldSchedules: true });
for (const [k, v] of Object.entries({ STRIPE_WEBHOOK_SECRET: SECRET, STRIPE_SECRET_KEY: "sk_test_change", ZELLA_SERVER_SECRET_KEY: SERVER_KEY,
  SUPABASE_URL: BACKEND, SUPABASE_ANON_KEY: ANON_KEY, STRIPE_API_BASE: fake.url, STRIPE_PUBLISHABLE_KEY: "pk_test_change0001" })) Deno.env.set(k, v);
const webhook = (await import("../../web/supabase/functions/billing-webhook/index.ts")).handle;
const billingApi = (await import("../../web/supabase/functions/billing-api/index.ts")).handle;
const stripe = stripeClient({ secretKey: "sk_test_change", baseUrl: fake.url });
const rpc = rpcClient(BACKEND, SERVER_KEY);
const hook = Deno.serve({ port: 0, hostname: "127.0.0.1", onListen() {} }, webhook);
const hookUrl = `http://127.0.0.1:${(hook.addr as Deno.NetAddr).port}/`;
const asUser = async (token: string, fn: string, args: Record<string, unknown>) => {
  const r = await fetch(`${BACKEND}/rest/v1/rpc/${fn}`, { method: "POST", headers: { apikey: ANON_KEY, Authorization: `Bearer ${token}`, "Content-Type": "application/json" }, body: JSON.stringify(args) });
  return { status: r.status, body: await r.json() };
};
async function settle() {
  assert((await fake.deliver(hookUrl, SECRET)).every((x) => x === 200));
  for (let i = 0; i < 3; i++) { await sql("update public.billing_events set next_attempt_at = now() where status = 'received'"); await runWorkerOnce(rpc, stripe); }
}

// the owner's agreement as the page sends it: the words billing-api and the database rebuild from their own figures, and their sha256
const agreement = async (f: Parameters<typeof consentText>[0]) => ({ consent: true, consent_hash: await consentHash(consentText(f)!) });

// a plan from the current price list, as Create Business saves it: prices are never typed here
const priceListPlan = (business: string, tier: string) => sql(`with r as (select public.zella_plan_evaluate_internal(jsonb_build_object('tier', '${tier}', 'billing_interval', 'monthly',
    'languages', '["en"]'::jsonb, 'contact_limits', '{}'::jsonb, 'catalog_version', (select version from public.pricing_catalog_versions where is_current))) -> 'values' x)
  insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages,
      trial_enabled, overage_cents_per_minute, contact_limits, idempotency_key, values_hash, catalog_version)
  select '${business}', 1, x ->> 'tier', 'monthly', (x ->> 'price_cents')::bigint, (x ->> 'setup_fee_cents')::bigint, (x ->> 'minutes')::int, (x ->> 'texts')::int, (x ->> 'emails')::int,
      (x ->> 'team_seats')::int, (x ->> 'phone_numbers')::int, (x ->> 'locations')::int, array['en'], false, (x ->> 'overage_cents_per_minute')::int, '{}', 'flow-plan-${business}', md5(x::text), x ->> 'catalog_version'
    from r returning price_cents || ' ' || setup_fee_cents`);
const minutes = (business: string) => sql(`select granted from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where k.business_id = '${business}' and k.resource = 'minutes' and k.kind = 'plan' order by p.period_start desc limit 1`);
const change = (id: string) => sql(`select status from public.billing_plan_changes where id = '${id}'`);

Deno.test("upgrade: Stripe's preview, the owner pays that amount, extra allowance; downgrade: scheduled for the period end", async () => {
  const { business, owner } = await newBusiness("Change Salon");
  const [priceMinor, setupMinor] = (await priceListPlan(business, "nova")).split(" ").map(Number);
  await atPaymentStep(business);
  await sql(`insert into public.platform_settings (key, value) values ('app_base_url', '"https://app.example.test"') on conflict (key) do update set value = excluded.value;
             update public.platform_settings set value = 'true' where key = 'payments_live'`);
  const token = await tokenFor(owner);
  const r = await billingApi(new Request("http://fn", { method: "POST", headers: { Authorization: `Bearer ${token}` }, body: JSON.stringify({ action: "checkout_start", business_id: business, idempotency_key: "change-key-0001",
    ...(await agreement({ kind: "plan", todayMinor: priceMinor + setupMinor, autopay: true, renewalMinor: priceMinor, addonsMinor: 0 })) }) }));
  assertEquals(r.status, 200, await r.clone().text());
  fake.completeCheckout(await sql(`select stripe_session_id from public.billing_checkouts where business_id = '${business}'`));
  await settle();
  assertEquals(await sql(`select status || ' ' || (metadata ->> 'stripe_item' is not null) from public.subscriptions where business_id = '${business}'`), "active true");

  // only the business's own owner starts and pays a change (an admin's old start by plan version is refused: tests/plan_change_on_effect/run.sh)
  const other = await newBusiness("Change Other"), otherToken = await tokenFor(other.owner);
  assertEquals((await asUser(otherToken, "zella_owner_plan_change_start", { p_business_id: business, p_tier: "apex" })).body.message, "NOT_ALLOWED");
  const started = await asUser(token, "zella_owner_plan_change_start", { p_business_id: business, p_tier: "apex" });
  const up = started.body.change_id;
  assert(up, JSON.stringify(started.body));
  await runWorkerOnce(rpc, stripe);   // the new Price, then Stripe's preview
  const seen = (await asUser(token, "zella_owner_plan_options", { p_business_id: business })).body.open;
  const apexMinor = Number(await sql(`select p.monthly_price_cents from public.pricing_plans p join public.pricing_catalog_versions v on v.version = p.catalog_version and v.is_current where p.tier = 'apex'`));
  assert(seen.amount_today_minor > 0 && seen.amount_today_minor <= apexMinor - priceMinor, `prorated ${JSON.stringify(seen)}`);
  assertEquals((await asUser(otherToken, "zella_owner_plan_change_pay", { p_business_id: business, p_change_id: up, p_amount_minor: seen.amount_today_minor })).body.message, "NOT_ALLOWED");
  assertEquals((await asUser(token, "zella_owner_plan_change_pay", { p_business_id: business, p_change_id: up, p_amount_minor: seen.amount_today_minor - 1 })).body.message, "AMOUNT_CHANGED");
  assertEquals((await asUser(token, "zella_owner_plan_change_pay", { p_business_id: business, p_change_id: up, p_amount_minor: seen.amount_today_minor })).body.status, "confirmed");
  const before = Number(await minutes(business));
  await runWorkerOnce(rpc, stripe);   // the subscription update with the same proration time
  const update = fake.requests.find((x) => x.method === "POST" && x.key === `upgrade:${up}`)!;
  const preview = fake.requests.find((x) => x.path === "/v1/invoices/create_preview")!;
  assertEquals(update.body.proration_date, preview.body.subscription_details.proration_date);
  assertEquals(update.body.payment_behavior, "pending_if_incomplete");
  await settle();                     // invoice.paid, billing_reason subscription_update
  assertEquals(await change(up), "applied");
  assertEquals(await sql(`select amount_paid_minor = ${seen.amount_today_minor} from public.billing_invoices where kind = 'upgrade' and business_id = '${business}'`), "t");
  const after = Number(await minutes(business));
  assert(after > before, `extra minutes ${before} -> ${after}`);

  // downgrade: a schedule, the lower Price from the period end, nothing charged now
  const paid = await sql(`select count(*) from public.payments where business_id = '${business}'`);
  const down = (await asUser(token, "zella_owner_plan_change_start", { p_business_id: business, p_tier: "core" })).body;
  assert(down.change_id, JSON.stringify(down));
  await runWorkerOnce(rpc, stripe); await runWorkerOnce(rpc, stripe);
  assertEquals(await change(down.change_id), "scheduled");
  const sched = [...fake.objects.values()].find((o) => o.object === "subscription_schedule")!;
  assertEquals(sched.phases.length, 2);
  assertEquals(await sql(`select count(*) from public.payments where business_id = '${business}'`), paid);
  assertEquals(await sql(`select count(*) from public.billing_quarantine`), "0");
  assertEquals(await sql(`select coalesce(sum(amount_minor), 0) from public.money_ledger`), "0");
});

Deno.test("cleanup", async () => { await hook.shutdown(); await fake.stop(); });
