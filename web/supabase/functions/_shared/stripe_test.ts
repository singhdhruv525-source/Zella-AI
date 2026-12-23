// deno test --no-lock --allow-net=127.0.0.1 --allow-read web/supabase/functions/_shared/stripe_test.ts
// Local only: the client runs against tests/stripe_fake (127.0.0.1), and a guard fails the test if anything tries to
// reach a host other than 127.0.0.1.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  cardSummary, formEncode, invoicePaymentIntent, invoiceSubscription, keyIsLive, linePrice, signStripePayload, STRIPE_API_VERSION,
  publishableKeyLive, StripeError, stripeClient, subscriptionPeriod, verifyStripeSignature,
} from "./stripe.ts";
import { startFakeStripe } from "../../../../tests/stripe_fake/fake_stripe.ts";

const realFetch = globalThis.fetch;
globalThis.fetch = ((input: Request | URL | string, init?: RequestInit) => {
  const u = new URL(input instanceof Request ? input.url : String(input));
  if (u.hostname !== "127.0.0.1") throw new Error(`test tried to reach ${u.hostname}`);
  return realFetch(input, init);
}) as typeof fetch;

Deno.test("form encoding matches Stripe's nested style", () => {
  const f = formEncode({ mode: "subscription", line_items: [{ price: "price_1", quantity: 1 }], metadata: { business_id: "b1" }, skip: null, on: true });
  assertEquals(f.toString(), "mode=subscription&line_items%5B0%5D%5Bprice%5D=price_1&line_items%5B0%5D%5Bquantity%5D=1&metadata%5Bbusiness_id%5D=b1&on=true");
});

Deno.test("live mode comes from the key prefix only", () => {
  assertEquals(keyIsLive("sk_live_x"), true);
  assertEquals(keyIsLive("rk_live_x"), true);
  assertEquals(keyIsLive("sk_test_x"), false);
  assertEquals(keyIsLive("rk_test_x"), false);
  assertEquals(keyIsLive("whatever"), false);
});

Deno.test("the pinned version is the live webhook destination's version (2026-02-25.clover)", () => {
  // Stripe's dashboard creates the live destination only on 2026-02-25.clover; Clover's monthly releases after
  // 2025-09-30.clover are additive only (docs.stripe.com/changelog/clover), so requests and events share it
  assertEquals(STRIPE_API_VERSION, "2026-02-25.clover");
});

Deno.test("every POST needs an idempotency key; headers pin the version", async () => {
  let seen: Headers | null = null;
  const c = stripeClient({ secretKey: "sk_test_unit", baseUrl: "http://127.0.0.1:1", fetchImpl: ((_u: string, i: RequestInit) => { seen = new Headers(i.headers); return Promise.resolve(Response.json({ id: "cus_1" })); }) as typeof fetch });
  await assertRejects(() => c.post("/v1/customers", {}, ""), Error, "Idempotency-Key");
  await assertRejects(() => c.post("/v1/customers", {}, "x".repeat(256)), Error, "Idempotency-Key");
  await assertRejects(() => c.get("/customers"), Error, "/v1/");
  await c.post("/v1/customers", {}, "customer:b1");
  assertEquals(seen!.get("stripe-version"), STRIPE_API_VERSION);
  assertEquals(seen!.get("idempotency-key"), "customer:b1");
  assertEquals(seen!.get("authorization"), "Bearer sk_test_unit");
});

Deno.test("errors are classified: retry only 429, 5xx and network; idempotency errors held", async () => {
  const answer = (status: number, body: unknown) => stripeClient({ secretKey: "sk_test_unit", baseUrl: "http://127.0.0.1:1", fetchImpl: (() => Promise.resolve(Response.json(body, { status }))) as unknown as typeof fetch });
  const e429 = await assertRejects(() => answer(429, { error: { type: "rate_limit_error" } }).get("/v1/customers/c"), StripeError);
  assertEquals(e429.retryable, true);
  const e500 = await assertRejects(() => answer(500, { error: { type: "api_error" } }).get("/v1/customers/c"), StripeError);
  assertEquals(e500.retryable, true);
  const e402 = await assertRejects(() => answer(402, { error: { type: "card_error", code: "authentication_required", payment_intent: { id: "pi_9" } } }).post("/v1/payment_intents", {}, "k1"), StripeError);
  assertEquals([e402.retryable, e402.code, e402.paymentIntent], [false, "authentication_required", "pi_9"]);
  const eid = await assertRejects(() => answer(400, { error: { type: "idempotency_error" } }).post("/v1/refunds", {}, "k2"), StripeError);
  assertEquals([eid.retryable, eid.idempotencyConflict], [false, true]);
  // the first request with this key is still running at Stripe: wait and send the same key again, never held
  const inUse = await assertRejects(() => answer(409, { error: { type: "idempotency_error", code: "idempotency_key_in_use" } }).post("/v1/refunds", {}, "k3"), StripeError);
  assertEquals([inUse.retryable, inUse.idempotencyConflict], [true, false]);
  const down = stripeClient({ secretKey: "sk_test_unit", baseUrl: "http://127.0.0.1:1", fetchImpl: (() => Promise.reject(new TypeError("refused"))) as typeof fetch });
  const en = await assertRejects(() => down.get("/v1/customers/c"), StripeError);
  assertEquals([en.status, en.retryable], [0, true]);
  const timeout = stripeClient({ secretKey: "sk_test_unit", baseUrl: "http://127.0.0.1:1", timeoutMs: 20, fetchImpl: ((_u: string, i: RequestInit) => new Promise((_r, rej) => i.signal!.addEventListener("abort", () => rej(i.signal!.reason)))) as typeof fetch });
  const et = await assertRejects(() => timeout.get("/v1/customers/c"), StripeError);
  assertEquals([et.message, et.retryable], ["Stripe timed out", true]);
});

Deno.test("Stripe-Should-Retry and Idempotent-Replayed decide: a saved 500 is never sent again; 429, a key in use and no answer still are (audit S2)", async () => {
  const at = async (status: number, headers: Record<string, string>, error: unknown = { type: "api_error" }) => {
    const c = stripeClient({ secretKey: "sk_test_unit", baseUrl: "http://127.0.0.1:1", fetchImpl: (() => Promise.resolve(Response.json({ error }, { status, headers }))) as unknown as typeof fetch });
    const e = await assertRejects(() => c.post("/v1/refunds", {}, "k9"), StripeError);
    return [e.retryable, e.shouldRetry, e.replayed];
  };
  assertEquals(await at(500, { "Stripe-Should-Retry": "false" }), [false, false, false]);
  assertEquals(await at(500, { "Idempotent-Replayed": "true" }), [false, null, true]);
  assertEquals(await at(500, { "Idempotent-Replayed": "true", "Stripe-Should-Retry": "false" }), [false, false, true]);
  assertEquals(await at(500, { "Idempotent-Replayed": "true", "Stripe-Should-Retry": "true" }), [false, true, true]);
  assertEquals(await at(500, {}), [true, null, false]);
  assertEquals(await at(503, { "Stripe-Should-Retry": "true" }), [true, true, false]);
  assertEquals(await at(409, { "Stripe-Should-Retry": "true" }, { type: "invalid_request_error", code: "lock_timeout" }), [true, true, false]);
  assertEquals(await at(400, {}, { type: "invalid_request_error" }), [false, null, false]);
  // these keep retrying whatever the header says: the request was not carried out, or its first send is still running
  assertEquals((await at(429, { "Stripe-Should-Retry": "false" }, { type: "rate_limit_error" }))[0], true);
  assertEquals((await at(409, { "Stripe-Should-Retry": "false" }, { type: "idempotency_error", code: "idempotency_key_in_use" }))[0], true);
});

Deno.test("signature: valid, tampered, wrong secret, old, future, replayed header, rotation", async () => {
  const now = 1_800_000_000, raw = '{"id":"evt_1","type":"invoice.paid"}';
  const good = await signStripePayload(raw, "whsec_a", now);
  assertEquals(await verifyStripeSignature(raw, good, ["whsec_a"], now), now);
  assertEquals(await verifyStripeSignature(raw + " ", good, ["whsec_a"], now), null);                  // tampered body
  assertEquals(await verifyStripeSignature(raw.replace("paid", "void"), good, ["whsec_a"], now), null);
  assertEquals(await verifyStripeSignature(raw, good, ["whsec_b"], now), null);                        // wrong secret
  assertEquals(await verifyStripeSignature(raw, good, ["whsec_a"], now + 301), null);                  // old: replayed later
  assertEquals(await verifyStripeSignature(raw, await signStripePayload(raw, "whsec_a", now + 301), ["whsec_a"], now), null);
  assertEquals(await verifyStripeSignature(raw, good, ["whsec_a"], now + 300), now);                   // inside the window
  assertEquals(await verifyStripeSignature(raw, null, ["whsec_a"], now), null);
  assertEquals(await verifyStripeSignature(raw, "v1=" + good.split("v1=")[1], ["whsec_a"], now), null);  // no t
  assertEquals(await verifyStripeSignature(raw, `t=${now},t=${now},v1=${good.split("v1=")[1]}`, ["whsec_a"], now), null);
  assertEquals(await verifyStripeSignature(raw, `t=${now},v0=${good.split("v1=")[1]}`, ["whsec_a"], now), null);   // v0 never trusted
  // several v1 entries, and two secrets during a planned rotation
  assertEquals(await verifyStripeSignature(raw, `t=${now},v1=deadbeef,v1=${good.split("v1=")[1]}`, ["whsec_a"], now), now);
  assertEquals(await verifyStripeSignature(raw, good, ["whsec_old", "whsec_a"], now), now);
  assertEquals(await verifyStripeSignature(raw, good, ["", "whsec_old"], now), null);
});

Deno.test("field access works on the pinned and the older invoice shape", () => {
  assertEquals(invoiceSubscription({ parent: { subscription_details: { subscription: "sub_new" } } }), "sub_new");
  assertEquals(invoiceSubscription({ subscription: { id: "sub_old" } }), "sub_old");
  assertEquals(invoicePaymentIntent({ payments: { data: [{ status: "open", payment: { payment_intent: "pi_a" } }, { status: "paid", payment: { payment_intent: "pi_b" } }] } }), "pi_b");
  assertEquals(invoicePaymentIntent({ payment_intent: "pi_old" }), "pi_old");
  assertEquals(linePrice({ pricing: { price_details: { price: "price_new" } } }), "price_new");
  assertEquals(linePrice({ price: { id: "price_old" } }), "price_old");
  assertEquals(subscriptionPeriod({ items: { data: [{ current_period_start: 1, current_period_end: 2 }] } }), { start: 1, end: 2 });
  assertEquals(subscriptionPeriod({ current_period_start: 3, current_period_end: 4, items: { data: [] } }), { start: 3, end: 4 });
});

Deno.test("against the local fake: idempotent replay, conflict, checkout events, refund cap", async () => {
  const fake = startFakeStripe();
  try {
    const c = stripeClient({ secretKey: "sk_test_fake", baseUrl: fake.url });
    assertEquals(c.livemode, false);
    const cus = await c.post("/v1/customers", { metadata: { business_id: "b1" } }, "customer:b1");
    assertEquals((await c.post("/v1/customers", { metadata: { business_id: "b1" } }, "customer:b1")).id, cus.id);   // same key, same body
    const conflict = await assertRejects(() => c.post("/v1/customers", { metadata: { business_id: "b2" } }, "customer:b1"), StripeError);
    assertEquals(conflict.idempotencyConflict, true);
    const prod = await c.post("/v1/products", { name: "Zella Voice plan" }, "product:b1");
    const price = await c.post("/v1/prices", { product: prod.id, unit_amount: 29900, currency: "usd", recurring: { interval: "month" } }, "price:v1");
    const fee = await c.post("/v1/prices", { product: prod.id, unit_amount: 59900, currency: "usd" }, "price:v1:setup");
    const cs = await c.post("/v1/checkout/sessions", { mode: "subscription", customer: cus.id, line_items: [{ price: price.id, quantity: 1 }, { price: fee.id, quantity: 1 }], metadata: { outbox_id: "o1" } }, "checkout:o1");
    assertEquals(cs.amount_total, 89800);
    fake.completeCheckout(cs.id);
    const types = fake.events.map((e) => e.type);
    for (const t of ["customer.subscription.created", "invoice.finalized", "invoice.paid", "payment_intent.succeeded", "checkout.session.completed"]) assert(types.includes(t), t);
    const paid = fake.events.find((e) => e.type === "invoice.paid")!.data.object;
    assertEquals([paid.amount_paid, paid.billing_reason, invoiceSubscription(paid) !== null], [89800, "subscription_create", true]);
    const pi = invoicePaymentIntent(paid)!;
    const big = await assertRejects(() => c.post("/v1/refunds", { payment_intent: pi, amount: 89801 }, "refund:r1"), StripeError);
    assertEquals(big.code, "amount_too_large");
    assertEquals((await c.post("/v1/refunds", { payment_intent: pi, amount: 29900 }, "refund:r2")).status, "succeeded");
    assert(fake.requests.every((r) => r.version === STRIPE_API_VERSION));
    // the live webhook destination is pinned to the same version as our requests (owner, 21 Dec 2026): events and
    // responses share one shape
    assert(fake.events.every((e) => e.api_version === STRIPE_API_VERSION));
    const live = stripeClient({ secretKey: "sk_live_never_used_here", baseUrl: fake.url });
    assertEquals((await assertRejects(() => live.get(`/v1/customers/${cus.id}`), StripeError)).status, 401);   // the fake refuses live keys
  } finally { await fake.stop(); }
});

Deno.test("publishable key mode: live, test, or not a publishable key at all", () => {
  assertEquals(publishableKeyLive("pk_live_abc12345"), true);
  assertEquals(publishableKeyLive("pk_test_abc12345"), false);
  for (const k of ["", "sk_test_abc12345", "rk_live_abc12345", "pk_test_", "pk_test_abc 1234", "pk_other_abc12345"]) assertEquals(publishableKeyLive(k), null, k);
});

Deno.test("card summary: the issuer only as Stripe gives it: plain text, trimmed, at most 40 characters, or nothing", () => {
  assertEquals(cardSummary({ card: { brand: "visa", last4: "4242", issuer: "  Chase  " } }), { brand: "visa", last4: "4242", issuer: "Chase" });
  assertEquals(cardSummary({ card: { brand: "visa", last4: "4242", issuer: null } }), { brand: "visa", last4: "4242" }, "null: nothing in its place");
  assertEquals(cardSummary({ card: { brand: "visa", last4: "4242", issuer: "   " } }), { brand: "visa", last4: "4242" });
  assertEquals(cardSummary({ card: { brand: "visa", last4: "4242", issuer: 12 } }), { brand: "visa", last4: "4242" });
  assertEquals(cardSummary({ card: { brand: "visa", last4: "4242", issuer: "A".repeat(80) } })?.issuer, "A".repeat(40));
  assertEquals(cardSummary({ card: { brand: "visa", last4: "4242", issuer: "Bank\u0000\n<b>One</b>" } })?.issuer, "Bank<b>One</b>", "control characters go; the rest stays text, shown escaped");
});

Deno.test("card summary: a known brand and exactly four digits, nothing else", () => {
  assertEquals(cardSummary({ card: { brand: "visa", last4: "4242", exp_month: 12, exp_year: 2030, fingerprint: "x" } }), { brand: "visa", last4: "4242" });
  for (const pm of [null, "pm_123", {}, { card: { brand: "visa", last4: "424" } }, { card: { brand: "visa", last4: "42424" } },
    { card: { brand: "<b>", last4: "4242" } }, { card: { brand: "unknown", last4: "4242" } }, { card: { brand: "visa", last4: 4242 } }]) assertEquals(cardSummary(pm), null);
});

Deno.test("the fake models Embedded Checkout: client secret and no hosted url; success_url refused; expand the saved card", async () => {
  const fake = startFakeStripe();
  try {
    const stripe = stripeClient({ secretKey: "sk_test_embed", baseUrl: fake.url });
    const cus = await stripe.post("/v1/customers", {}, "customer:e1");
    const prod = await stripe.post("/v1/products", { name: "p" }, "product:e1");
    const price = await stripe.post("/v1/prices", { product: prod.id, currency: "usd", unit_amount: 1000, recurring: { interval: "month" } }, "price:e1");
    const base = { mode: "subscription", customer: cus.id, line_items: [{ price: price.id, quantity: 1 }] };
    const e = await stripe.post("/v1/checkout/sessions", { ...base, ui_mode: "embedded", return_url: "https://app.example.test/r", redirect_on_completion: "if_required" }, "checkout:e1");
    assertEquals([e.ui_mode, e.url, typeof e.client_secret, e.redirect_on_completion], ["embedded", null, "string", "if_required"]);
    assertEquals((await assertRejects(() => stripe.post("/v1/checkout/sessions", { ...base, ui_mode: "embedded", success_url: "https://x.test" }, "checkout:e2"), StripeError)).status, 400);
    assertEquals((await assertRejects(() => stripe.post("/v1/checkout/sessions", { ...base, return_url: "https://x.test" }, "checkout:e3"), StripeError)).status, 400);
    const c = await stripe.post("/v1/checkout/sessions", { ...base, ui_mode: "custom", return_url: "https://app.example.test/r" }, "checkout:c1");
    assertEquals([c.ui_mode, c.url, typeof c.client_secret, c.redirect_on_completion], ["custom", null, "string", null]);
    assertEquals((await assertRejects(() => stripe.post("/v1/checkout/sessions", { ...base, ui_mode: "custom", redirect_on_completion: "if_required" }, "checkout:c2"), StripeError)).status, 400, "redirect_on_completion is embedded only");
    fake.completeCheckout(e.id);
    const got = await stripe.get(`/v1/checkout/sessions/${e.id}`, { expand: ["subscription.default_payment_method"] }) as Record<string, any>;
    assertEquals(cardSummary(got.subscription.default_payment_method), { brand: "visa", last4: "4242", issuer: "Test Bank" });
    assertEquals((await assertRejects(() => stripe.get(`/v1/checkout/sessions/${e.id}`, { expand: ["customer.invoice_settings"] }), StripeError)).status, 400);
  } finally { await fake.stop(); }
});

// Guard (CodeAnt #924): 2026-03-25.dahlia refuses the Clover ui_mode values custom, hosted and embedded (renamed to
// elements, hosted_page and embedded_page). Fails if the pin moves to dahlia or later while our server code still sends
// or checks an old value. Reads the functions' own source, tests excluded.
const OLD_UI_MODE = /ui_mode\b[^\n]{0,40}?["'](custom|hosted|embedded)["']/g;
function dahliaOrLater(version: string): boolean { return version.slice(0, 10) >= "2026-03-25"; }
function oldUiModeUses(sources: Array<[string, string]>): string[] {
  const out: string[] = [];
  for (const [path, text] of sources) {
    text.split("\n").forEach((line, i) => {
      if (line.trimStart().startsWith("//")) return;
      for (const m of line.matchAll(OLD_UI_MODE)) out.push(`${path}:${i + 1} ui_mode ${m[1]}`);
    });
  }
  return out;
}
async function functionSources(): Promise<Array<[string, string]>> {
  const root = new URL("..", import.meta.url);
  const out: Array<[string, string]> = [];
  async function walk(dir: URL) {
    for await (const e of Deno.readDir(dir)) {
      const u = new URL(e.name + (e.isDirectory ? "/" : ""), dir);
      if (e.isDirectory) { if (e.name !== "node_modules") await walk(u); continue; }
      if (!/\.(ts|js)$/.test(e.name) || /_test\.(ts|js)$/.test(e.name)) continue;
      out.push([u.pathname.split("/functions/")[1] ?? e.name, await Deno.readTextFile(u)]);
    }
  }
  await walk(root);
  return out;
}

Deno.test("the guard itself: it finds an old ui_mode value, and knows dahlia is past Clover", () => {
  assertEquals(oldUiModeUses([["x.ts", 'const p = { ui_mode: "hosted" };\nif (s.ui_mode !== "custom") {}\n// ui_mode "embedded" in a comment']]),
    ["x.ts:1 ui_mode hosted", "x.ts:2 ui_mode custom"]);
  assertEquals([dahliaOrLater("2026-02-25.clover"), dahliaOrLater("2026-03-25.dahlia"), dahliaOrLater("2026-06-01.dahlia")], [false, true, true]);
});

// The ui_mode Stripe receives is built in SQL, not here: zella_stripe_embedded_checkout.sql queues the Checkout Session
// body with 'ui_mode', v_mode (defaulting to 'custom', or the onboarding_checkout_mode setting, or 'hosted' for Stripe's
// page) and checks billing_checkouts.ui_mode in ('custom', 'hosted'); zella_signup_checkout.sql inserts 'custom' into
// billing_checkouts.ui_mode (a column list and a values list on different lines) and sends 'custom'. The scan reads every
// sql/*.sql file that names ui_mode (rollbacks excluded: they restore the earlier state) as whole statements (CodeAnt
// #924: a line by line read missed that insert): comments are blanked, the text is split on semicolons outside string
// literals, and in each statement an old value counts only where it is tied to ui_mode (or v_mode, or the
// onboarding_checkout_mode setting): the value under that column in an insert, a key and value pair, a default, a
// comparison or in list, or the right side of an assignment.
const SQL_UI_MODE_FILES = ["zella_stripe_embedded_checkout.sql", "zella_signup_checkout.sql"];
const OLD_MODE = "(custom|hosted|embedded)";
const MODE_KEY = "(?:ui_mode|v_mode|onboarding_checkout_mode)";
const OLD_LITERAL = new RegExp(`'"?${OLD_MODE}"?'`, "g");
const SQL_MODE_PATTERNS: RegExp[] = [
  new RegExp(`['"]${MODE_KEY}['"]\\s*[,:]\\s*('"?${OLD_MODE}"?'|"${OLD_MODE}")`, "gi"),   // 'ui_mode', 'custom' / "ui_mode": "custom"
  new RegExp(`\\b${MODE_KEY}\\b\\s*(?:=|<>|!=)\\s*'${OLD_MODE}'`, "gi"),                 // ui_mode = 'custom'
  new RegExp(`'${OLD_MODE}'\\s*(?:=|<>|!=)\\s*\\b${MODE_KEY}\\b`, "gi"),                 // 'custom' = ui_mode
  new RegExp(`\\b${MODE_KEY}\\b[^;,()]*?\\bdefault\\s+'${OLD_MODE}'`, "gi"),             // ui_mode text default 'custom'
];
// Blank comments (keeping every newline and offset) outside string literals and dollar quotes' strings.
function blankSqlComments(text: string): string {
  const out = text.split("");
  let i = 0;
  while (i < text.length) {
    const ch = text[i];
    if (ch === "'") { i++; while (i < text.length && !(text[i] === "'" && text[i + 1] !== "'")) i += text[i] === "'" ? 2 : 1; i++; continue; }
    if (ch === "-" && text[i + 1] === "-") { while (i < text.length && text[i] !== "\n") out[i++] = " "; continue; }
    if (ch === "/" && text[i + 1] === "*") {
      const e = text.indexOf("*/", i + 2), stop = e < 0 ? text.length : e + 2;
      for (; i < stop; i++) if (text[i] !== "\n") out[i] = " ";
      continue;
    }
    i++;
  }
  return out.join("");
}
// Statements as [start offset, text], split on semicolons outside string literals. A dollar quoted body is read as the
// statements inside it, which is what we want: the function bodies are where ui_mode is built.
function sqlStatements(code: string): Array<[number, string]> {
  const out: Array<[number, string]> = [];
  let start = 0, i = 0;
  while (i < code.length) {
    if (code[i] === "'") { i++; while (i < code.length && !(code[i] === "'" && code[i + 1] !== "'")) i += code[i] === "'" ? 2 : 1; i++; continue; }
    if (code[i] === ";") { out.push([start, code.slice(start, i)]); start = i + 1; }
    i++;
  }
  if (start < code.length) out.push([start, code.slice(start)]);
  return out;
}
// Split a parenthesised list's inside at top level commas, outside strings: [offset in s, item].
function topLevelItems(s: string, from: number, to: number): Array<[number, string]> {
  const out: Array<[number, string]> = [];
  let depth = 0, start = from, i = from;
  while (i < to) {
    const ch = s[i];
    if (ch === "'") { i++; while (i < to && !(s[i] === "'" && s[i + 1] !== "'")) i += s[i] === "'" ? 2 : 1; i++; continue; }
    if (ch === "(") depth++;
    else if (ch === ")") depth--;
    else if (ch === "," && depth === 0) { out.push([start, s.slice(start, i)]); start = i + 1; }
    i++;
  }
  out.push([start, s.slice(start, to)]);
  return out;
}
function closingParen(s: string, open: number): number {
  let depth = 0;
  for (let i = open; i < s.length; i++) {
    if (s[i] === "'") { i++; while (i < s.length && !(s[i] === "'" && s[i + 1] !== "'")) i += s[i] === "'" ? 2 : 1; continue; }
    if (s[i] === "(") depth++;
    else if (s[i] === ")" && --depth === 0) return i;
  }
  return -1;
}
function statementHits(st: string): Array<[number, string]> {
  const hits: Array<[number, string]> = [];
  for (const re of SQL_MODE_PATTERNS) {
    for (const m of st.matchAll(re)) {
      const lit = m.slice(1).find((g) => g && /^["']/.test(g)) ?? `'${m.slice(1).find(Boolean)}'`;
      const mode = m.slice(1).filter(Boolean).pop()!;
      hits.push([m.index! + m[0].lastIndexOf(lit), mode]);
    }
  }
  // in lists: ui_mode [not] in ('custom', 'hosted')
  for (const m of st.matchAll(new RegExp(`\\b${MODE_KEY}\\b\\s+(?:not\\s+)?in\\s*\\(`, "gi"))) {
    const open = m.index! + m[0].length - 1, close = closingParen(st, open);
    for (const l of st.slice(open, close).matchAll(OLD_LITERAL)) hits.push([open + l.index!, l[1]]);
  }
  // assignments: v_mode := <expression to the end of the statement>
  for (const m of st.matchAll(new RegExp(`\\b${MODE_KEY}\\b\\s*:=`, "gi"))) {
    const from = m.index! + m[0].length;
    for (const l of st.slice(from).matchAll(OLD_LITERAL)) hits.push([from + l.index!, l[1]]);
  }
  // inserts: the value under the ui_mode column, in each values tuple
  for (const m of st.matchAll(/\binsert\s+into\s+[\w."]+\s*\(/gi)) {
    const open = m.index! + m[0].length - 1, close = closingParen(st, open);
    if (close < 0) continue;
    const cols = topLevelItems(st, open + 1, close).map(([, c]) => c.trim().replace(/"/g, "").toLowerCase());
    const at = cols.indexOf("ui_mode");
    if (at < 0) continue;
    const rest = st.slice(close + 1).match(/^\s*values\s*/i);
    if (!rest) continue;
    let p = close + 1 + rest[0].length;
    while (st[p] === "(") {
      const end = closingParen(st, p);
      if (end < 0) break;
      const item = topLevelItems(st, p + 1, end)[at];
      const l = item && item[1].trim().match(new RegExp(`^'${OLD_MODE}'$`));
      if (l) hits.push([item[0] + item[1].indexOf("'"), l[1]]);
      const next = st.slice(end + 1).match(/^\s*,\s*/);
      if (!next) break;
      p = end + 1 + next[0].length;
    }
  }
  return hits;
}
function sqlOldUiModeUses(sources: Array<[string, string]>): string[] {
  const out: string[] = [];
  for (const [path, text] of sources) {
    const code = blankSqlComments(text);
    const seen = new Map<number, string>();
    for (const [start, st] of sqlStatements(code)) {
      if (!new RegExp(`\\b${MODE_KEY}\\b`, "i").test(st)) continue;
      for (const [off, mode] of statementHits(st)) seen.set(start + off, mode);
    }
    for (const [off, mode] of [...seen].sort((a, b) => a[0] - b[0])) {
      out.push(`${path}:${code.slice(0, off).split("\n").length} ui_mode ${mode.toLowerCase()}`);
    }
  }
  return out;
}
async function sqlSources(): Promise<Array<[string, string]>> {
  const dir = new URL("../../../../sql/", import.meta.url);
  const out: Array<[string, string]> = [];
  for await (const e of Deno.readDir(dir)) {
    if (!e.isFile || !e.name.endsWith(".sql")) continue;
    const text = await Deno.readTextFile(new URL(e.name, dir));
    if (/\bui_mode\b/.test(text)) out.push([`sql/${e.name}`, text]);
  }
  return out.sort((a, b) => a[0].localeCompare(b[0]));
}

Deno.test("the SQL guard itself: it finds a default, a constraint and a body value, and skips comments", () => {
  assertEquals(sqlOldUiModeUses([["x.sql", [
    "add column ui_mode text check (ui_mode in ('custom', 'hosted'));",
    "v_mode := coalesce(c.ui_mode, nullif(public.zella_setting('onboarding_checkout_mode', '\"custom\"'::jsonb) #>> '{}', ''), 'custom');",
    "'ui_mode', 'embedded', 'return_url', v_back,",
    "-- ui_mode \"hosted\" in a comment",
    "'ui_mode', 'elements', -- was 'custom'",
  ].join("\n")]]), ["x.sql:1 ui_mode custom", "x.sql:1 ui_mode hosted", "x.sql:2 ui_mode custom", "x.sql:2 ui_mode custom", "x.sql:3 ui_mode embedded"]);
});

Deno.test("the SQL guard reads whole statements: a multi-line insert, defaults, comparisons, and no unrelated literal", () => {
  assertEquals(sqlOldUiModeUses([["y.sql", [
    "insert into public.billing_checkouts (business_id, mode, created_by,", // 1
    "    selection_key, ui_mode)",                                          // 2
    "values (a.business_id, 'pay', auth.uid(),",                            // 3
    "    v_key, 'custom')",                                                 // 4
    "returning * into c;",                                                  // 5
    "insert into t (kind, ui_mode) values ('custom', 'elements'), ('x', 'hosted');", // 6: only the ui_mode column counts
    "alter table t add column ui_mode text not null",                       // 7
    "  default 'embedded';",                                                // 8
    "if v_mode not in ('custom',",                                          // 9
    "  'hosted') then v_mode :=",                                           // 10
    "  'custom'; end if;",                                                  // 11
    "update t set ui_mode", "  = 'hosted' where id = 1;",                   // 12, 13
    "select jsonb_build_object('ui_mode',", "  'embedded');",               // 14, 15
    "update t set ui_mode = 'elements', note = 'custom';",                  // 16: unrelated literal
    "select 'it''s; -- not a comment', 'ui_mode', 'custom';",               // 17: a string with ; and -- is still a string
    "/* ui_mode = 'hosted' */ select 1;",                                   // 18: block comment
  ].join("\n")]]), ["y.sql:4 ui_mode custom", "y.sql:6 ui_mode hosted", "y.sql:8 ui_mode embedded", "y.sql:9 ui_mode custom",
    "y.sql:10 ui_mode hosted", "y.sql:11 ui_mode custom", "y.sql:13 ui_mode hosted", "y.sql:15 ui_mode embedded", "y.sql:17 ui_mode custom"]);
});

Deno.test("with the pin flipped to dahlia, the SQL guard catches the signup checkout's multi-line insert", async () => {
  const uses = sqlOldUiModeUses(await sqlSources());
  const insertLine = (await Deno.readTextFile(new URL("../../../../sql/zella_signup_checkout.sql", import.meta.url)))
    .split("\n").findIndex((l) => /^\s*v_key, true, auth\.uid\(\), 'custom'\)/.test(l)) + 1;
  assert(insertLine > 0, "the signup checkout's insert values line is where this test expects it");
  assert(uses.includes(`sql/zella_signup_checkout.sql:${insertLine} ui_mode custom`), `missed the multi-line insert: ${uses.join(", ")}`);
});

Deno.test("pin past Clover only after the SQL that builds and constrains ui_mode is renamed", async () => {
  const sources = await sqlSources();
  for (const f of SQL_UI_MODE_FILES) assert(sources.some(([p]) => p === `sql/${f}`), `sql/${f} must be read by the guard`);
  const uses = sqlOldUiModeUses(sources);
  assert(uses.length > 0 || dahliaOrLater(STRIPE_API_VERSION), "the scan should still see today's 'custom' and 'hosted' in the SQL");
  if (dahliaOrLater(STRIPE_API_VERSION)) {
    assertEquals(uses, [], `STRIPE_API_VERSION ${STRIPE_API_VERSION} refuses these ui_mode values in the SQL; rename them first`);
  }
});

Deno.test("pin past Clover only after the ui_mode renames (custom, hosted, embedded are refused by dahlia)", async () => {
  const uses = oldUiModeUses(await functionSources());
  assert(uses.length > 0 || dahliaOrLater(STRIPE_API_VERSION), "the scan should still see today's custom and hosted values");
  if (dahliaOrLater(STRIPE_API_VERSION)) {
    assertEquals(uses, [], `STRIPE_API_VERSION ${STRIPE_API_VERSION} refuses these ui_mode values; rename them first`);
  }
});
