// billing-api, the renewal checkout (D-217, D-218; sql/zella_renewal_checkout.sql and _part2.sql), locally: the
// database and Stripe are both stand ins here (the database functions' own rules are proven in tests/renewal_checkout
// and tests/renewal_checkout_part2). Nothing reaches Supabase or Stripe; no money moves.
// Run: deno test --no-check -A web/supabase/functions/billing-api/renewal_test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import { autopayConsentText, consentHash, consentText } from "../_shared/paymentConsent.js";

const BACKEND = "http://supabase.renewal.test", STRIPE = "http://stripe.renewal.test";
const CANCEL = "66666666-6666-4666-8666-666666666666";
const BIZ = "11111111-1111-4111-8111-111111111111", CK = "33333333-3333-4333-8333-333333333333", OTHER = "44444444-4444-4444-8444-444444444444";
for (const [k, v] of Object.entries({ SUPABASE_URL: BACKEND, SUPABASE_ANON_KEY: "anon-test", ZELLA_SERVER_SECRET_KEY: "server-test",
  STRIPE_SECRET_KEY: "sk_test_renewal", STRIPE_API_BASE: STRIPE, STRIPE_PUBLISHABLE_KEY: "pk_test_renewal01" })) Deno.env.set(k, v);
const { handle, resetApplyThrottle } = await import("./index.ts");

type Pi = { id: string; object: string; amount: number; currency: string; customer: string; status: string; client_secret: string; livemode: boolean; metadata: Record<string, string> };
type World = {
  start?: Record<string, unknown> | Error; starts?: Record<string, unknown>[]; status?: Record<string, unknown> | Error; options?: Record<string, unknown>;
  row?: Record<string, unknown> | null; pi?: Pi; piStatus?: string; piMeta?: Record<string, string>; piAmount?: number; noCommand?: boolean;
  calls: { fn: string; args: Record<string, unknown>; as: string }[]; stripe: { method: string; path: string; body: string; key: string }[];
  // D-350 and check 11
  need?: Record<string, unknown> | null; sub?: Record<string, unknown>; preview?: Record<string, unknown>; quoteRec?: Record<string, unknown>;
  customer?: Record<string, unknown>; email?: string | null;
};
let w: World;
const json = (v: unknown, status = 200) => new Response(JSON.stringify(v), { status, headers: { "Content-Type": "application/json" } });
const refused = (code: string) => json({ message: code }, 400);
const realFetch = globalThis.fetch;
globalThis.fetch = async (input: Request | URL | string, init?: RequestInit) => {
  const url = String(input instanceof Request ? input.url : input);
  if (url.startsWith(STRIPE)) {
    const path = url.slice(STRIPE.length).split("?")[0];
    w.stripe.push({ method: init?.method ?? "GET", path, body: String(init?.body ?? ""), key: new Headers(init?.headers).get("idempotency-key") ?? "" });
    if (path === "/v1/payment_intents" && init?.method === "POST") {
      const b = new URLSearchParams(String(init.body));
      w.pi = { id: "pi_renew_1", object: "payment_intent", amount: Number(b.get("amount")), currency: b.get("currency") ?? "", customer: b.get("customer") ?? "",
        status: "requires_payment_method", client_secret: "pi_renew_1_secret_abc", livemode: false,
        metadata: { renewal_checkout_id: b.get("metadata[renewal_checkout_id]") ?? "", business_id: b.get("metadata[business_id]") ?? "" } };
      return json(w.pi);
    }
    if (path === "/v1/subscriptions/sub_q" && w.sub) return json(w.sub);
    if (path === "/v1/invoices/create_preview" && w.preview) return json(w.preview);
    if (path === "/v1/customers/cus_q" && (init?.method ?? "GET") === "GET" && w.customer) return json(w.customer);
    if (path === "/v1/customers/cus_q" && init?.method === "POST") return json({ ...(w.customer ?? {}), email: new URLSearchParams(String(init.body)).get("email") });
    if (path === "/v1/payment_intents/pi_old_1/cancel") return json({ id: "pi_old_1", object: "payment_intent", status: "canceled" });
    if (path === "/v1/payment_intents/pi_renew_1" && w.pi) {
      return json({ ...w.pi, status: w.piStatus ?? w.pi.status, metadata: w.piMeta ?? w.pi.metadata, amount: w.piAmount ?? w.pi.amount });
    }
    return json({ error: { type: "invalid_request_error", message: "No such object" } }, 404);
  }
  if (!url.startsWith(BACKEND)) return realFetch(input, init);
  const fn = url.split("/rpc/")[1];
  const args = JSON.parse(String(init?.body ?? "{}"));
  const auth = new Headers(init?.headers).get("authorization") ?? "";
  w.calls.push({ fn, args, as: auth.endsWith("server-test") ? "server" : "owner" });
  if (fn === "zella_rate_limit") return json(true);
  if (fn === "zella_renewal_upgrade_need") return json(w.need ?? null);
  if (fn === "zella_renewal_quote_record") return json(w.quoteRec ?? { status: "quoted", total_minor: args.p_total_minor, unused_credit_minor: 109900 - Number(args.p_total_minor) });
  if (fn === "zella_billing_stripe_refs") return json({ customer: "cus_q", subscription: "sub_q" });
  if (fn === "zella_billing_customer_email") return json(w.email === undefined ? "owner@test.invalid" : w.email);
  if (fn === "zella_owner_autopay_status") return json({ on: false });
  if (fn === "zella_owner_renewal_checkout") return json(w.options ?? { open: true, kind: "renew_early" });
  if (fn === "zella_owner_renewal_checkout_start" && w.starts?.length) return json(w.starts.shift());
  if (fn === "zella_owner_renewal_checkout_start") return w.start instanceof Error ? refused(w.start.message)
    : json(w.start ?? { checkout_id: CK, status: "pending", amount_minor: 49900 });
  if (fn === "zella_owner_renewal_checkout_status") return w.status instanceof Error ? refused(w.status.message) : json(w.status ?? { status: "pending" });
  if (fn === "zella_billing_renewal_next_command") return json(w.noCommand ? null : "55555555-5555-4555-8555-555555555555");
  if (fn === "zella_billing_outbox_claim" && args.p_id === CANCEL) return json([{ id: CANCEL, idempotency_key: `renewal-cancel:${OTHER}`, method: "POST",
    path: "/v1/payment_intents/pi_old_1/cancel", body: { cancellation_reason: "abandoned" }, attempts: 1 }]);
  if (fn === "zella_billing_outbox_claim") return json([{ id: args.p_id, idempotency_key: `renewal:${CK}`, method: "POST", path: "/v1/payment_intents",
    body: { amount: 49900, currency: "usd", customer: "cus_renew", automatic_payment_methods: { enabled: true }, metadata: { renewal_checkout_id: CK, business_id: BIZ } }, attempts: 1 }]);
  if (fn === "zella_billing_outbox_result") return json("sent");
  if (fn === "zella_billing_renewal_checkout_row") return json(w.row !== undefined ? w.row
    : { checkout_id: CK, business_id: BIZ, status: "pending", amount_minor: 49900, currency: "usd", payment_intent: w.pi?.id ?? null, customer: "cus_renew" });
  if (fn === "zella_billing_address_prefill") return json({ line1: "1 Test St", city: "Austin", state: "TX", postal_code: "78701", country: "US" });
  if (fn === "zella_billing_event_claim" || fn === "zella_billing_events_claim") return json([]);
  return json(null);
};
const owner = "eyJhbGciOiJIUzI1NiJ9." + btoa(JSON.stringify({ sub: "66666666-6666-4666-8666-666666666666" })).replace(/=+$/, "") + ".sig";
const post = (body: Record<string, unknown>) => handle(new Request("http://edge.test/billing-api", { method: "POST",
  headers: { Authorization: `Bearer ${owner}`, "Content-Type": "application/json" }, body: JSON.stringify(body) }));
const fresh = (x: Partial<World> = {}): World => ({ calls: [], stripe: [], ...x });
const hashFor = async (minor: number) => consentHash(consentText({ kind: "plan", todayMinor: minor, autopay: false }) as string);

Deno.test("renewal_checkout: the owner's own read, never the server key", async () => {
  w = fresh({ options: { open: true, kind: "renew_early", plans: [] } });
  const r = await post({ action: "renewal_checkout", business_id: BIZ });
  assertEquals(r.status, 200);
  assertEquals((await r.json()).checkout.kind, "renew_early");
  assertEquals(w.calls.find((c) => c.fn === "zella_owner_renewal_checkout")?.as, "owner");
});

Deno.test("renewal_checkout_start: the database prices it, one PaymentIntent is sent now, and the browser gets its client secret only after the binding check", async () => {
  resetApplyThrottle(); w = fresh();
  const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0001", consent: true, consent_hash: await hashFor(49900) });
  assertEquals(r.status, 200);
  const out = await r.json();
  assertEquals([out.status, out.checkout_id, out.client_secret, out.amount_minor, out.publishable_key], ["open", CK, "pi_renew_1_secret_abc", 49900, "pk_test_renewal01"]);
  const start = w.calls.find((c) => c.fn === "zella_owner_renewal_checkout_start")!;
  assertEquals([start.as, start.args.p_tier, start.args.p_interval, start.args.p_addons], ["owner", "nova", "monthly", []]);
  assert(!("amount" in start.args) && !("price" in start.args), "the browser never sends a price");
  assertEquals(w.stripe.filter((s) => s.method === "POST" && s.path === "/v1/payment_intents").length, 1, "one PaymentIntent");
  assert(w.calls.some((c) => c.fn === "zella_billing_outbox_result" && c.as === "server"), "sent through the outbox, its result recorded");
});

Deno.test("renewal_checkout_start: other agreement words are refused before Stripe", async () => {
  w = fresh();
  const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0002", consent: true, consent_hash: await hashFor(23900) });
  assertEquals([r.status, (await r.json()).code], [409, "CONSENT_MISMATCH"]);
  assertEquals(w.stripe.length, 0);
});

Deno.test("renewal_checkout_start: no consent, a bad tier or key: refused before the database", async () => {
  w = fresh();
  for (const body of [{ tier: "nova", interval: "monthly", idempotency_key: "renew-key-0003" },
    { tier: "gold", interval: "monthly", idempotency_key: "renew-key-0003", consent: true, consent_hash: "a".repeat(64) },
    { tier: "nova", interval: "weekly", idempotency_key: "renew-key-0003", consent: true, consent_hash: "a".repeat(64) },
    { tier: "nova", interval: "monthly", idempotency_key: "x", consent: true, consent_hash: "a".repeat(64) }]) {
    const r = await post({ action: "renewal_checkout_start", business_id: BIZ, ...body });
    assertEquals(r.status, 400);
  }
  assertEquals(w.calls.filter((c) => c.fn === "zella_owner_renewal_checkout_start").length, 0);
});

Deno.test("renewal_checkout_start: the database's refusals come back in plain words, nothing sent", async () => {
  for (const code of ["CHECKOUT_CLOSED", "PAY_INVOICE", "ADDON_NOT_OFFERED", "ADDON_INCLUDED", "ADDON_ACTIVE", "EXTRAS_KEEP_INTERVAL", "PLAN_CHANGE_OPEN", "NOT_OFFERED", "CHECKOUT_WAITING", "NOT_ALLOWED", "PAYMENTS_NOT_LIVE"]) {
    w = fresh({ start: new Error(code) });
    const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0004", consent: true, consent_hash: await hashFor(49900) });
    const out = await r.json();
    assertEquals(out.code, code);
    assert(typeof out.error === "string" && !out.error.includes("_"), `plain words for ${code}`);
    assertEquals(w.stripe.length, 0, `nothing sent for ${code}`);
  }
});

Deno.test("renewal_checkout_start: a PaymentIntent that isn't this checkout's, business's, customer's or amount: never handed to the browser", async () => {
  for (const bad of [{ piMeta: { renewal_checkout_id: OTHER, business_id: BIZ } }, { piMeta: { renewal_checkout_id: CK, business_id: OTHER } }, { piAmount: 100 },
    { row: { checkout_id: CK, business_id: BIZ, status: "pending", amount_minor: 49900, currency: "usd", payment_intent: "pi_renew_1", customer: "cus_someone_else" } }]) {
    w = fresh(bad as Partial<World>);
    const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0005", consent: true, consent_hash: await hashFor(49900) });
    const out = await r.json();
    assertEquals(r.status, 500);
    assert(!("client_secret" in out), "no client secret");
  }
});

Deno.test("renewal_checkout_start: already paid or already processing: no new form", async () => {
  w = fresh({ start: { checkout_id: CK, status: "paid", amount_minor: 49900 } });
  let r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0006", consent: true, consent_hash: await hashFor(49900) });
  assertEquals((await r.json()).status, "paid");
  assertEquals(w.stripe.length, 0);
  w = fresh({ piStatus: "processing" });
  r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0007", consent: true, consent_hash: await hashFor(49900) });
  const out = await r.json();
  assertEquals(out.status, "processing");
  assert(!("client_secret" in out));
});

Deno.test("renewal_checkout_start: the PaymentIntent not linked yet answers CHECKOUT_NOT_READY, never a guess", async () => {
  w = fresh({ noCommand: true, row: { checkout_id: CK, business_id: BIZ, status: "pending", amount_minor: 49900, currency: "usd", payment_intent: null, customer: "cus_renew" } });
  const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0008", consent: true, consent_hash: await hashFor(49900) });
  assertEquals([r.status, (await r.json()).code], [502, "CHECKOUT_NOT_READY"]);
});

Deno.test("renewal_checkout_status: the owner's status for one checkout; a bad id is refused", async () => {
  resetApplyThrottle(); w = fresh({ status: { checkout_id: CK, status: "paid", period_end: "2027-01-27T00:00:00Z" } });
  let r = await post({ action: "renewal_checkout_status", business_id: BIZ, checkout_id: CK });
  assertEquals((await r.json()).renewal.status, "paid");
  assertEquals(w.calls.find((c) => c.fn === "zella_owner_renewal_checkout_status")?.as, "owner");
  w = fresh();
  r = await post({ action: "renewal_checkout_status", business_id: BIZ, checkout_id: "nope" });
  assertEquals(r.status, 400);
  w = fresh({ status: new Error("NOT_FOUND") });
  r = await post({ action: "renewal_checkout_status", business_id: BIZ, checkout_id: CK });
  assertEquals((await r.json()).code, "NOT_FOUND");
});

Deno.test("renewal_checkout_start: another plan and add-ons go to the database by code only; the total it answers is what the words name", async () => {
  resetApplyThrottle(); w = fresh({ start: { checkout_id: CK, status: "pending", amount_minor: 111400, plan_amount_minor: 109900 } });
  const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "apex", interval: "monthly", addons: ["extra_phone_number"], idempotency_key: "renew-key-0009",
    consent: true, consent_hash: await hashFor(111400) });
  const start = w.calls.find((c) => c.fn === "zella_owner_renewal_checkout_start")!;
  assertEquals([start.args.p_tier, JSON.stringify(start.args.p_addons)], ["apex", '[{"code":"extra_phone_number"}]']);
  // the stand in's PaymentIntent and checkout row say 49900, not the 111400 the start answered: the words were checked
  // against the start's total, and the form opens only for the amount our own record holds
  const out = await r.json();
  assertEquals([out.status, out.amount_minor], ["open", 49900]);
});

Deno.test("renewal_checkout_start: add-ons that aren't a list of codes, or the same one twice: refused before the database", async () => {
  for (const addons of ["extra_user", [1], ["Extra User"], ["extra_user", "extra_user"]]) {
    w = fresh();
    const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", addons, idempotency_key: "renew-key-0010", consent: true, consent_hash: "a".repeat(64) });
    assertEquals([r.status, w.calls.filter((c) => c.fn === "zella_owner_renewal_checkout_start").length], [400, 0]);
  }
});

Deno.test("renewal_checkout_start: a waiting checkout being replaced: its PaymentIntent's cancel is sent first, then the new choice starts", async () => {
  resetApplyThrottle(); w = fresh({ starts: [{ status: "replacing", replacing_checkout_id: OTHER, command_id: CANCEL }, { checkout_id: CK, status: "pending", amount_minor: 49900 }] });
  const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0001", consent: true, consent_hash: await hashFor(49900) });
  const b = await r.json();
  assertEquals([r.status, b.status], [200, "open"]);
  const cancelAt = w.stripe.findIndex((x) => x.path === "/v1/payment_intents/pi_old_1/cancel");
  const createAt = w.stripe.findIndex((x) => x.path === "/v1/payment_intents" && x.method === "POST");
  assert(cancelAt >= 0 && createAt > cancelAt, "the old PaymentIntent is cancelled before the new one is made");
  assertEquals(w.calls.filter((c) => c.fn === "zella_owner_renewal_checkout_start").length, 2);
});

Deno.test("renewal_checkout_start: still replacing after the cancel was sent: CHECKOUT_REPLACING, no new PaymentIntent", async () => {
  resetApplyThrottle(); w = fresh({ starts: [{ status: "replacing", command_id: CANCEL }, { status: "replacing", command_id: CANCEL }] });
  const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "nova", interval: "monthly", idempotency_key: "renew-key-0001", consent: true, consent_hash: await hashFor(49900) });
  assertEquals(r.status, 409);
  assert(!w.stripe.some((x) => x.path === "/v1/payment_intents" && x.method === "POST"), "no new PaymentIntent");
});

// D-350 (owner, 21 Dec 2026, "Stripe's exact total"): an upgrade renewing early is priced by Stripe's invoice preview
const NEED = { subscription: "sub_q", item: "si_q", customer: "cus_q", plan_minor: 109900, interval: "month", estimate_credit_minor: 6653 };
const SUB = { id: "sub_q", object: "subscription", livemode: false, customer: "cus_q", items: { data: [{ id: "si_q", price: { id: "price_nova", product: "prod_q" } }] } };

Deno.test("renewal_quote: Stripe's preview of the very switch (same item, new price, cycle from now, always_invoice, no proration_date) is recorded and answered", async () => {
  w = fresh({ need: NEED, sub: SUB, preview: { id: "upcoming_in_q", object: "invoice", total: 103200, currency: "usd" } });
  const r = await post({ action: "renewal_quote", business_id: BIZ, tier: "apex", interval: "monthly" });
  assertEquals(r.status, 200);
  assertEquals((await r.json()).quote.total_minor, 103200);
  assertEquals(w.calls.find((c) => c.fn === "zella_owner_renewal_checkout")?.as, "owner");   // the owner check first
  const pv = w.stripe.find((s) => s.path === "/v1/invoices/create_preview")!;
  const b = new URLSearchParams(pv.body);
  assertEquals([b.get("customer"), b.get("subscription"), b.get("subscription_details[billing_cycle_anchor]"), b.get("subscription_details[proration_behavior]"),
    b.get("subscription_details[items][0][id]"), b.get("subscription_details[items][0][price_data][product]"), b.get("subscription_details[items][0][price_data][unit_amount]"),
    b.get("subscription_details[items][0][price_data][recurring][interval]")], ["cus_q", "sub_q", "now", "always_invoice", "si_q", "prod_q", "109900", "month"]);
  assert(![...b.keys()].some((k) => k.includes("proration_date")), "never proration_date with billing_cycle_anchor now");
  const rec = w.calls.find((c) => c.fn === "zella_renewal_quote_record")!;
  assertEquals([rec.as, rec.args.p_total_minor, rec.args.p_livemode], ["server", 103200, false]);
});

// CodeAnt on #934 (nitpick at index.ts:701): the preview's idempotency key carries a hash of what is asked, so a second
// quote in the same minute for another price (or item, or customer) is never answered with Stripe's stored first reply
Deno.test("renewal_quote: the preview's idempotency key changes with the body, not only with the minute", async () => {
  const keyFor = async (need: Record<string, unknown>) => {
    w = fresh({ need, sub: SUB, preview: { id: "upcoming_in_q", object: "invoice", total: 103200, currency: "usd" } });
    await post({ action: "renewal_quote", business_id: BIZ, tier: "apex", interval: "monthly" });
    return w.stripe.find((s) => s.path === "/v1/invoices/create_preview")!.key;
  };
  const a = await keyFor(NEED), a2 = await keyFor(NEED), b = await keyFor({ ...NEED, plan_minor: 119900 });
  assert(a.length > 0 && a.length <= 255, "a key is sent");
  assertEquals(a, a2, "the same body in the same minute: the same key");
  assert(a !== b, "another price: another key");
});

Deno.test("renewal_quote: a choice with no credit asks Stripe nothing", async () => {
  w = fresh({ need: null });
  const r = await post({ action: "renewal_quote", business_id: BIZ, tier: "core", interval: "monthly" });
  assertEquals([r.status, (await r.json()).quote], [200, null]);
  assertEquals(w.stripe.length, 0);
});

Deno.test("renewal_quote: a figure the database doesn't accept (far from ours) is not offered", async () => {
  w = fresh({ need: NEED, sub: SUB, preview: { id: "upcoming_in_q", object: "invoice", total: 80000, currency: "usd" }, quoteRec: { status: "unexpected" } });
  const r = await post({ action: "renewal_quote", business_id: BIZ, tier: "apex", interval: "monthly" });
  assertEquals([r.status, (await r.json()).code], [409, "QUOTE_UNAVAILABLE"]);
});

Deno.test("renewal_quote: another customer's subscription or product never priced", async () => {
  for (const sub of [{ ...SUB, customer: "cus_other" }, { ...SUB, livemode: true }, { ...SUB, items: { data: [] } }]) {
    w = fresh({ need: NEED, sub, preview: { id: "upcoming_in_q", object: "invoice", total: 103200, currency: "usd" } });
    const r = await post({ action: "renewal_quote", business_id: BIZ, tier: "apex", interval: "monthly" });
    assert(r.status >= 400, `refused (${r.status})`);
    assertEquals(w.stripe.filter((s) => s.path === "/v1/invoices/create_preview").length, 0);
    assertEquals(w.calls.filter((c) => c.fn === "zella_renewal_quote_record").length, 0);
  }
});

Deno.test("renewal_checkout_start: no quote yet: Stripe is asked, the same total starts at once", async () => {
  w = fresh({ need: NEED, sub: SUB, preview: { id: "upcoming_in_q", object: "invoice", total: 103200, currency: "usd" } });
  w.starts = [];
  let n = 0;
  w.start = undefined;
  const realStart = { checkout_id: CK, status: "pending", amount_minor: 103200 };
  // first call refuses QUOTE_REQUIRED, the second (after the quote) starts
  const orig = globalThis.fetch;
  globalThis.fetch = async (input: Request | URL | string, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.endsWith("/rpc/zella_owner_renewal_checkout_start")) { n++; return n === 1 ? json({ message: "QUOTE_REQUIRED" }, 400) : json(realStart); }
    return orig(input, init);
  };
  try {
    const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "apex", interval: "monthly", idempotency_key: "renew-key-q001", consent: true, consent_hash: await hashFor(103200) });
    assertEquals(r.status, 200);
    assertEquals(n, 2);
    assertEquals(w.calls.filter((c) => c.fn === "zella_renewal_quote_record").length, 1);
  } finally { globalThis.fetch = orig; }
});

Deno.test("renewal_checkout_start: no quote yet and Stripe's total differs from what the owner agreed: back to the owner with the new total, nothing charged", async () => {
  w = fresh({ need: NEED, sub: SUB, preview: { id: "upcoming_in_q", object: "invoice", total: 103250, currency: "usd" } });
  let n = 0;
  const orig = globalThis.fetch;
  globalThis.fetch = async (input: Request | URL | string, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.endsWith("/rpc/zella_owner_renewal_checkout_start")) { n++; return json({ message: n === 1 ? "QUOTE_REQUIRED" : "CONSENT_MISMATCH" }, 400); }
    return orig(input, init);
  };
  try {
    const r = await post({ action: "renewal_checkout_start", business_id: BIZ, tier: "apex", interval: "monthly", idempotency_key: "renew-key-q002", consent: true, consent_hash: await hashFor(103200) });
    const out = await r.json();
    assertEquals([r.status, out.code, out.quote.total_minor], [409, "PRICE_CHANGED", 103250]);
    assertEquals(w.stripe.filter((s) => s.path === "/v1/payment_intents").length, 0);
  } finally { globalThis.fetch = orig; }
});

// Stripe sandbox, 21 Dec 2026, check 11: Stripe refuses send_invoice for a customer with no email
Deno.test("autopay_set off: a customer with no email gets the billing email first; one with an email is left alone", async () => {
  const off = async () => post({ action: "autopay_set", business_id: BIZ, on: false, idempotency_key: "autopay-key-01", consent: true, consent_hash: await consentHash(autopayConsentText(false) as string) });
  w = fresh({ customer: { id: "cus_q", object: "customer", livemode: false, email: null } });
  let r = await off();
  assertEquals(r.status, 200);
  const set = w.stripe.find((s) => s.path === "/v1/customers/cus_q" && s.method === "POST");
  assertEquals(new URLSearchParams(set?.body ?? "").get("email"), "owner@test.invalid");
  const order = w.calls.map((c) => c.fn);
  assert(order.indexOf("zella_billing_customer_email") < order.indexOf("zella_owner_autopay_set_consent"), "the email is set before automatic payment goes off");
  w = fresh({ customer: { id: "cus_q", object: "customer", livemode: false, email: "already@test.invalid" } });
  r = await off();
  assertEquals(r.status, 200);
  assertEquals(w.stripe.filter((s) => s.method === "POST" && s.path === "/v1/customers/cus_q").length, 0);
});

Deno.test("autopay_set off: no billing email to give Stripe: refused in words, automatic payment stays on", async () => {
  w = fresh({ customer: { id: "cus_q", object: "customer", livemode: false, email: null }, email: null });
  const r = await post({ action: "autopay_set", business_id: BIZ, on: false, idempotency_key: "autopay-key-02", consent: true, consent_hash: await consentHash(autopayConsentText(false) as string) });
  assertEquals([r.status, (await r.json()).code], [409, "NO_BILLING_EMAIL"]);
  assertEquals(w.calls.filter((c) => c.fn === "zella_owner_autopay_set_consent").length, 0);
});
