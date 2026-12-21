// billing-api, self sign-up's payment (ARCHITECTURE §10.21 step 8; sql/zella_signup_checkout.sql), locally: the database
// and Stripe are both stand ins here (the database functions' own rules are proven in tests/signup_checkout). Nothing
// reaches Supabase or Stripe; no money moves.
// Run: deno test --no-check -A web/supabase/functions/billing-api/signup_test.ts
import { assert, assertEquals } from "jsr:@std/assert@1";
import { autopayConsentText, consentHash } from "../_shared/paymentConsent.js";

const BACKEND = "http://supabase.signup.test", STRIPE = "http://stripe.signup.test";
const BIZ = "11111111-1111-4111-8111-111111111111", CK = "33333333-3333-4333-8333-333333333333", CMD = "55555555-5555-4555-8555-555555555555";
for (const [k, v] of Object.entries({ SUPABASE_URL: BACKEND, SUPABASE_ANON_KEY: "anon-test", ZELLA_SERVER_SECRET_KEY: "server-test",
  STRIPE_SECRET_KEY: "sk_test_signup", STRIPE_API_BASE: STRIPE, STRIPE_PUBLISHABLE_KEY: "pk_test_signup01" })) Deno.env.set(k, v);
const { handle, resetApplyThrottle } = await import("./index.ts");

type World = {
  start?: Record<string, unknown> | Error; agree?: Error; starts?: Record<string, unknown>[]; commands: number; row?: Record<string, unknown> | null;
  session?: Record<string, unknown>; status?: Record<string, unknown>;
  calls: { fn: string; args: Record<string, unknown>; as: string }[]; stripe: { method: string; path: string }[];
};
let w: World;
const json = (v: unknown, status = 200) => new Response(JSON.stringify(v), { status, headers: { "Content-Type": "application/json" } });
const refused = (code: string) => json({ message: code }, 400);
const realFetch = globalThis.fetch;
const sessionOf = () => ({ id: "cs_signup_1", object: "checkout.session", client_reference_id: CK, metadata: { business_id: BIZ }, livemode: false,
  status: "open", ui_mode: "custom", client_secret: "cs_signup_1_secret_x", amount_total: 86700, currency: "usd", ...(w.session ?? {}) });
globalThis.fetch = async (input: Request | URL | string, init?: RequestInit) => {
  const url = String(input instanceof Request ? input.url : input);
  if (url.startsWith(STRIPE)) {
    const path = url.slice(STRIPE.length).split("?")[0];
    w.stripe.push({ method: init?.method ?? "GET", path });
    if (path === "/v1/customers" && init?.method === "POST") return json({ id: "cus_signup_1", object: "customer", livemode: false });
    if (path === "/v1/checkout/sessions/cs_signup_1") return json(sessionOf());
    return json({ error: { type: "invalid_request_error", message: "No such object" } }, 404);
  }
  if (!url.startsWith(BACKEND)) return realFetch(input, init);
  const fn = url.split("/rpc/")[1];
  const args = JSON.parse(String(init?.body ?? "{}"));
  const auth = new Headers(init?.headers).get("authorization") ?? "";
  w.calls.push({ fn, args, as: auth.endsWith("server-test") ? "server" : "applicant" });
  if (fn === "zella_rate_limit") return json(true);
  if (fn === "zella_signup_checkout_start" && w.starts?.length) return json(w.starts.shift());
  if (fn === "zella_signup_checkout_start") return w.start instanceof Error ? refused(w.start.message)
    : json(w.start ?? { checkout_id: CK, business_id: BIZ, status: "preparing", amount_minor: 86700, currency: "usd", quote: { total_minor: 86700 } });
  if (fn === "zella_signup_checkout_continue") return json(w.commands-- > 0 ? CMD : null);
  if (fn === "zella_billing_outbox_claim") return json([{ id: args.p_id, idempotency_key: `customer:${BIZ}`, method: "POST", path: "/v1/customers",
    body: { metadata: { business_id: BIZ } }, attempts: 1 }]);
  if (fn === "zella_billing_outbox_result") return json("sent");
  if (fn === "zella_billing_checkout_session") return json(w.row !== undefined ? w.row
    : { checkout_id: CK, stripe_session_id: "cs_signup_1", status: "open", amount_minor: 86700, currency: "usd", expires_at: "2026-12-22T09:00:00Z" });
  if (fn === "zella_signup_checkout_agree") return w.agree instanceof Error ? refused(w.agree.message)
    : json({ checkout_id: CK, status: "agreed", amount_minor: 86700, currency: "usd" });
  if (fn === "zella_signup_checkout_preview") return json({ quote: { total_minor: 89200, plan_minor: 49900 }, refund_promise: "No free trial." });
  if (fn === "zella_signup_checkout_status") return json(w.status ?? { payment: "open", business_id: BIZ, checkout_id: CK });
  if (fn === "zella_billing_address_prefill") return json({ line1: "1 Test St", city: "Austin", state: "TX", postal_code: "78701", country: "US" });
  if (fn === "zella_stripe_claim_events") return json([]);
  return json(null);
};
const person = "eyJhbGciOiJIUzI1NiJ9." + btoa(JSON.stringify({ sub: "66666666-6666-4666-8666-666666666666" })).replace(/=+$/, "") + ".sig";
const post = (body: Record<string, unknown>) => handle(new Request("http://edge.test/billing-api", { method: "POST",
  headers: { Authorization: `Bearer ${person}`, "Content-Type": "application/json" }, body: JSON.stringify(body) }));
const fresh = (x: Partial<World> = {}): World => ({ calls: [], stripe: [], commands: 0, ...x });
const AGREE = await consentHash(autopayConsentText(true));
const start = (extra: Record<string, unknown> = {}) => post({ action: "signup_checkout_start", idempotency_key: "signup-key-1", expected_total_minor: 86700, ...extra });
const agree = (extra: Record<string, unknown> = {}) => post({ action: "signup_checkout_agree", consent: true, consent_hash: AGREE, expected_total_minor: 86700, ...extra });

Deno.test("signup_checkout_start: no business named; the applicant's own start, the commands sent, the session checked, then the client secret", async () => {
  w = fresh({ commands: 2 });
  const r = await start();
  assertEquals(r.status, 200);
  const body = await r.json();
  assertEquals(body.status, "open");
  assertEquals(body.client_secret, "cs_signup_1_secret_x");
  assertEquals(body.publishable_key, "pk_test_signup01");
  assertEquals(body.amount_minor, 86700);
  assertEquals(w.calls.find((c) => c.fn === "zella_signup_checkout_start")?.as, "applicant");   // the database checks the caller
  assertEquals(w.calls.find((c) => c.fn === "zella_signup_checkout_start")?.args, { p_idempotency_key: "signup-key-1", p_expected_total_minor: 86700 });
  assertEquals(w.calls.filter((c) => c.fn === "zella_signup_checkout_continue").every((c) => c.as === "server"), true);
  assertEquals(w.stripe.filter((s) => s.method === "POST").length, 2);   // each command from the outbox
});

Deno.test("signup_checkout_agree: the agreement must be the approved automatic payment words", async () => {
  w = fresh();
  let r = await agree({ consent: false });
  assertEquals((await r.json()).code, "CONSENT_REQUIRED");
  r = await agree({ consent_hash: await consentHash(autopayConsentText(false)) });
  assertEquals(r.status, 409);
  assertEquals((await r.json()).code, "CONSENT_MISMATCH");
  assertEquals(w.calls.some((c) => c.fn === "zella_signup_checkout_agree"), false);   // nothing reached the database or Stripe
  assertEquals(w.stripe.length, 0);
});

Deno.test("signup_checkout_agree: the approved words and the shown total, recorded by the applicant's own call, no Stripe", async () => {
  w = fresh();
  const r = await agree();
  assertEquals(r.status, 200);
  assertEquals((await r.json()).status, "agreed");
  const call = w.calls.find((c) => c.fn === "zella_signup_checkout_agree");
  assertEquals(call?.as, "applicant");
  assertEquals(call?.args, { p_consent_hash: AGREE, p_expected_total_minor: 86700 });
  assertEquals(w.stripe.length, 0);
});

Deno.test("signup_checkout_agree: a price that moved is refused with the new quote; nothing recorded", async () => {
  w = fresh({ agree: new Error("PRICE_CHANGED") });
  const r = await agree();
  assertEquals(r.status, 409);
  const out = await r.json();
  assertEquals(out.code, "PRICE_CHANGED");
  assertEquals(out.quote.total_minor, 89200);
  for (const bad of [undefined, 0, "x"]) assertEquals((await (await agree({ expected_total_minor: bad })).json()).code, "INVALID_INPUT");
});

Deno.test("signup_checkout_start: opens the form without any agreement (recorded at Pay)", async () => {
  w = fresh({ commands: 2 });
  const r = await start({ consent: undefined, consent_hash: undefined });
  assertEquals(r.status, 200);
  assertEquals(w.calls.some((c) => c.fn === "zella_signup_checkout_agree" || c.fn === "zella_billing_consent_record"), false);
});

Deno.test("signup_checkout_start: a bad key is refused before anything else", async () => {
  w = fresh();
  const r = await start({ idempotency_key: "no spaces allowed" });
  assertEquals((await r.json()).code, "INVALID_INPUT");
  assertEquals(w.calls.some((c) => c.fn === "zella_signup_checkout_start"), false);
});

Deno.test("signup_checkout_start: the database's refusal comes back in words", async () => {
  for (const code of ["SELF_SIGNUP_OFF", "STEP_NOT_READY", "REVIEW_STALE", "STEP_CLOSED", "PAYMENTS_NOT_LIVE"]) {
    w = fresh({ start: new Error(code) });
    const body = await (await start()).json();
    assertEquals(body.code, code);
    assert(typeof body.error === "string" && body.error.length > 10 && !/-/.test(body.error));
  }
});

Deno.test("signup_checkout_start: a session priced differently from our record is never shown", async () => {
  w = fresh({ session: { amount_total: 1 } });
  const r = await start();
  assertEquals(r.status, 502);
  assertEquals((await r.json()).code, "CHECKOUT_NOT_READY");
  assert(w.calls.some((c) => c.fn === "zella_platform_alert"));
});

Deno.test("signup_checkout_start: a session that isn't ours (another checkout) is never shown", async () => {
  w = fresh({ session: { client_reference_id: "99999999-9999-4999-8999-999999999999" } });
  const r = await start();
  assert(r.status >= 400);
  const body = await r.json();
  assertEquals(body.client_secret, undefined);
});

Deno.test("signup_checkout_start: Stripe already took it: processing, no client secret", async () => {
  w = fresh({ start: { checkout_id: CK, business_id: BIZ, status: "completed", amount_minor: 86700 } });
  const body = await (await start()).json();
  assertEquals(body, { status: "processing" });
});

Deno.test("signup_checkout_start: a new choice while a session is open expires it at Stripe first, then starts again", async () => {
  w = fresh({ commands: 1, starts: [{ checkout_id: CK, business_id: BIZ, status: "expiring", amount_minor: 86700 },
                                    { checkout_id: CK, business_id: BIZ, status: "open", amount_minor: 86700 }] });
  const body = await (await start()).json();
  assertEquals(body.status, "open");
  assertEquals(w.calls.filter((c) => c.fn === "zella_signup_checkout_start").length, 2);
});

Deno.test("signup_checkout_return: the applicant's own status after applying events; paid only as the database says", async () => {
  resetApplyThrottle();
  w = fresh({ status: { payment: "processing", business_id: BIZ, checkout_id: CK } });
  let body = await (await post({ action: "signup_checkout_return" })).json();
  assertEquals(body.signup.payment, "processing");
  assertEquals(body.card, undefined);
  assertEquals(w.calls.filter((c) => c.fn === "zella_signup_checkout_status").every((c) => c.as === "applicant"), true);
  w = fresh({ status: { payment: "paid", business_id: BIZ, checkout_id: CK }, row: { checkout_id: CK, stripe_session_id: "cs_signup_1", status: "paid", amount_minor: 86700, currency: "usd" },
              session: { subscription: { default_payment_method: { card: { brand: "visa", last4: "4242" } } } } });
  body = await (await post({ action: "signup_checkout_return" })).json();
  assertEquals(body.signup.payment, "paid");
  assertEquals(body.card, { brand: "visa", last4: "4242" });
});

Deno.test("signup_checkout_return: a held card (D-340) names the card from the hold's PaymentIntent, never more", async () => {
  resetApplyThrottle();
  w = fresh({ status: { payment: "held", business_id: BIZ, checkout_id: CK }, row: { checkout_id: CK, stripe_session_id: "cs_signup_1", status: "completed", amount_minor: 86700, currency: "usd" },
              session: { mode: "payment", payment_intent: { payment_method: { card: { brand: "visa", last4: "4242", fingerprint: "x", exp_year: 2030 } } } } });
  const body = await (await post({ action: "signup_checkout_return" })).json();
  assertEquals(body.signup.payment, "held");
  assertEquals(body.card, { brand: "visa", last4: "4242" });
});

Deno.test("signup actions still need a sign in", async () => {
  w = fresh();
  const r = await handle(new Request("http://edge.test/billing-api", { method: "POST", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ action: "signup_checkout_start" }) }));
  assertEquals(r.status, 401);
});

Deno.test("signup_checkout_start: the total the page showed is required, before anything reaches the database", async () => {
  w = fresh();
  for (const bad of [undefined, 0, -5, 12.5, "86700x"]) {
    const res = await start({ expected_total_minor: bad });
    assertEquals(res.status, 400);
    assertEquals((await res.json()).code, "INVALID_INPUT");
  }
  assertEquals(w.calls.some((c) => c.fn === "zella_signup_checkout_start"), false);
});

Deno.test("signup_checkout_start: a price that moved is refused with the new quote, and nothing reaches Stripe", async () => {
  w = fresh({ start: new Error("PRICE_CHANGED"), commands: 5 });
  const res = await start();
  assertEquals(res.status, 409);
  const out = await res.json();
  assertEquals(out.code, "PRICE_CHANGED");
  assertEquals(out.quote.total_minor, 89200);
  assertEquals(w.calls.find((c) => c.fn === "zella_signup_checkout_preview")?.as, "applicant");
  assertEquals(w.stripe.length, 0);
  assertEquals(w.calls.some((c) => c.fn === "zella_signup_checkout_continue"), false);
});
