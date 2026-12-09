// Test helper only (never deployed: index.ts doesn't import it). A fake Vapi assistant API that keeps assistants in
// memory. It serves requests either as an injected fetch (unit tests) or behind Deno.serve on 127.0.0.1 (the
// VAPI_API_BASE test), so the real adapter in vapi.ts runs against it. Nothing reaches the real Vapi.
// Like the real one it fills in defaults it wasn't sent (the echo hash must not call that drift), keeps metadata,
// and sets createdAt and updatedAt. A plan of steps changes the next answers: a status, Retry-After, a network error
// before anything happens, or a timeout after the change was made.
export type Step = { status?: number; retryAfter?: string; network?: boolean; timeoutAfter?: boolean; badId?: boolean };
type Rec = Record<string, unknown> & { id: string; createdAt: string; updatedAt: string; metadata?: Record<string, unknown> };
export const TEST_KEY = "test-secret";
export const DEFAULTS = { backgroundSound: "office", voicemailDetection: { provider: "vapi", backoffPlan: { maxRetries: 6 } }, transcriber: { language: "en", smartFormat: true } };

function merge(base: unknown, extra: unknown): unknown {
  if (base && typeof base === "object" && !Array.isArray(base) && extra && typeof extra === "object" && !Array.isArray(extra)) {
    const out: Record<string, unknown> = { ...(extra as Record<string, unknown>) };
    for (const [k, v] of Object.entries(base as Record<string, unknown>)) out[k] = k in out ? merge(v, out[k]) : v;
    return out;
  }
  return base;
}

export class FakeVapi {
  assistants = new Map<string, Rec>();
  requests: { method: string; path: string; auth: string | null; body: unknown }[] = [];
  plan: Step[] = [];
  #clock = Date.now();
  now() { this.#clock += 1000; return new Date(this.#clock).toISOString(); }
  // a hand edit in the Vapi dashboard
  edit(id: string, change: (a: Rec) => void) { const a = this.assistants.get(id)!; change(a); a.updatedAt = this.now(); }
  // an assistant made outside this worker (the standby, a lost duplicate, one made by hand)
  add(body: Record<string, unknown>, createdAt?: string) {
    const id = crypto.randomUUID(); const t = createdAt ?? this.now();
    this.assistants.set(id, { ...(merge(body, DEFAULTS) as Record<string, unknown>), id, orgId: "org-test", createdAt: t, updatedAt: t } as Rec);
    return id;
  }
  sent(method: string) { return this.requests.filter((r) => r.method === method && r.path.startsWith("/assistant")); }

  handle = async (req: Request): Promise<Response> => {
    const u = new URL(req.url); const path = u.pathname + u.search;
    const body = req.method === "POST" || req.method === "PATCH" ? await req.json().catch(() => null) : null;
    this.requests.push({ method: req.method, path, auth: req.headers.get("authorization"), body });
    const step = this.plan.shift() ?? {};
    if (step.network) throw new TypeError("connection reset");
    if (req.headers.get("authorization") !== `Bearer ${TEST_KEY}`) return Response.json({ message: "Unauthorized" }, { status: 401 });
    if (step.status && step.status >= 400) {
      return Response.json({ message: "fake refusal with provider detail that must never be stored" }, { status: step.status, headers: step.retryAfter ? { "Retry-After": step.retryAfter } : {} });
    }
    let status = 200; let out: unknown = null;
    const m = u.pathname.match(/^\/assistant(?:\/([^/]+))?$/);
    if (!m) { status = 404; out = { message: "not found" }; }
    else if (req.method === "POST" && !m[1]) {
      const id = this.add(body as Record<string, unknown>); out = this.assistants.get(id); status = 201;
    } else if (req.method === "GET" && !m[1]) {
      const gt = u.searchParams.get("createdAtGt"), lt = u.searchParams.get("createdAtLt"), lim = Number(u.searchParams.get("limit") ?? 100);
      out = [...this.assistants.values()].filter((a) => (!gt || a.createdAt > gt) && (!lt || a.createdAt < lt))
        .sort((a, b) => (a.createdAt < b.createdAt ? 1 : -1)).slice(0, lim);
    } else {
      const a = this.assistants.get(decodeURIComponent(m[1]));
      if (!a) { status = 404; out = { message: "not found" }; }
      else if (req.method === "GET") out = a;
      else if (req.method === "PATCH") {
        const next = merge(body, DEFAULTS) as Record<string, unknown>;
        const keep = { id: a.id, orgId: a.orgId, createdAt: a.createdAt };
        for (const k of Object.keys(a)) delete a[k];
        Object.assign(a, next, keep, { updatedAt: this.now() }); out = a;
      } else if (req.method === "DELETE") { this.assistants.delete(a.id); out = a; }
    }
    if (step.timeoutAfter) throw new DOMException("The signal has been aborted", "TimeoutError");
    if (step.badId && out && typeof out === "object") out = { ...(out as Record<string, unknown>), id: "../bad" };
    return Response.json(structuredClone(out), { status: step.status ?? status });
  };
  fetch: typeof fetch = async (input, init) => await this.handle(new Request(input as string, init));
}
