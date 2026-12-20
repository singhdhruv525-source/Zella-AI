// Zella Voice - assistant-sync: the one adapter for Vapi's assistant API (VEN-1, ARC-7; @vapi-ai/server-sdk 3.0.0
// paths: POST /assistant, GET/PATCH /assistant/{id}, GET /assistant?limit&createdAtGt&createdAtLt). No retries here:
// the database's queue decides every retry (ARC-4). Never logs or returns the key; a provider body is handed back to
// the worker only to read the id, updatedAt and the paths it sent, and is never stored or logged (SEC-14).

export type VapiAnswer = { status: number; data: unknown; retryAfter: number | null };
export type VapiApi = {
  create: (payload: Record<string, unknown>) => Promise<VapiAnswer>;
  update: (id: string, payload: Record<string, unknown>) => Promise<VapiAnswer>;
  get: (id: string) => Promise<VapiAnswer>;
  list: (q: { limit: number; createdAtGt?: string; createdAtLt?: string }) => Promise<VapiAnswer>;
};

export const DEFAULT_VAPI = "https://api.vapi.ai";
// VAPI_API_BASE lets tests point at a local fake; only https is accepted, or plain http on the local machine
export function providerBase(value: string | undefined, fallback = DEFAULT_VAPI): string {
  const v = (value ?? "").trim().replace(/\/+$/, "");
  if (!v) return fallback;
  try {
    const u = new URL(v);
    if (u.protocol === "https:" || (u.protocol === "http:" && ["127.0.0.1", "localhost"].includes(u.hostname))) return v;
  } catch { /* fall through */ }
  return fallback;
}

// Retry-After: seconds, or an HTTP date; anything else is null (the database then waits 60 s). Any whole number is
// seconds, held to the SQL integer range; the database alone caps the wait (one hour).
export function retryAfter(h: string | null, now = Date.now()): number | null {
  if (!h) return null;
  const t = h.trim();
  if (/^\d+$/.test(t)) return Math.min(Number(t), 2147483647);
  const d = Date.parse(t);
  return Number.isFinite(d) ? Math.max(0, Math.ceil((d - now) / 1000)) : null;
}

export const ID_RE = /^[A-Za-z0-9_-]{1,200}$/;

export function vapiApi(base: string, key: string, timeoutMs = 10_000, f: typeof fetch = fetch): VapiApi {
  const call = async (method: string, path: string, body?: unknown): Promise<VapiAnswer> => {
    // a network error or a timeout throws: the worker reports it as "network" (after go: unknown, never retried blind)
    const r = await f(`${base}${path}`, {
      method, signal: AbortSignal.timeout(timeoutMs),
      headers: { Authorization: `Bearer ${key}`, ...(body === undefined ? {} : { "Content-Type": "application/json" }) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await r.text();
    let data: unknown = null;
    try { data = text ? JSON.parse(text) : null; } catch { data = null; }
    return { status: r.status, data, retryAfter: retryAfter(r.headers.get("retry-after")) };
  };
  const one = (id: string) => {
    if (!ID_RE.test(id)) throw new TypeError("bad_id");
    return `/assistant/${encodeURIComponent(id)}`;
  };
  return {
    create: (p) => call("POST", "/assistant", p),
    update: (id, p) => call("PATCH", one(id), p),
    get: (id) => call("GET", one(id)),
    list: (q) => {
      const s = new URLSearchParams({ limit: String(q.limit) });
      if (q.createdAtGt) s.set("createdAtGt", q.createdAtGt);
      if (q.createdAtLt) s.set("createdAtLt", q.createdAtLt);
      return call("GET", `/assistant?${s}`);
    },
  };
}
