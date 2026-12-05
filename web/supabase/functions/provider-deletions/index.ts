// Zella Voice - provider-deletions: deletes calls at Vapi (recording, transcript and the call) that the database queued
// (sql/zella_privacy_retention.sql: retention after 90 days, a customer's erasure, an account deletion).
//   POST {}   the server key only. Claims due rows (zella_provider_deletions_claim, which hands out nothing while the
//             platform setting vapi_deletion_live is off). Right before each request it asks zella_provider_deletion_dispatch
//             (sql/zella_legal_hold_deletions.sql) and sends only on "go": a legal hold placed before that answer wins,
//             and the row is never sent; a row a hold left in flight answers "held" and is never sent again without a
//             Zella Voice owner (counted as "held", like "stale" and "not_sending"). No answer from that step, or one it
//             doesn't know, is counted as "dispatch_failed" and the run answers 502: a database outage never looks like a
//             hold (OBS-1). A hold placed after "go" can't stop the request already let go; the
//             hold alerts that it may have been sent (owner decision D-111). Then DELETE https://api.vapi.ai/call/<id>, and the
//             result is recorded (done; not_found when Vapi no longer has it; failed is retried later; after 10 attempts it
//             is a dead letter with an alert, retried only by a Zella Voice owner; a claim that ends before a
//             request uses no attempt, but a failure recorded for a row it can't send, an unsupported provider, kind or
//             id, does, so such a row ends as a dead letter after 10).
// Needs VAPI_API_KEY to send anything; without it nothing is claimed ("not_configured"). Off until the owner turns vapi_deletion_live on (a live provider change). verify_jwt is off: the server key
// is not a JWT; it is compared here.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";

type Row = { id: string; provider: string; kind: string; external_id: string; claim?: number };   // claim: this claim's own number
export type Deps = {
  rpc: (fn: string, args: Record<string, unknown>) => Promise<{ ok: boolean; data: unknown }>;
  vapiDelete: (callId: string) => Promise<number>;   // HTTP status
};
function same(a: string, b: string) { if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i); return d === 0; }
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });

const DISPATCH_SKIPS = new Set(["held", "cancelled", "not_sending", "stale"]);

export async function runOnce(deps: Deps, hasKey: boolean) {
  // without the key nothing is claimed, so a missing setting never uses up a row's attempts
  if (!hasKey) return { error: "not_configured" };
  const claimed = await deps.rpc("zella_provider_deletions_claim", { p_limit: 20 });
  if (!claimed.ok || !Array.isArray(claimed.data)) return { error: "claim_failed" };
  const out = { done: 0, not_found: 0, failed: 0, unrecorded: 0, held: 0, dispatch_failed: 0 };
  for (const r of claimed.data as Row[]) {
    let outcome: "done" | "not_found" | "failed" = "failed", error: string | null = null;
    if (r.provider !== "vapi" || r.kind !== "call" || !/^[A-Za-z0-9_-]{1,200}$/.test(r.external_id)) error = "unsupported";
    else {
      // the database lets each request go, under the legal hold lock, and only for this claim's number; anything but
      // "go" (a hold, a cancelled row, a claim taken over meanwhile, no answer) sends nothing and records nothing: an
      // unanswered row is claimed again after 10 minutes, without using up an attempt (the claim counts an attempt only
      // when the previous one reached Vapi)
      const go = await deps.rpc("zella_provider_deletion_dispatch", { p_id: r.id, p_claim: r.claim ?? null });
      if (!go.ok || go.data !== "go") {
        // a refusal the database gave (a hold, a cancelled row, a claim taken over) is a skip; no answer, or one it
        // doesn't know, is a failure and is reported as one, never as a hold (OBS-1, NN-11; CodeAnt on #232)
        if (go.ok && typeof go.data === "string" && DISPATCH_SKIPS.has(go.data)) out.held++; else out.dispatch_failed++;
        continue;
      }
      try {
        const status = await deps.vapiDelete(r.external_id);
        if (status >= 200 && status < 300) outcome = "done";
        else if (status === 404) outcome = "not_found";
        else error = `vapi ${status}`;
      } catch (e) { error = e instanceof Error ? e.name : "network"; }
    }
    // the result counts only once the database accepted it (otherwise the row is picked up again after 10 minutes)
    // with this claim's number, so an answer that arrives late is never counted against a later claim
    const saved = await deps.rpc("zella_provider_deletion_result", { p_id: r.id, p_outcome: outcome, p_error: error, p_claim: r.claim ?? null });
    if (saved.ok && saved.data === outcome) out[outcome]++; else out.unrecorded++;
  }
  return out;
}

export async function handle(req: Request, deps?: Deps): Promise<Response> {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const base = Deno.env.get("SUPABASE_URL") ?? "", server = Deno.env.get("ZELLA_SERVER_SECRET_KEY") ?? "", vapiKey = Deno.env.get("VAPI_API_KEY") ?? "";
  if (!base || server.length < 20) return json({ error: "not_configured" }, 503);
  if (!same(req.headers.get("authorization") ?? "", `Bearer ${server}`)) return json({ error: "server_only" }, 401);
  const d: Deps = deps ?? {
    rpc: async (fn, args) => {
      const r = await fetch(`${base}/rest/v1/rpc/${fn}`, { method: "POST", headers: { "Content-Type": "application/json", apikey: server, Authorization: `Bearer ${server}` },
        body: JSON.stringify(args), signal: AbortSignal.timeout(10_000) }).catch(() => null);
      return { ok: !!r?.ok, data: r?.ok ? await r.json().catch(() => null) : null };
    },
    vapiDelete: async (id) => (await fetch(`https://api.vapi.ai/call/${encodeURIComponent(id)}`, { method: "DELETE", headers: { Authorization: `Bearer ${vapiKey}` }, signal: AbortSignal.timeout(10_000) })).status,
  };
  const out = await runOnce(d, vapiKey.length > 0);
  // the dispatch step could not be asked: the run failed (nothing was sent for those rows), so it answers 502
  if ("dispatch_failed" in out && out.dispatch_failed > 0) return json({ ...out, error: "dispatch_failed" }, 502);
  return json(out);
}

if (import.meta.main) Deno.serve((req) => handle(req));
