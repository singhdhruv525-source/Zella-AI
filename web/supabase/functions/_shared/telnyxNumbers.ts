// Telnyx number search and purchase, shared by the admin Numbers page (owner-provision-business providers.ts) and the
// signup number worker (signup-number-worker, D-351 and D-356). One copy of the provider calls, so both buy a number the
// same way: search with voice and texting, order it with our customer reference, then add it to Vapi with the saved
// Telnyx credential. Never a shared messaging profile (NN-8, D-293). Keys never leave the server.

type Json = Record<string, unknown>;

export const DEFAULT_TELNYX = "https://api.telnyx.com/v2";
export const DEFAULT_VAPI = "https://api.vapi.ai";
export const PROVIDER_TIMEOUT_MS = 10_000;

export type ProviderEnv = { get(key: string): string | undefined };

// A provider address: https only, or http on this machine (local fakes in tests). Anything else falls back to the
// provider's real address, so a typo never sends a key somewhere unexpected.
export function providerBase(value: string | undefined, fallback: string): string {
  const v = (value ?? "").trim().replace(/\/+$/, "");
  if (!v) return fallback;
  try {
    const u = new URL(v);
    if (u.protocol === "https:" || (u.protocol === "http:" && ["127.0.0.1", "localhost"].includes(u.hostname))) return v;
  } catch { /* fall through */ }
  return fallback;
}

export function providerConfig(env: ProviderEnv) {
  const val = (k: string) => (env.get(k) ?? "").trim();
  return {
    telnyxKey: val("TELNYX_API_KEY"), vapiKey: val("VAPI_API_KEY"),
    telnyxBase: providerBase(env.get("TELNYX_API_BASE"), DEFAULT_TELNYX), vapiBase: providerBase(env.get("VAPI_API_BASE"), DEFAULT_VAPI),
    connectionId: val("TELNYX_CONNECTION_ID"), messagingProfileId: val("TELNYX_MESSAGING_PROFILE_ID"), vapiCredentialId: val("VAPI_TELNYX_CREDENTIAL_ID"),
  };
}
export type ProviderConfig = ReturnType<typeof providerConfig>;

export const clip = (v: unknown, max = 300) => (typeof v === "string" ? v.slice(0, max) : v == null ? null : String(v).slice(0, max));

// What a provider said went wrong, in at most 300 characters, without echoing anything we sent.
export function providerMessage(body: unknown, status: number): string {
  const b = (body && typeof body === "object" ? body : {}) as Json;
  const errs = Array.isArray(b.errors) ? b.errors as Json[] : [];
  const m = errs[0]?.detail ?? errs[0]?.title ?? b.message ?? b.error;
  return `${status}: ${clip(Array.isArray(m) ? m.join("; ") : m ?? "no details")}`;
}

export class ProviderLost extends Error {}   // the request may have reached the provider, but no answer came back

export type SendResult = { ok: boolean; status: number; body: Json; unreadable: boolean };
export type Send = (which: "telnyx" | "vapi", path: string, init?: RequestInit) => Promise<SendResult>;

export function makeSend(cfg: ProviderConfig, fetchImpl: typeof fetch, timeoutMs = PROVIDER_TIMEOUT_MS): Send {
  return async (which, path, init = {}) => {
    const base = which === "telnyx" ? cfg.telnyxBase : cfg.vapiBase;
    const key = which === "telnyx" ? cfg.telnyxKey : cfg.vapiKey;
    let res: Response;
    try {
      res = await fetchImpl(`${base}${path}`, {
        ...init,
        headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json", Accept: "application/json" },
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (e) {
      throw new ProviderLost(`${which === "telnyx" ? "Telnyx" : "Vapi"} didn't answer (${(e as Error).name})`);
    }
    // an answer that can't be read is marked unreadable, never taken as an empty success
    let unreadable = false;
    const body = res.status === 204 ? {} : await res.json().catch(() => { unreadable = true; return {}; });
    return { ok: res.ok, status: res.status, body: body as Json, unreadable };
  };
}

export type FoundNumber = { e164: string; region: string; state: string; monthly: unknown; upfront: unknown; currency: unknown };
// A search answer: rows, or why there are none. "refused" and "unreadable" are never "no numbers": a search that didn't
// work is tried again, only a real empty list means nothing is available.
export type SearchOutcome = { kind: "rows"; rows: FoundNumber[] } | { kind: "refused"; error: string } | { kind: "unreadable"; error: string };

// Available US local numbers with voice and texting: by area code, or by city and state, or by state alone.
export async function searchAvailable(send: Send, by: { areaCode?: string; locality?: string; state?: string; limit?: number }): Promise<SearchOutcome> {
  const q = new URLSearchParams({ "filter[country_code]": "US", "filter[limit]": String(Math.min(Math.max(by.limit ?? 10, 1), 20)) });
  if (by.areaCode) q.set("filter[national_destination_code]", by.areaCode);
  if (by.locality) q.set("filter[locality]", by.locality);
  if (by.state) q.set("filter[administrative_area]", by.state);
  q.append("filter[features][]", "voice"); q.append("filter[features][]", "sms");
  const r = await send("telnyx", `/available_phone_numbers?${q}`);   // a lost answer throws ProviderLost to the caller
  if (!r.ok) return { kind: "refused", error: `Telnyx refused the search (${providerMessage(r.body, r.status)})` };
  if (r.unreadable || !Array.isArray(r.body.data)) return { kind: "unreadable", error: "Telnyx sent an answer that can't be read. Nothing was searched; try again." };
  const rows = (r.body.data as Json[]).map((n) => {
    const info = Array.isArray(n.region_information) ? n.region_information as Json[] : [];
    const region = info.map((x) => x.region_name).filter(Boolean).join(", ");
    const state = info.find((x) => x.region_type === "state")?.region_name;
    const cost = (n.cost_information ?? {}) as Json;
    return { e164: clip(n.phone_number, 20) as string, region: clip(region, 100) as string, state: (clip(state, 40) as string) ?? "",
      monthly: cost.monthly_cost ?? null, upfront: cost.upfront_cost ?? null, currency: cost.currency ?? null };
  }).filter((n) => typeof n.e164 === "string" && /^\+[1-9]\d{7,14}$/.test(n.e164));
  return { kind: "rows", rows };
}

// Buys one approved number: the Telnyx order, then (when the Telnyx credential is saved in Vapi) the number added to
// Vapi. Returns the outcome the database records: completed, failed, or needs_check (pending or unreadable, never
// placed again). A Vapi step that didn't answer leaves the purchase for a check.
export async function placePurchase(send: Send, cfg: ProviderConfig, credentialId: string, o: Json): Promise<[string, Json]> {
  const body: Json = { phone_numbers: [{ phone_number: o.e164 }], customer_reference: `zella-voice-${o.id}` };
  if (cfg.connectionId) body.connection_id = cfg.connectionId;
  const t = await send("telnyx", "/number_orders", { method: "POST", body: JSON.stringify(body) });
  if (!t.ok) return ["failed", { error: `Telnyx refused the order (${providerMessage(t.body, t.status)})` }];
  const d = (t.body.data ?? {}) as Json;
  const numberId = clip(((Array.isArray(d.phone_numbers) ? d.phone_numbers[0] : null) as Json | null)?.id, 100);
  const out: Json = { orderId: clip(d.id, 100), numberId };
  if (d.status === "failure") return ["failed", { ...out, error: "Telnyx couldn't complete the order" }];
  if (t.unreadable || d.status !== "success") {
    return ["needs_check", { ...out, error: d.status === "pending"
      ? "Telnyx accepted the order and is still processing it. Check the Telnyx dashboard, then record the outcome."
      : "Telnyx's answer couldn't be read. Check the Telnyx dashboard, then record the outcome." }];
  }
  if (!credentialId) return ["completed", { ...out, error: "Bought at Telnyx, but not linked to the AI receptionist yet because the voice connection for Telnyx numbers isn't set up. Link the number once it is." }];
  try {
    const v = await send("vapi", "/phone-number", { method: "POST", body: JSON.stringify({ provider: "telnyx", number: o.e164, credentialId, name: `Zella Voice ${o.e164}` }) });
    if (!v.ok) return ["completed", { ...out, error: `Bought at Telnyx, but adding it to Vapi failed (${providerMessage(v.body, v.status)})` }];
    return ["completed", { ...out, vapiId: clip(v.body.id, 100) }];
  } catch (e) {
    if (e instanceof ProviderLost) return ["needs_check", { ...out, error: `Bought at Telnyx; ${e.message} when adding it. Check the Vapi dashboard.` }];
    throw e;
  }
}
