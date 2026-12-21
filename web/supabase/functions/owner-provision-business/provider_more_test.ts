import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { LOW_TELNYX_DOLLARS, PROVIDER_MORE_PERMISSIONS, STATUS_PAGES, providerMoreHandlers } from "./provider_more.ts";
import { providerHealthHandlers } from "./provider_health.ts";
import { permissionFor } from "./index.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const K = { InputError };
const SECRET = "KEY_must_never_leave_the_server_456";
type Call = { fn: string; args: Record<string, unknown> };

// a fake database: rpc answers by name, from(table) answers by table (rows, "missing" or "fail"); records every call
function db(rpcs: Record<string, unknown | ((a: Record<string, unknown>) => { data?: unknown; error?: { message: string } })>,
  tables: Record<string, Record<string, unknown>[] | "missing" | "fail"> = {}) {
  const calls: Call[] = []; const asked: { table: string; filters: string[] }[] = [];
  const admin = {
    rpc: async (fn: string, args: Record<string, unknown> = {}) => {
      calls.push({ fn, args });
      const a = rpcs[fn];
      if (typeof a === "function") { const r = a(args); return { data: r.data ?? null, error: r.error ?? null }; }
      return { data: a ?? null, error: null };
    },
    from: (table: string) => {
      const rec = { table, filters: [] as string[] }; asked.push(rec);
      const t = tables[table];
      let rows = Array.isArray(t) ? t : [];
      const answer = () => t === "missing" ? { data: null, error: { code: "42P01", message: "relation does not exist" } }
        : t === "fail" ? { data: null, error: { code: "57014", message: "statement timeout" } } : { data: rows, error: null };
      const q: any = {
        select: (c: string) => { rec.filters.push(`select ${c}`); return q; },
        // like the database: only matching rows, and none whose column is null
        eq: (c: string, v: unknown) => { rec.filters.push(`${c}=${v}`); rows = rows.filter((r) => !(c in r) || r[c] === v); return q; },
        not: (c: string, op: string, v: unknown) => { rec.filters.push(`${c} not ${op} ${v}`); rows = rows.filter((r) => r[c] !== null && r[c] !== undefined); return q; },
        order: () => q, limit: async () => answer(),
      };
      return q;
    },
  } as unknown as SupabaseClient;
  return { admin, calls, asked };
}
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
const h = (admin: SupabaseClient, fields: Record<string, unknown>, env: (n: string) => string | undefined, f: any) =>
  providerMoreHandlers(admin, fields, "u1", K, env, f, NOW).handlers;

Deno.test("every action has a permission, through the dispatcher's one lookup", () => {
  for (const a of Object.keys(PROVIDER_MORE_PERMISSIONS)) assertEquals(permissionFor(a), "businesses.view", a);
});

Deno.test("balances: Telnyx money for the owners only, ElevenLabs characters for everyone, Cartesia says why not; keys never leave", async () => {
  const { f, asked } = net([
    ["https://api.telnyx.com/v2/balance", 200, { data: { balance: "12.50", credit_limit: "0.00", available_credit: "12.50", currency: "USD", record_type: "balance" } }],
    ["https://api.elevenlabs.io/v1/user/subscription", 200, { character_count: 85000, character_limit: 100000, next_character_count_reset_unix: 1767225600, tier: "creator" }],
  ]);
  const env = envOf({ TELNYX_API_KEY: SECRET, ELEVENLABS_API_KEY: SECRET + "e", CARTESIA_API_KEY: SECRET + "c" });
  const owner = await h(db({ zella_platform_is_approver: true }).admin, {}, env, f).provider_balances() as any;
  assertEquals(owner.telnyx, { available: true, balance: 12.5, creditLimit: 0, availableCredit: 12.5, currency: "USD", low: true,
    words: `Under $${LOW_TELNYX_DOLLARS}: calls and texts stop if the balance runs out.` });
  assertEquals(owner.elevenlabs.used, 85000);
  assertEquals(owner.elevenlabs.limit, 100000);
  assertEquals(owner.elevenlabs.percent, 85);
  assertEquals(owner.elevenlabs.low, true);
  assertEquals(owner.elevenlabs.resetsAt, "2026-01-01T00:00:00.000Z");
  assertEquals(owner.cartesia.available, false);
  assert(String(owner.cartesia.reason).length > 0);
  assertEquals(asked[0].headers.Authorization, `Bearer ${SECRET}`);
  assertEquals(asked[1].headers["xi-api-key"], SECRET + "e");
  assert(!asked.some((a) => a.url.includes("cartesia")), "Cartesia is never asked");
  // anyone else: whether it is low, never the money
  const other = await h(db({ zella_platform_is_approver: false }).admin, {}, env, f).provider_balances() as any;
  assertEquals(other.telnyx, { available: true, ownersOnly: true, low: true, words: `Under $${LOW_TELNYX_DOLLARS}: calls and texts stop if the balance runs out.` });
  assertEquals(other.elevenlabs.percent, 85);
  const text = JSON.stringify([owner, other]);
  assert(!text.includes(SECRET) && !text.includes("creator") && !text.includes("record_type"));
});

Deno.test("balances: no key, a refused key or no answer each say so, never a balance of 0", async () => {
  const none = await h(db({ zella_platform_is_approver: true }).admin, {}, envOf({}), net([]).f).provider_balances() as any;
  assertEquals(none.telnyx, { available: false, reason: "key not added" });
  assertEquals(none.elevenlabs, { available: false, reason: "key not added" });
  const { f } = net([["https://api.telnyx.com", 401, { errors: [{ detail: "bad" }] }], ["https://api.elevenlabs.io", "throw"]]);
  const bad = await h(db({ zella_platform_is_approver: true }).admin, {}, envOf({ TELNYX_API_KEY: SECRET, ELEVENLABS_API_KEY: SECRET }), f).provider_balances() as any;
  assertEquals(bad.telnyx, { available: false, reason: "key rejected (401)" });
  assertEquals(bad.elevenlabs, { available: false, reason: "no answer" });
});

Deno.test("last seen: the newest time from each service's own records, times only; missing and failed reads say so", async () => {
  const { admin, asked } = db({}, {
    billing_events: [{ received_at: "2026-12-16T11:59:00Z", payload: { secret: "x" } }],
    sms_messages: [{ created_at: "2026-12-16T11:00:00Z", message_body: "hello there" }],
    calls: [{ created_at: "2026-12-16T10:00:00Z" }],
    email_events: [],
    meta_events: "missing",
    google_lead_events: "fail",
    calendar_connections: [{ provider: "google", last_pulled_at: "2026-12-16T11:58:00Z" }, { provider: "microsoft", last_pulled_at: null }],
    automation_events: [{ processed_at: "2026-12-16T11:59:30Z" }],
  });
  const out = await h(admin, {}, envOf({}), net([]).f).provider_last_seen() as any;
  assertEquals(out.stripe, { state: "ok", at: "2026-12-16T11:59:00Z" });
  assertEquals(out.telnyx, { state: "ok", at: "2026-12-16T11:00:00Z" });
  assertEquals(out.vapi.at, "2026-12-16T10:00:00Z");
  assertEquals(out.resend, { state: "ok", at: null });
  assertEquals(out.meta, { state: "not_installed" });
  assertEquals(out["google-ads"], { state: "failed" });
  assertEquals(out.google.at, "2026-12-16T11:58:00Z");
  assertEquals(out.microsoft.at, null);
  assertEquals(out.n8n.at, "2026-12-16T11:59:30Z");
  // only Stripe's own events, only inbound texts, only calendars of that provider
  assert(asked.some((a) => a.table === "billing_events" && a.filters.includes("provider=stripe")));
  assert(asked.some((a) => a.table === "sms_messages" && a.filters.includes("direction=inbound")));
  const text = JSON.stringify(out);
  assert(!text.includes("hello there") && !text.includes("secret"), "content never leaves");
});

Deno.test("status pages: each confirmed page's own word; a slow or broken one is unknown and never blocks the rest", async () => {
  assert(STATUS_PAGES.length > 0);
  for (const p of STATUS_PAGES) assert(p.url.startsWith("https://") && p.url.endsWith("/api/v2/status.json"), p.provider);
  const routes: [string, number | "throw", unknown?][] = STATUS_PAGES.map((p, i) => [p.url, i === 0 ? "throw" : 200,
    { status: { indicator: i === 1 ? "major" : "none", description: i === 1 ? "Partial outage" : "All Systems Operational" }, page: { id: "x" } }]);
  const out = await h(db({}).admin, {}, envOf({}), net(routes).f).provider_status_pages() as any;
  assertEquals(out.pages.length, STATUS_PAGES.length);
  assertEquals(out.pages[0].indicator, "unknown");
  assertEquals(out.pages[1].indicator, "major");
  assertEquals(out.pages[1].description, "Partial outage");
  assert(out.pages.every((p: any) => typeof p.url === "string" && !p.url.includes("/api/")), "the link is the page people read");
  // a made up indicator is unknown, never passed through
  const odd = await h(db({}).admin, {}, envOf({}), net(STATUS_PAGES.map((p) => [p.url, 200, { status: { indicator: "<b>", description: "x" } }])).f).provider_status_pages() as any;
  assert(odd.pages.every((p: any) => p.indicator === "unknown"));
});

Deno.test("budgets: the database decides who; the check runs after the read; input checked in words", async () => {
  const { admin, calls } = db({ zella_provider_budgets: { month: "2026-12-01", rows: [] }, zella_provider_budget_check: [] });
  await h(admin, {}, envOf({}), net([]).f).provider_budgets();
  assertEquals(calls.map((c) => c.fn), ["zella_provider_budgets", "zella_provider_budget_check"]);
  assertEquals(calls[0].args, { p_actor: "u1" });
  const refused = db({ zella_provider_budgets: () => ({ error: { message: "APPROVER_REQUIRED" } }) });
  const e = await assertRejects(() => h(refused.admin, {}, envOf({}), net([]).f).provider_budgets(), InputError);
  assertEquals((e as InputError).status, 403);
  assertEquals(refused.calls.filter((c) => c.fn === "zella_provider_budget_check").length, 0, "no check for someone refused");
  const set = db({ zella_provider_budget_set: { provider: "vapi", monthly_cents: 30000 } });
  await h(set.admin, { provider: "vapi", monthlyCents: 30000 }, envOf({}), net([]).f).provider_budget_set();
  assertEquals(set.calls[0].args, { p_actor: "u1", p_provider: "vapi", p_monthly_cents: 30000, p_currency: "USD" });
  await h(set.admin, { provider: "vapi", monthlyCents: null }, envOf({}), net([]).f).provider_budget_set();
  assertEquals(set.calls[1].args.p_monthly_cents, null, "null removes the budget");
  for (const bad of [{ provider: "acme", monthlyCents: 1 }, { provider: "vapi", monthlyCents: -1 }, { provider: "vapi", monthlyCents: 1.5 }, { provider: "vapi" }]) {
    await assertRejects(() => h(set.admin, bad, envOf({}), net([]).f).provider_budget_set(), InputError);
  }
});

Deno.test("cost history: months from the database, Stripe only for this month and said so", async () => {
  const { admin, calls } = db({ zella_provider_cost_history: { months: [{ month: "2026-12-01", spend: [] }] }, zella_platform_is_approver: true });
  const { f } = net([["https://api.stripe.com/v1/balance_transactions", 200, { data: [{ id: "t1", fee: 290, currency: "usd" }], has_more: false }]]);
  const out = await h(admin, { months: 6 }, envOf({ STRIPE_SECRET_KEY: SECRET }), f).provider_cost_history() as any;
  assertEquals(calls.find((c) => c.fn === "zella_provider_cost_history")?.args, { p_actor: "u1", p_months: 6 });
  assertEquals(out.months.length, 1);
  assertEquals(out.stripe, { month: "2026-12-01", fees: { USD: 290 }, complete: true, available: true, olderMonths: false });
  await assertRejects(() => h(admin, { months: 13 }, envOf({}), net([]).f).provider_cost_history(), InputError);
});

Deno.test("provider_check also checks n8n itself through its own API, and records it", async () => {
  const { admin, calls } = (() => {
    const c: Call[] = [];
    const a = { rpc: async (fn: string, args: Record<string, unknown> = {}) => { c.push({ fn, args }); return { data: fn === "zella_provider_checks_live" ? true : "ok", error: null }; } } as unknown as SupabaseClient;
    return { admin: a, calls: c };
  })();
  const { f } = net([["https://n8n.example.test/api/v1/workflows", 200, { data: [], nextCursor: null }]]);
  const env = envOf({ N8N_API_KEY: SECRET, N8N_API_URL: "https://n8n.example.test" });
  const out = await providerHealthHandlers(admin, {}, "u1", K, env, f, NOW).handlers.provider_check() as { results: Record<string, unknown>[] };
  const n8n = out.results.find((r) => r.provider === "n8n");
  assertEquals([n8n?.ok, n8n?.detail], [true, "ok"]);
  assert(calls.some((c) => c.fn === "zella_record_provider_check" && c.args.p_provider === "n8n" && c.args.p_ok === true));
  assert(!JSON.stringify(out).includes(SECRET));
});
