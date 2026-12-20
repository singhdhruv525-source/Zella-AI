// Admin dashboard, Providers page, round 2 (owner, 16 Dec 2026: "yes add everything"): balances and allowances left,
// the last update each service sent Zella Voice, monthly budgets, the services' own public status pages, and six months
// of costs (sql/zella_provider_budgets.sql).
//
// Every action runs after index.ts has checked the caller's sign in, two step sign in, platform role and the
// permission in PROVIDER_MORE_PERMISSIONS (all businesses.view; money is decided by the database's approver check, the
// two Zella Voice owners only, as voice costs, AP10). Read only towards every service: GET requests, 10 s each (5 s for
// a status page). Keys go only in the request to their own service and never into an answer or a log; an answer keeps
// only the fields named below.
//   provider_balances      {} -> { telnyx, elevenlabs, cartesia }
//       telnyx      owners: { available: true, balance, creditLimit, availableCredit, currency, low, words }
//                   others: { available: true, ownersOnly: true, low, words }   (whether it is low, never the money)
//       elevenlabs  { available: true, used, limit, percent, resetsAt, low, words }   (characters, not money)
//       cartesia    { available: false, reason }   (no read only credits address is documented for API keys)
//       a service that can't be read: { available: false, reason: "key not added" | "key rejected (401)" | "HTTP 500" | "no answer" }
//   provider_last_seen     {} -> { stripe, telnyx, vapi, resend, meta, "google-ads", google, microsoft, n8n }
//       each { state: "ok", at: ISO time or null } | { state: "not_installed" } | { state: "failed" }; times only
//   provider_status_pages  {} -> { pages: [{ provider, indicator: none|minor|major|critical|maintenance|unknown, description, url }] }
//   provider_budgets       {} -> zella_provider_budgets (owners), then zella_provider_budget_check raises any 80% / 100% alert
//   provider_budget_set    { provider, monthlyCents: whole cents | null (removes), currency? } -> the saved row
//   provider_cost_history  { months?: 1 to 12, default 6 } -> { months: [{ month, spend: [{ provider, currency, cents, from_bill, from_voice }] }],
//                            stripe: { month, fees, complete, available, olderMonths: false } }   (owners)

import type { SupabaseClient } from "@supabase/supabase-js";
import { BILL_PROVIDERS, OWNERS_ONLY, checkDetail, providerHealthHandlers } from "./provider_health.ts";

type Json = Record<string, unknown>;
type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;
type Kit = { InputError: new (message: string, status?: number) => Error };
type Env = (name: string) => string | undefined;

export const PROVIDER_MORE_PERMISSIONS: Record<string, string> = {
  provider_balances: "businesses.view",
  provider_last_seen: "businesses.view",
  provider_status_pages: "businesses.view",
  provider_budgets: "businesses.view",       // the database's approver check decides who
  provider_budget_set: "businesses.view",    // the same, and it audits
  provider_cost_history: "businesses.view",  // the same
};

export const BALANCE_TIMEOUT_MS = 10_000;
export const STATUS_TIMEOUT_MS = 5_000;
// under this much available credit, Telnyx's balance is low (calls and texts stop when it runs out)
export const LOW_TELNYX_DOLLARS = 20;
// over this share of ElevenLabs' monthly characters used, it is low
export const LOW_ELEVENLABS_PERCENT = 80;

// Public status pages confirmed to be Statuspage pages (they answer /api/v2/status.json). Other services aren't listed
// until their page is confirmed: Vapi, Stripe, Resend, Cartesia, ElevenLabs, n8n, Google, Microsoft, Meta and Shopify.
export const STATUS_PAGES: { provider: string; url: string; page: string }[] = [
  { provider: "telnyx", url: "https://status.telnyx.com/api/v2/status.json", page: "https://status.telnyx.com" },
  { provider: "anthropic", url: "https://status.anthropic.com/api/v2/status.json", page: "https://status.anthropic.com" },
  { provider: "supabase", url: "https://status.supabase.com/api/v2/status.json", page: "https://status.supabase.com" },
];
const INDICATORS = new Set(["none", "minor", "major", "critical", "maintenance"]);

function base(env: Env, name: string, fallback: string) {
  const v = (env(name) ?? "").trim().replace(/\/+$/, "");
  if (!v) return fallback;
  return /^https:\/\//.test(v) || /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(v) ? v : fallback;
}
const num = (v: unknown) => { const n = Number(v); return Number.isFinite(n) ? n : null; };
const MISSING = new Set(["42P01", "42703", "PGRST205", "PGRST204"]);

async function owners<T>(p: PromiseLike<{ data: T; error: { message?: string } | null }>, k: Kit): Promise<T> {
  const { data, error } = await p;
  if (error) {
    const m = String(error.message ?? "");
    if (/^APPROVER_REQUIRED\b/.test(m)) throw new k.InputError(OWNERS_ONLY, 403);
    if (/^INVALID_PROVIDER\b/.test(m)) throw new k.InputError("Choose one of the services on the Providers page.");
    if (/^INVALID_AMOUNT\b/.test(m)) throw new k.InputError("Enter a budget from $0 to $1,000,000 a month.");
    if (/^INVALID_CURRENCY\b/.test(m)) throw new k.InputError("Choose USD, CAD, GBP, EUR or AUD.");
    if (/^INVALID_MONTHS\b/.test(m)) throw new k.InputError("Choose 1 to 12 months.");
    throw error;
  }
  return data;
}

export function providerMoreHandlers(admin: SupabaseClient, fields: Json, userId: string, k: Kit,
  env: Env = (n) => Deno.env.get(n), fetchImpl: FetchLike = fetch, now: () => Date = () => new Date()) {

  const ask = async (url: string, headers: Record<string, string>, ms: number): Promise<{ status: number | null; body: Json | null }> => {
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), ms);
    try {
      const r = await fetchImpl(url, { method: "GET", headers, signal: ctl.signal, redirect: "error" });
      let body: Json | null = null;
      try { body = await r.json() as Json; } catch { body = null; }
      return { status: r.status, body };
    } catch {
      return { status: null, body: null };
    } finally {
      clearTimeout(timer);
    }
  };
  const failed = (status: number | null) => ({ available: false, reason: checkDetail(status) });
  const isApprover = async () => {
    const { data, error } = await admin.rpc("zella_platform_is_approver", { p_actor: userId });
    if (error) throw error;
    return data === true;
  };

  const provider_balances = async () => {
    const approver = await isApprover();
    const telnyx = await (async () => {
      const key = env("TELNYX_API_KEY");
      if (!key) return { available: false, reason: "key not added" };
      // TELNYX_API_BASE includes /v2, as providers.ts reads it
      const r = await ask(`${base(env, "TELNYX_API_BASE", "https://api.telnyx.com/v2")}/balance`, { Authorization: `Bearer ${key}` }, BALANCE_TIMEOUT_MS);
      const d = r.body && typeof r.body.data === "object" ? r.body.data as Json : null;
      if (r.status === null || r.status < 200 || r.status >= 300 || !d) return failed(r.status);
      const balance = num(d.balance), creditLimit = num(d.credit_limit) ?? 0;
      const availableCredit = num(d.available_credit) ?? (balance === null ? null : balance + creditLimit);
      if (balance === null || availableCredit === null) return failed(null);
      const low = availableCredit < LOW_TELNYX_DOLLARS;
      const words = low ? `Under $${LOW_TELNYX_DOLLARS}: calls and texts stop if the balance runs out.` : "";
      const currency = typeof d.currency === "string" && /^[A-Z]{3}$/i.test(d.currency) ? d.currency.toUpperCase() : "USD";
      return approver ? { available: true, balance, creditLimit, availableCredit, currency, low, words }
        : { available: true, ownersOnly: true, low, words };
    })();
    const elevenlabs = await (async () => {
      const key = env("ELEVENLABS_API_KEY");
      if (!key) return { available: false, reason: "key not added" };
      const r = await ask(`${base(env, "ELEVENLABS_API_BASE", "https://api.elevenlabs.io")}/v1/user/subscription`, { "xi-api-key": key }, BALANCE_TIMEOUT_MS);
      if (r.status === null || r.status < 200 || r.status >= 300 || !r.body) return failed(r.status);
      const used = num(r.body.character_count), limit = num(r.body.character_limit), reset = num(r.body.next_character_count_reset_unix);
      if (used === null || limit === null || limit <= 0) return failed(null);
      const percent = Math.round((used / limit) * 100);
      const low = percent > LOW_ELEVENLABS_PERCENT;
      return { available: true, used, limit, percent, resetsAt: reset === null ? null : new Date(reset * 1000).toISOString(), low,
        words: low ? `Over ${LOW_ELEVENLABS_PERCENT}% of this month's characters used: voice samples and calls with its voices stop when they run out.` : "" };
    })();
    const cartesia = { available: false, reason: "Cartesia doesn't document a read only address for credits left, so Zella Voice doesn't read it. Check it in Cartesia." };
    return { telnyx, elevenlabs, cartesia, readAt: now().toISOString() };
  };

  // the newest time in one table (one column), with optional filters; never a row's content
  const newest = async (table: string, column: string, filters: [string, string][] = []): Promise<Json> => {
    let q: any = admin.from(table).select(column);
    for (const [c, v] of filters) q = q.eq(c, v);
    q = q.not(column, "is", null).order(column, { ascending: false });
    const { data, error } = await q.limit(1);
    if (error) return MISSING.has(String((error as Json).code)) ? { state: "not_installed" } : { state: "failed" };
    const v = Array.isArray(data) && data[0] ? (data[0] as Json)[column] : null;
    return { state: "ok", at: typeof v === "string" ? v : null };
  };

  const provider_last_seen = async () => {
    const [stripe, telnyx, vapi, resend, meta, googleAds, google, microsoft, n8n] = await Promise.all([
      newest("billing_events", "received_at", [["provider", "stripe"]]),    // Stripe's webhooks
      newest("sms_messages", "created_at", [["direction", "inbound"]]),      // a text Telnyx delivered to Zella Voice
      newest("calls", "created_at"),                                        // a call Vapi reported
      newest("email_events", "created_at"),                                  // Resend's delivery events
      newest("meta_events", "created_at"),                                   // Meta's webhooks
      newest("google_lead_events", "received_at"),                           // Google Ads lead forms
      newest("calendar_connections", "last_pulled_at", [["provider", "google"]]),
      newest("calendar_connections", "last_pulled_at", [["provider", "microsoft"]]),
      newest("automation_events", "processed_at"),                          // n8n finished a piece of work
    ]);
    return { stripe, telnyx, vapi, resend, meta, "google-ads": googleAds, google, microsoft, n8n, readAt: now().toISOString() };
  };

  const provider_status_pages = async () => {
    const pages = await Promise.all(STATUS_PAGES.map(async (p) => {
      const r = await ask(p.url, { accept: "application/json" }, STATUS_TIMEOUT_MS);
      const s = r.body && typeof r.body.status === "object" ? r.body.status as Json : null;
      const indicator = r.status === 200 && s && typeof s.indicator === "string" && INDICATORS.has(s.indicator) ? s.indicator : "unknown";
      const description = indicator !== "unknown" && typeof s?.description === "string" ? s.description.slice(0, 120) : "Couldn't be read just now";
      return { provider: p.provider, indicator, description, url: p.page };
    }));
    return { pages, readAt: now().toISOString() };
  };

  const provider_budgets = async () => {
    const out = await owners(admin.rpc("zella_provider_budgets", { p_actor: userId }), k);
    // raises a provider_budget alert at 80% and 100% (once per service, month and level); never blocks the read
    const check = await admin.rpc("zella_provider_budget_check");
    return { ...(out as Json), alerted: check.error ? null : check.data };
  };

  const provider_budget_set = async () => {
    const provider = typeof fields.provider === "string" ? fields.provider.trim() : "";
    if (!BILL_PROVIDERS.includes(provider)) throw new k.InputError("Choose one of the services on the Providers page.");
    if (!("monthlyCents" in fields)) throw new k.InputError("Enter a budget from $0 to $1,000,000 a month.");
    const cents = fields.monthlyCents;
    if (cents !== null && (typeof cents !== "number" || !Number.isInteger(cents) || cents < 0 || cents > 100_000_000)) {
      throw new k.InputError("Enter a budget from $0 to $1,000,000 a month.");
    }
    const currency = typeof fields.currency === "string" && fields.currency.trim() ? fields.currency.trim().toUpperCase() : "USD";
    return await owners(admin.rpc("zella_provider_budget_set", { p_actor: userId, p_provider: provider, p_monthly_cents: cents, p_currency: currency }), k);
  };

  const provider_cost_history = async () => {
    const months = fields.months === undefined ? 6 : fields.months;
    if (typeof months !== "number" || !Number.isInteger(months) || months < 1 || months > 12) throw new k.InputError("Choose 1 to 12 months.");
    const out = await owners(admin.rpc("zella_provider_cost_history", { p_actor: userId, p_months: months }), k) as Json;
    // Stripe's fees for this month only: older months would take many more pages of Stripe's records
    const d = now();
    const month = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}-01`;
    const costs = await providerHealthHandlers(admin, {}, userId, k, env, fetchImpl, now).handlers.provider_costs() as { stripe: Json };
    return { months: out.months ?? [], stripe: { month, ...costs.stripe, olderMonths: false } };
  };

  const handlers: Record<string, () => Promise<unknown>> = {
    provider_balances, provider_last_seen, provider_status_pages, provider_budgets, provider_budget_set, provider_cost_history,
  };
  // the database writes the audit row for a budget; everything else only reads
  const audited: Record<string, (result: Json) => unknown> = {};
  return { handlers, audited };
}
