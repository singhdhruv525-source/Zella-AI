import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { BILL_PROVIDERS, CARTESIA_VERSION, CHECKS_OFF, OWNERS_ONLY, PROVIDER_HEALTH_PERMISSIONS, SERVER_CHECKED, STRIPE_MAX_PAGES,
  checkDetail, providerHealthHandlers } from "./provider_health.ts";
import { CARTESIA_VERSION as SAMPLE_CARTESIA_VERSION } from "../voice-sample/logic.ts";
import { permissionFor } from "./index.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const K = { InputError };
const SECRET = "sk_live_must_never_leave_the_server_123";
type Call = { fn: string; args: Record<string, unknown> };

// a fake database: rpc answers by name; records every call
function db(answers: Record<string, unknown | ((a: Record<string, unknown>) => { data?: unknown; error?: { message: string } })>) {
  const calls: Call[] = [];
  const admin = { rpc: async (fn: string, args: Record<string, unknown> = {}) => {
    calls.push({ fn, args });
    const a = answers[fn];
    if (typeof a === "function") { const r = a(args); return { data: r.data ?? null, error: r.error ?? null }; }
    return { data: a ?? null, error: null };
  } } as unknown as SupabaseClient;
  return { admin, calls };
}
// a fake fetch: answers by URL prefix; records what was asked (url and headers)
function net(routes: [string, number | "throw", unknown?][]) {
  const asked: { url: string; headers: Record<string, string> }[] = [];
  const f = async (url: string, init?: RequestInit) => {
    asked.push({ url, headers: (init?.headers ?? {}) as Record<string, string> });
    const r = routes.find(([p]) => url.startsWith(p));
    if (!r || r[1] === "throw") throw new TypeError("network down");
    return new Response(JSON.stringify(r[2] ?? {}), { status: r[1] });
  };
  return { f, asked };
}
const envOf = (set: Record<string, string>) => (n: string) => set[n];
const NOW = () => new Date("2026-12-16T12:00:00Z");

Deno.test("every action has a permission, through the dispatcher's one lookup", () => {
  for (const a of Object.keys(PROVIDER_HEALTH_PERMISSIONS)) assertEquals(permissionFor(a), "businesses.view", a);
});

Deno.test("Cartesia is asked with the same API version voice-sample sends", () => {
  assertEquals(CARTESIA_VERSION, SAMPLE_CARTESIA_VERSION);
});

Deno.test("checks: refused while provider checks are off, and nothing is asked", async () => {
  const { admin, calls } = db({ zella_provider_checks_live: false });
  const { f, asked } = net([]);
  const h = providerHealthHandlers(admin, {}, "u1", K, envOf({ STRIPE_SECRET_KEY: SECRET }), f, NOW);
  const e = await assertRejects(() => h.handlers.provider_check(), InputError);
  assertEquals(e.message, CHECKS_OFF);
  assertEquals(asked.length, 0);
  assertEquals(calls.filter((c) => c.fn === "zella_record_provider_check").length, 0);
});

Deno.test("checks: each of the three asked once, read only, its key only in its own request, recorded by status only", async () => {
  const { admin, calls } = db({ zella_provider_checks_live: true, zella_record_provider_check: "ok" });
  const { f, asked } = net([
    ["https://api.stripe.com/v1/balance", 200, { secret_account: "acct_x" }],
    ["https://api.cartesia.ai/voices", 401, { error: "bad key" }],
    ["https://api.elevenlabs.io/v1/user", "throw"],
  ]);
  const env = envOf({ STRIPE_SECRET_KEY: SECRET, CARTESIA_API_KEY: SECRET + "c", ELEVENLABS_API_KEY: SECRET + "e" });
  const out = await providerHealthHandlers(admin, {}, "u1", K, env, f, NOW).handlers.provider_check() as { results: Record<string, unknown>[] };
  // n8n is checked last, through its own API (here its key isn't added)
  assertEquals(out.results.map((r) => [r.provider, r.ok, r.detail]), [["stripe", true, "ok"], ["cartesia", false, "key rejected (401)"], ["elevenlabs", false, "no answer"],
    ["n8n", false, "key not added"]]);
  assertEquals(out.results[0].checked_at, "2026-12-16T12:00:00.000Z");
  assertEquals(asked.map((a) => a.url), ["https://api.stripe.com/v1/balance", "https://api.cartesia.ai/voices?limit=1", "https://api.elevenlabs.io/v1/user"]);
  assertEquals(asked[0].headers.Authorization, `Bearer ${SECRET}`);
  assertEquals(asked[1].headers["cartesia-version"], CARTESIA_VERSION);
  assertEquals(asked[2].headers["xi-api-key"], SECRET + "e");
  const recs = calls.filter((c) => c.fn === "zella_record_provider_check").map((c) => c.args);
  assertEquals(recs, [{ p_provider: "stripe", p_ok: true, p_detail: "ok" }, { p_provider: "cartesia", p_ok: false, p_detail: "key rejected (401)" },
    { p_provider: "elevenlabs", p_ok: false, p_detail: "no answer" }, { p_provider: "n8n", p_ok: false, p_detail: "key not added" }]);
  // no key and no answer's text ever leaves: not in the result, not in what was recorded
  assert(!JSON.stringify(out).includes(SECRET) && !JSON.stringify(recs).includes(SECRET));
  assert(!JSON.stringify(out).includes("acct_x") && !JSON.stringify(recs).includes("bad key"));
});

Deno.test("checks: a service whose key isn't added is recorded as such and never called", async () => {
  const { admin, calls } = db({ zella_provider_checks_live: true, zella_record_provider_check: "failed" });
  const { f, asked } = net([["https://api.stripe.com", 200]]);
  const out = await providerHealthHandlers(admin, {}, "u1", K, envOf({ STRIPE_SECRET_KEY: SECRET }), f, NOW).handlers.provider_check() as { results: Record<string, unknown>[] };
  assertEquals(asked.length, 1);
  assertEquals(out.results.slice(1).map((r) => [r.provider, r.ok, r.detail]), [["cartesia", false, "key not added"], ["elevenlabs", false, "key not added"],
    ["n8n", false, "key not added"]]);
  assertEquals(calls.filter((c) => c.fn === "zella_record_provider_check").length, 4);
});

Deno.test("checks: only https or a local address replaces a service's address", async () => {
  const { admin } = db({ zella_provider_checks_live: true, zella_record_provider_check: "ok" });
  const { f, asked } = net([["http://127.0.0.1:9", 200], ["https://api.cartesia.ai", 200], ["https://api.elevenlabs.io", 200]]);
  await providerHealthHandlers(admin, {}, "u1", K, envOf({ STRIPE_SECRET_KEY: "k", CARTESIA_API_KEY: "k", ELEVENLABS_API_KEY: "k",
    STRIPE_API_BASE: "http://127.0.0.1:9", CARTESIA_API_BASE: "http://evil.example.com" }), f, NOW).handlers.provider_check();
  assertEquals(asked[0].url, "http://127.0.0.1:9/v1/balance");
  assertEquals(asked[1].url, "https://api.cartesia.ai/voices?limit=1");
});

Deno.test("the server checks only the three whose keys it holds", () => {
  assertEquals(SERVER_CHECKED, ["stripe", "cartesia", "elevenlabs"]);
  assertEquals(checkDetail(204), "ok"); assertEquals(checkDetail(403), "key rejected (403)"); assertEquals(checkDetail(500), "HTTP 500");
});

Deno.test("costs: only the two owners; Stripe fees summed by currency over every page since the 1st of the month", async () => {
  const no = db({ zella_platform_is_approver: false });
  const e = await assertRejects(() => providerHealthHandlers(no.admin, {}, "u5", K, envOf({ STRIPE_SECRET_KEY: SECRET }), net([]).f, NOW).handlers.provider_costs(), InputError);
  assertEquals(e.message, OWNERS_ONLY);
  const { admin } = db({ zella_platform_is_approver: true });
  let page = 0;
  const asked: string[] = [];
  const f = async (url: string) => {
    asked.push(url); page++;
    const body = page === 1
      ? { has_more: true, data: [{ id: "txn_1", fee: 59, currency: "usd" }, { id: "txn_2", fee: 30, currency: "usd" }] }
      : { has_more: false, data: [{ id: "txn_3", fee: 100, currency: "cad" }, { id: "txn_4", fee: "x", currency: "usd" }] };
    return new Response(JSON.stringify(body), { status: 200 });
  };
  const out = await providerHealthHandlers(admin, {}, "u1", K, envOf({ STRIPE_SECRET_KEY: SECRET }), f, NOW).handlers.provider_costs();
  assertEquals(out, { stripe: { fees: { USD: 89, CAD: 100 }, complete: true, available: true } });
  const since = String(Date.UTC(2026, 11, 1) / 1000);
  assert(asked[0].includes(`created%5Bgte%5D=${since}`) && !asked[0].includes("starting_after"));
  assert(asked[1].includes("starting_after=txn_2"));
});

Deno.test("costs: a failed or endless read says it isn't complete, never a smaller total as the whole", async () => {
  const { admin } = db({ zella_platform_is_approver: true });
  let n = 0;
  const failing = async () => { n++; return n === 1 ? new Response(JSON.stringify({ has_more: true, data: [{ id: "a", fee: 5, currency: "usd" }] })) : new Response("{}", { status: 500 }); };
  assertEquals(await providerHealthHandlers(admin, {}, "u1", K, envOf({ STRIPE_SECRET_KEY: "k" }), failing, NOW).handlers.provider_costs(),
    { stripe: { fees: { USD: 5 }, complete: false, available: true } });
  let m = 0;
  const endless = async () => { m++; return new Response(JSON.stringify({ has_more: true, data: [{ id: "t" + m, fee: 1, currency: "usd" }] })); };
  const out = await providerHealthHandlers(admin, {}, "u1", K, envOf({ STRIPE_SECRET_KEY: "k" }), endless, NOW).handlers.provider_costs() as { stripe: { fees: Record<string, number>; complete: boolean } };
  assertEquals(m, STRIPE_MAX_PAGES); assertEquals(out.stripe.complete, false); assertEquals(out.stripe.fees.USD, STRIPE_MAX_PAGES);
  // no Stripe key: nothing asked, said as not available
  assertEquals(await providerHealthHandlers(admin, {}, "u1", K, envOf({}), net([]).f, NOW).handlers.provider_costs(),
    { stripe: { fees: {}, complete: false, available: false } });
});

Deno.test("bills: the month and amount are checked before the database; the database decides who and audits", async () => {
  const { admin, calls } = db({ zella_provider_bill_set: (a: Record<string, unknown>) => ({ data: { provider: a.p_provider, amount_cents: a.p_amount_cents } }),
    zella_provider_bills: { month: "2026-12-01", rows: [] } });
  const h = (fields: Record<string, unknown>) => providerHealthHandlers(admin, fields, "u1", K, envOf({}), net([]).f, NOW);
  for (const bad of [{ provider: "acme", month: "2026-12", amountCents: 1 }, { provider: "n8n", month: "2026-13", amountCents: 1 },
    { provider: "n8n", month: "12/2026", amountCents: 1 }, { provider: "n8n", month: "2026-12", amountCents: -1 },
    { provider: "n8n", month: "2026-12", amountCents: 1.5 }, { provider: "n8n", month: "2026-12", amountCents: "500" },
    { provider: "n8n", month: "2026-12", amountCents: 100_000_001 }, { provider: "n8n", month: "2026-12", amountCents: 1, note: "x".repeat(201) }]) {
    await assertRejects(() => h(bad).handlers.provider_bill_set(), InputError);
  }
  assertEquals(calls.length, 0);
  assertEquals(await h({ provider: "n8n", month: "2026-12", amountCents: 5000, note: "Dec" }).handlers.provider_bill_set(), { provider: "n8n", amount_cents: 5000 });
  assertEquals(calls[0], { fn: "zella_provider_bill_set", args: { p_actor: "u1", p_provider: "n8n", p_month: "2026-12-01", p_amount_cents: 5000, p_currency: "USD", p_note: "Dec" } });
  await h({ month: "2026-12" }).handlers.provider_bills();
  assertEquals(calls[1], { fn: "zella_provider_bills", args: { p_actor: "u1", p_month: "2026-12-01" } });
  await assertRejects(() => h({ month: "" }).handlers.provider_bills(), InputError);
  assertEquals(BILL_PROVIDERS.length, 16);
});

Deno.test("bills: a database refusal is said in words, and anyone but the two owners is told so", async () => {
  const { admin } = db({ zella_provider_bills: () => ({ error: { message: "APPROVER_REQUIRED" } }),
    zella_provider_bill_set: () => ({ error: { message: "INVALID_CURRENCY" } }) });
  const h = (fields: Record<string, unknown>) => providerHealthHandlers(admin, fields, "u5", K, envOf({}), net([]).f, NOW);
  const e = await assertRejects(() => h({ month: "2026-12" }).handlers.provider_bills(), InputError);
  assertEquals([e.message, (e as InputError).status], [OWNERS_ONLY, 403]);
  const c = await assertRejects(() => h({ provider: "n8n", month: "2026-12", amountCents: 1, currency: "JPY" }).handlers.provider_bill_set(), InputError);
  assertEquals(c.message, "Choose USD, CAD, GBP, EUR or AUD.");
});

// CodeAnt on #862 (4992330069): a check never follows a redirect, so a key is sent only to its own service's address
Deno.test("checks never follow a redirect: every request says redirect error", async () => {
  const { admin } = db({ zella_provider_checks_live: true, zella_record_provider_check: "ok" });
  const modes: (string | undefined)[] = [];
  const f = async (_url: string, init?: RequestInit) => { modes.push(init?.redirect); return new Response("{}", { status: 200 }); };
  const env = envOf({ STRIPE_SECRET_KEY: SECRET, CARTESIA_API_KEY: SECRET + "c", ELEVENLABS_API_KEY: SECRET + "e" });
  await providerHealthHandlers(admin, {}, "u1", K, env, f, NOW).handlers.provider_check();
  assert(modes.length >= 3);
  assertEquals(modes.filter((m) => m !== "error"), []);
});
