// Admin dashboard, Providers page (owner, 16 Dec 2026: "Everything should exist"): health checks for the services whose
// keys only this server holds, Stripe's fees this month, and the monthly bills the two Zella Voice owners type in for
// services whose cost Zella Voice doesn't track (sql/zella_provider_checks_more.sql).
//
// Every action runs after index.ts has checked the caller's sign in, two step sign in, platform role and the
// permission in PROVIDER_HEALTH_PERMISSIONS. Keys never leave the server: they go only in the request to their own
// service, and an answer keeps only its status number (never the body, which can hold account details).
//   provider_check     {}                     -> { results: [{ provider, ok, detail, checked_at }] } (stripe, cartesia, elevenlabs, n8n)
//                      Stripe GET /v1/balance, Cartesia GET /voices?limit=1, ElevenLabs GET /v1/user; 10 s each;
//                      each result recorded by zella_record_provider_check. Refused while provider_checks_live is off.
//                      A service whose key isn't added is reported, not called: { ok: false, detail: "key not added" }.
//                      n8n itself is checked last, through its own API (n8nStatus, N8N_API_KEY and N8N_API_URL).
//   provider_costs     {}                     -> { stripe: { fees: { USD: cents }, complete, available } }
//                      the two Zella Voice owners only (zella_platform_is_approver, as voice costs, AP10).
//   provider_bills     { month: "2026-12" }   -> { month: "2026-12-01", rows: [{ provider, amount_cents, currency, note, set_at }] }
//   provider_bill_set  { provider, month: "2026-12", amountCents, currency?, note? } -> the saved row
//                      both: the two Zella Voice owners only (the database checks and audits).

import type { SupabaseClient } from "@supabase/supabase-js";
import { n8nStatus } from "./n8n.ts";

type Json = Record<string, unknown>;
type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;
type Kit = { InputError: new (message: string, status?: number) => Error };

export const PROVIDER_HEALTH_PERMISSIONS: Record<string, string> = {
  provider_check: "businesses.view",
  provider_costs: "businesses.view",     // the database's approver check decides who sees money
  provider_bills: "businesses.view",     // the same
  provider_bill_set: "businesses.view",  // the same, and it audits
};

export const CHECKS_OFF = "Health checks are switched off. A Zella Voice owner turns them on in AI and phone, Switches.";
export const OWNERS_ONLY = "Only the two Zella Voice owners see and change provider costs.";
export const CHECK_TIMEOUT_MS = 10_000;
// the API version voice-sample sends (voice-sample/logic.ts CARTESIA_VERSION; a test keeps the two the same)
export const CARTESIA_VERSION = "2026-08-14";
// Stripe's balance transactions are read 100 at a time; at most this many pages, so a read never runs on (complete false)
export const STRIPE_MAX_PAGES = 20;

const SERVER_CHECKS: { provider: string; key: string; url: (env: Env) => string; headers: (key: string) => Record<string, string> }[] = [
  { provider: "stripe", key: "STRIPE_SECRET_KEY", url: (e) => `${base(e, "STRIPE_API_BASE", "https://api.stripe.com")}/v1/balance`,
    headers: (k) => ({ Authorization: `Bearer ${k}` }) },
  { provider: "cartesia", key: "CARTESIA_API_KEY", url: (e) => `${base(e, "CARTESIA_API_BASE", "https://api.cartesia.ai")}/voices?limit=1`,
    headers: (k) => ({ Authorization: `Bearer ${k}`, "cartesia-version": CARTESIA_VERSION }) },   // as voice-sample sends it
  { provider: "elevenlabs", key: "ELEVENLABS_API_KEY", url: (e) => `${base(e, "ELEVENLABS_API_BASE", "https://api.elevenlabs.io")}/v1/user`,
    headers: (k) => ({ "xi-api-key": k }) },
];
export const SERVER_CHECKED = SERVER_CHECKS.map((c) => c.provider);
export const BILL_PROVIDERS = ["supabase", "telnyx", "vapi", "deepgram", "anthropic", "cartesia", "elevenlabs", "stripe", "resend", "n8n",
  "google", "microsoft", "google-business", "google-ads", "meta", "shopify"];

type Env = (name: string) => string | undefined;
// a test points a service at a local fake; only https is accepted, or a local address
function base(env: Env, name: string, fallback: string) {
  const v = (env(name) ?? "").trim().replace(/\/+$/, "");
  if (!v) return fallback;
  return /^https:\/\//.test(v) || /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(v) ? v : fallback;
}

// The short words a check records: only the status, never the answer's text.
export function checkDetail(status: number | null): string {
  if (status === null) return "no answer";
  if (status >= 200 && status < 300) return "ok";
  if (status === 401 || status === 403) return `key rejected (${status})`;
  return `HTTP ${status}`;
}

const MONTH_RE = /^(\d{4})-(0[1-9]|1[0-2])$/;
// "2026-12" -> "2026-12-01"; anything else is refused in words
function monthOf(v: unknown, k: Kit): string {
  const m = typeof v === "string" ? MONTH_RE.exec(v.trim()) : null;
  if (!m) throw new k.InputError("Choose a month, like 2026-12.");
  return `${m[1]}-${m[2]}-01`;
}

async function owners<T>(p: PromiseLike<{ data: T; error: { message?: string } | null }>, k: Kit): Promise<T> {
  const { data, error } = await p;
  if (error) {
    const m = String(error.message ?? "");
    if (/^APPROVER_REQUIRED\b/.test(m)) throw new k.InputError(OWNERS_ONLY, 403);
    if (/^INVALID_PROVIDER\b/.test(m)) throw new k.InputError("Choose one of the services on the Providers page.");
    if (/^INVALID_MONTH\b/.test(m)) throw new k.InputError("Choose a month, like 2026-12.");
    if (/^INVALID_AMOUNT\b/.test(m)) throw new k.InputError("Enter an amount from $0 to $1,000,000.");
    if (/^INVALID_CURRENCY\b/.test(m)) throw new k.InputError("Choose USD, CAD, GBP, EUR or AUD.");
    if (/^NOTE_TOO_LONG\b/.test(m)) throw new k.InputError("Keep the note to 200 characters.");
    throw error;
  }
  return data;
}

export function providerHealthHandlers(admin: SupabaseClient, fields: Json, userId: string, k: Kit,
  env: Env = (n) => Deno.env.get(n), fetchImpl: FetchLike = fetch, now: () => Date = () => new Date()) {

  const ask = async (url: string, headers: Record<string, string>): Promise<{ status: number | null; body: Json | null }> => {
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), CHECK_TIMEOUT_MS);
    try {
      // never follow a redirect: a key goes only to its own service's address (CodeAnt on #862, as n8n.ts does)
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

  const provider_check = async () => {
    const { data: live, error } = await admin.rpc("zella_provider_checks_live");
    if (error) throw error;
    if (live !== true) throw new k.InputError(CHECKS_OFF, 409);
    const results = [];
    for (const c of SERVER_CHECKS) {
      const key = env(c.key);
      const status = key ? (await ask(c.url(env), c.headers(key))).status : null;
      const ok = Boolean(key) && status !== null && status >= 200 && status < 300;
      const detail = key ? checkDetail(status) : "key not added";
      const rec = await admin.rpc("zella_record_provider_check", { p_provider: c.provider, p_ok: ok, p_detail: detail });
      if (rec.error) throw rec.error;
      results.push({ provider: c.provider, ok, detail, checked_at: now().toISOString() });
    }
    // n8n itself, through its own read only API: answered with the workflows list, or why not (never the key)
    const n = await n8nStatus(env, fetchImpl as never);
    const n8nOk = n.configured === true && n.ok === true;
    const n8nDetail = n.configured !== true ? "key not added" : n.ok ? "ok" : String(n.error).slice(0, 60);
    const rec = await admin.rpc("zella_record_provider_check", { p_provider: "n8n", p_ok: n8nOk, p_detail: n8nDetail });
    if (rec.error) throw rec.error;
    results.push({ provider: "n8n", ok: n8nOk, detail: n8nDetail, checked_at: now().toISOString() });
    return { results };
  };

  const provider_costs = async () => {
    const { data: approver, error } = await admin.rpc("zella_platform_is_approver", { p_actor: userId });
    if (error) throw error;
    if (approver !== true) throw new k.InputError(OWNERS_ONLY, 403);
    const key = env("STRIPE_SECRET_KEY");
    if (!key) return { stripe: { fees: {}, complete: false, available: false } };
    const d = now();
    const since = Math.floor(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1) / 1000);
    const fees: Record<string, number> = {};
    let after = "", complete = false;
    for (let page = 0; page < STRIPE_MAX_PAGES; page++) {
      const q = new URLSearchParams({ limit: "100", "created[gte]": String(since) });
      if (after) q.set("starting_after", after);
      const r = await ask(`${base(env, "STRIPE_API_BASE", "https://api.stripe.com")}/v1/balance_transactions?${q}`, { Authorization: `Bearer ${key}` });
      const rows = r.body && Array.isArray(r.body.data) ? r.body.data as Json[] : null;
      if (r.status === null || r.status < 200 || r.status >= 300 || !rows) break;
      for (const t of rows) {
        const fee = Number(t.fee), cur = String(t.currency ?? "").toUpperCase();
        if (Number.isFinite(fee) && /^[A-Z]{3}$/.test(cur)) fees[cur] = (fees[cur] ?? 0) + fee;
      }
      if (r.body?.has_more !== true || !rows.length) { complete = true; break; }
      after = String(rows[rows.length - 1].id ?? "");
      if (!after) break;
    }
    return { stripe: { fees, complete, available: true } };
  };

  const provider_bills = async () => {
    const month = monthOf(fields.month, k);
    return await owners(admin.rpc("zella_provider_bills", { p_actor: userId, p_month: month }), k);
  };

  const provider_bill_set = async () => {
    const provider = typeof fields.provider === "string" ? fields.provider.trim() : "";
    if (!BILL_PROVIDERS.includes(provider)) throw new k.InputError("Choose one of the services on the Providers page.");
    const month = monthOf(fields.month, k);
    const cents = fields.amountCents;
    if (typeof cents !== "number" || !Number.isInteger(cents) || cents < 0 || cents > 100_000_000) {
      throw new k.InputError("Enter an amount from $0 to $1,000,000.");
    }
    const currency = typeof fields.currency === "string" && fields.currency.trim() ? fields.currency.trim().toUpperCase() : "USD";
    const note = typeof fields.note === "string" ? fields.note : null;
    if (note !== null && note.trim().length > 200) throw new k.InputError("Keep the note to 200 characters.");
    return await owners(admin.rpc("zella_provider_bill_set", { p_actor: userId, p_provider: provider, p_month: month,
      p_amount_cents: cents, p_currency: currency, p_note: note }), k);
  };

  const handlers: Record<string, () => Promise<unknown>> = { provider_check, provider_costs, provider_bills, provider_bill_set };
  // the database writes the audit row for a bill; a check writes provider health only
  const audited: Record<string, (result: Json) => unknown> = {};
  return { handlers, audited };
}
