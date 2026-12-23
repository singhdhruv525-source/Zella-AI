// Zella Voice - assistant-sync: keeps each business's saved Vapi assistant in step with its settings (owner decision
// D-276; spec docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md §3.2 to §3.7, §6.5).
// The queue is the database's (ARC-4): claim -> ask the database to let each request go -> send -> report.
//   zella_assistant_sync_claim(20)     envelopes (TEN-13) with the payload built in the database, never from a request
//   zella_assistant_sync_dispatch      right before each request: only "go" sends (dry_run while the switch is off)
//   Vapi                               create POST /assistant; update PATCH /assistant/{id} with the whole payload;
//                                      verify GET /assistant/{id}; reconcile a lost create by listing assistants made
//                                      since the claim and matching metadata.zella_create_key and zella_business_id,
//                                      a lost update by reading it back
//   zella_assistant_sync_result        the outcome for that claim only: ok, http_error (status, Retry-After), network,
//                                      found or absent; never Vapi's body (SEC-14)
// Echo hash (§3.7): Vapi's answer projected onto exactly the key paths that were sent, canonicalised (keys sorted),
// SHA-256 hex. Defaults Vapi fills in are not drift; a hand edit of anything sent is. It is only compared with hashes
// this worker made.
// Woken by events (sql/zella_assistant_sync_wake.sql): marking a business wanted or dirty makes the database call this
// function once per debounced moment with { task: 'sync', not_before } and X-Zella-Secret (kept in Vault, checked by
// zella_assistant_sync_check). It answers 202 at once and runs the queue at not_before in the background
// (EdgeRuntime.waitUntil); a timer every 15 minutes is only the safety net, and calls nothing when nothing is due.
// Orphan sweep ({"task":"orphans"}, daily, §3.6): lists every assistant (paged) and hands those with Zella Voice metadata
// to zella_assistant_queue_orphans, which decides; anything else is only counted.
// No retries here and nothing written but through those functions. A database that can't be asked at dispatch sends
// nothing and the run answers 502 (OBS-1).
import { ID_RE, type VapiAnswer, type VapiApi, vapiApi, providerBase } from "./vapi.ts";
import { readJsonLimited } from "../_shared/body.ts";

export type Deps = {
  rpc: (fn: string, args: Record<string, unknown>) => Promise<{ ok: boolean; data: unknown }>;
  vapi: VapiApi;
  sleep?: (ms: number) => Promise<void>;   // waits until a wake's not_before (tests pass their own)
  now?: () => number;                        // the clock for the run's deadline (tests pass their own)
};
// the database's wake asks for a run at most this far ahead (its debounce is 60 s)
const MAX_WAIT_MS = 70_000;
// a run, wait included, stays well inside the edge function's time limit: no new send starts after this much time from
// the request (each send can take up to 10 s, then its report); what isn't started is let go unsent, claimed again later
const RUN_BUDGET_MS = 120_000, LAST_START_MS = 20_000;
type Json = Record<string, unknown>;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const obj = (v: unknown): v is Json => !!v && typeof v === "object" && !Array.isArray(v);
const SKIPS = new Set(["stale", "stopped", "out_of_scope", "retired", "not_claimed"]);
const PAGE = 100, MAX_PAGES = 50;

// ---- the echo hash ---------------------------------------------------------------------------------------------
const MISSING = "\u0000missing";
export function canonical(v: unknown): string {
  if (Array.isArray(v)) return "[" + v.map(canonical).join(",") + "]";
  if (obj(v)) return "{" + Object.keys(v).sort().map((k) => JSON.stringify(k) + ":" + canonical(v[k])).join(",") + "}";
  return JSON.stringify(v === undefined ? MISSING : v);
}
// Vapi's answer cut down to the paths we sent: objects by key, arrays by position; a leaf we sent is Vapi's value there
export function project(answer: unknown, sent: unknown): unknown {
  if (obj(sent) && Object.keys(sent).length > 0) {
    const a = obj(answer) ? answer : {};
    return Object.fromEntries(Object.keys(sent).map((k) => [k, project(a[k], sent[k])]));
  }
  if (Array.isArray(sent) && sent.length > 0) {
    const a = Array.isArray(answer) ? answer : [];
    return sent.map((s, i) => project(a[i], s));
  }
  if (answer === undefined) return MISSING;
  if (obj(sent)) return obj(answer) ? {} : answer;
  if (Array.isArray(sent)) return Array.isArray(answer) ? [] : answer;
  return answer;
}
export async function echoHash(answer: unknown, sent: unknown): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(canonical(project(answer, sent))));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
// Vapi holds exactly what was sent (at every path sent)
export const holds = (answer: unknown, sent: unknown) => canonical(project(answer, sent)) === canonical(sent);

// ---- one envelope ----------------------------------------------------------------------------------------------
type Envelope = {
  row_id: string; business_id: string; operation: "create" | "update" | "verify" | "reconcile"; claim_token: string;
  vapi_assistant_id?: string; create_key?: string; payload: Json; reconcile?: "create" | "update"; created_after?: string;
};
// the envelope must be this business's own, whole and well formed, or nothing is sent (TEN-13)
function check(e: Json): Envelope | null {
  if (typeof e.row_id !== "string" || !UUID.test(e.row_id) || typeof e.claim_token !== "string" || !UUID.test(e.claim_token)) return null;
  if (typeof e.business_id !== "string" || !UUID.test(e.business_id)) return null;
  const op = e.operation;
  if (op !== "create" && op !== "update" && op !== "verify" && op !== "reconcile") return null;
  if (!obj(e.payload)) return null;
  const m = e.payload.metadata;
  if (!obj(m) || m.zella_business_id !== e.business_id || m.zella_row_id !== e.row_id) return null;
  const rc = op === "reconcile" ? e.reconcile : null;
  if (op === "reconcile" && rc !== "create" && rc !== "update") return null;
  const needsId = op === "update" || op === "verify" || rc === "update";
  if (needsId && (typeof e.vapi_assistant_id !== "string" || !ID_RE.test(e.vapi_assistant_id))) return null;
  if (rc === "create") {
    if (typeof e.create_key !== "string" || !UUID.test(e.create_key) || m.zella_create_key !== e.create_key) return null;
    if (typeof e.created_after !== "string" || !Number.isFinite(Date.parse(e.created_after))) return null;
  }
  return e as unknown as Envelope;
}

type Result = { p_outcome: "ok" | "http_error" | "network" | "found" | "absent"; p_vapi_id?: string | null; p_vapi_updated_at?: string | null;
  p_echo_hash?: string | null; p_http_status?: number | null; p_retry_after_s?: number | null };
const when = (a: unknown) => (obj(a) && typeof a.updatedAt === "string" && Number.isFinite(Date.parse(a.updatedAt)) ? a.updatedAt : null);
const ok2xx = (s: number) => s >= 200 && s < 300;
const refused = (r: VapiAnswer): Result => ({ p_outcome: "http_error", p_http_status: r.status, p_retry_after_s: r.status === 429 ? r.retryAfter : null });

async function send(v: VapiApi, e: Envelope): Promise<Result> {
  if (e.operation === "create" || e.operation === "update") {
    const r = e.operation === "create" ? await v.create(e.payload) : await v.update(e.vapi_assistant_id!, e.payload);
    if (!ok2xx(r.status)) return refused(r);
    const id = obj(r.data) && typeof r.data.id === "string" && ID_RE.test(r.data.id) ? r.data.id : null;
    // a 2xx we can't read is reported as lost: the database reconciles it before anything else (never sent blind)
    if (!id || (e.operation === "update" && id !== e.vapi_assistant_id)) return { p_outcome: "network" };
    return { p_outcome: "ok", p_vapi_id: id, p_vapi_updated_at: when(r.data), p_echo_hash: await echoHash(r.data, e.payload), p_http_status: r.status };
  }
  if (e.operation === "verify" || e.reconcile === "update") {
    const r = await v.get(e.vapi_assistant_id!);
    if (!ok2xx(r.status)) return refused(r);
    const echo = await echoHash(r.data, e.payload);
    if (e.operation === "verify") return { p_outcome: "ok", p_vapi_updated_at: when(r.data), p_echo_hash: echo, p_http_status: r.status };
    return holds(r.data, e.payload)
      ? { p_outcome: "found", p_vapi_id: e.vapi_assistant_id, p_vapi_updated_at: when(r.data), p_echo_hash: echo, p_http_status: r.status }
      : { p_outcome: "absent", p_http_status: r.status };
  }
  // a lost create: assistants made since the claim, newest first, paged back by createdAt; the create key and the
  // business must both match
  const since = new Date(Date.parse(e.created_after!)).toISOString();
  let before: string | undefined;
  for (let page = 0; page < MAX_PAGES; page++) {
    const r = await v.list({ limit: PAGE, createdAtGt: since, createdAtLt: before });
    if (!ok2xx(r.status)) return refused(r);
    const list = Array.isArray(r.data) ? r.data.filter(obj) : [];
    const hit = list.find((a) => obj(a.metadata) && a.metadata.zella_create_key === e.create_key && a.metadata.zella_business_id === e.business_id
                                 && typeof a.id === "string" && ID_RE.test(a.id));
    if (hit) return { p_outcome: "found", p_vapi_id: hit.id as string, p_vapi_updated_at: when(hit), p_echo_hash: await echoHash(hit, e.payload), p_http_status: r.status };
    if (list.length < PAGE) return { p_outcome: "absent", p_http_status: r.status };
    const oldest = list.map((a) => String(a.createdAt ?? "")).filter((t) => Number.isFinite(Date.parse(t))).sort()[0];
    if (!oldest || oldest === before) break;
    before = oldest;
  }
  // too many to read: not proven absent, so not safe to create again; reported as lost and read again later
  return { p_outcome: "network" };
}

export type Counts = { sent: number; ok: number; found: number; absent: number; http_error: number; network: number; dry_run: number;
  skipped: number; bad_envelope: number; unrecorded: number; dispatch_failed: number; deferred: number };

export async function runOnce(deps: Deps, hasKey: boolean, deadline = Infinity): Promise<Counts | { error: string }> {
  // without the key nothing is claimed, so a missing setting never uses up an attempt
  if (!hasKey) return { error: "not_configured" };
  const claimed = await deps.rpc("zella_assistant_sync_claim", { p_limit: 20 });
  if (!claimed.ok || !Array.isArray(claimed.data)) return { error: "claim_failed" };
  const out: Counts = { sent: 0, ok: 0, found: 0, absent: 0, http_error: 0, network: 0, dry_run: 0, skipped: 0, bad_envelope: 0, unrecorded: 0, dispatch_failed: 0, deferred: 0 };
  const now = deps.now ?? Date.now;
  const report = async (row: string, claim: string, r: Result) => {
    const saved = await deps.rpc("zella_assistant_sync_result", { p_row: row, p_claim: claim, p_vapi_id: null, p_vapi_updated_at: null,
      p_echo_hash: null, p_http_status: null, p_retry_after_s: null, ...r });
    if (!saved.ok) out.unrecorded++;
    return saved.ok;
  };
  for (const raw of claimed.data) {
    const e = obj(raw) ? check(raw) : null;
    if (!e) {
      out.bad_envelope++;
      // let the claim go before any request (no attempt used), when it can be named at all
      if (obj(raw) && typeof raw.row_id === "string" && UUID.test(raw.row_id) && typeof raw.claim_token === "string" && UUID.test(raw.claim_token)) {
        await report(raw.row_id, raw.claim_token, { p_outcome: "network" });
      }
      continue;
    }
    // too close to the time limit: let the claim go before any request (no attempt used); the next run takes it
    if (now() >= deadline) { out.deferred++; await report(e.row_id, e.claim_token, { p_outcome: "network" }); continue; }
    const go = await deps.rpc("zella_assistant_sync_dispatch", { p_row: e.row_id, p_claim: e.claim_token });
    const decision = go.ok && obj(go.data) ? go.data.decision : null;
    if (decision !== "go") {
      if (decision === "dry_run") out.dry_run++;
      else if (typeof decision === "string" && SKIPS.has(decision)) out.skipped++;
      else out.dispatch_failed++;   // no answer, or one it doesn't know: a failure, never a skip (OBS-1)
      continue;
    }
    out.sent++;
    let r: Result;
    try { r = await send(deps.vapi, e); } catch { r = { p_outcome: "network" }; }   // after go: unknown, reconciled
    // counted only once the database took it (otherwise the row is picked up again: stale sending -> unknown)
    if (await report(e.row_id, e.claim_token, r)) out[r.p_outcome]++;
  }
  return out;
}

export async function runOrphans(deps: Deps, hasKey: boolean) {
  if (!hasKey) return { error: "not_configured" };
  const items: Json[] = []; let listed = 0, unmarked = 0; let before: string | undefined;
  for (let page = 0; page < MAX_PAGES; page++) {
    let r: VapiAnswer;
    try { r = await deps.vapi.list({ limit: PAGE, createdAtLt: before }); } catch { return { error: "vapi_list_failed", status: null }; }
    if (!ok2xx(r.status) || !Array.isArray(r.data)) return { error: "vapi_list_failed", status: r.status };
    const list = r.data.filter(obj);
    for (const a of list) {
      listed++;
      const m = obj(a.metadata) ? a.metadata : {};
      if (typeof m.zella_business_id !== "string") { unmarked++; continue; }   // the standby, anything made by hand
      items.push({ vapi_id: a.id, business_id: m.zella_business_id, row_id: m.zella_row_id ?? null, create_key: m.zella_create_key ?? null, created_at: a.createdAt ?? null });
    }
    if (list.length < PAGE) break;
    const oldest = list.map((a) => String(a.createdAt ?? "")).filter((t) => Number.isFinite(Date.parse(t))).sort()[0];
    if (!oldest || oldest === before) break;
    before = oldest;
  }
  const sum = { queued: 0, kept: 0, already: 0, unmarked: 0 };
  for (let i = 0; i < items.length; i += 500) {
    const q = await deps.rpc("zella_assistant_queue_orphans", { p_items: items.slice(i, i + 500) });
    if (!q.ok || !obj(q.data)) return { error: "queue_failed", listed };
    for (const k of Object.keys(sum) as (keyof typeof sum)[]) sum[k] += Number(q.data[k] ?? 0);
  }
  return { listed, unmarked_seen: unmarked, ...sum };
}

// ---- the endpoint ----------------------------------------------------------------------------------------------
function same(a: string, b: string) { if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i); return d === 0; }
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });

export async function handle(req: Request, deps?: Deps): Promise<Response> {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  const base = Deno.env.get("SUPABASE_URL") ?? "", server = Deno.env.get("ZELLA_SERVER_SECRET_KEY") ?? "", vapiKey = Deno.env.get("VAPI_API_KEY") ?? "";
  if (!base || server.length < 20) return json({ error: "not_configured" }, 503);
  const d: Deps = deps ?? {
    rpc: async (fn, args) => {
      const r = await fetch(`${base}/rest/v1/rpc/${fn}`, { method: "POST", headers: { "Content-Type": "application/json", apikey: server, Authorization: `Bearer ${server}` },
        body: JSON.stringify(args), signal: AbortSignal.timeout(10_000) }).catch(() => null);
      return { ok: !!r?.ok, data: r?.ok ? await r.json().catch(() => null) : null };
    },
    vapi: vapiApi(providerBase(Deno.env.get("VAPI_API_BASE")), vapiKey),
  };
  // the server key, or the database's wake secret (Vault), checked by the database; nothing is asked without a header
  if (!same(req.headers.get("authorization") ?? "", `Bearer ${server}`)) {
    const secret = (req.headers.get("x-zella-secret") ?? "").slice(0, 200);
    const ok = secret.length >= 32 ? await d.rpc("zella_assistant_sync_check", { p_secret: secret }) : null;
    if (!ok?.ok || ok.data !== true) return json({ error: "server_only" }, 401);
  }
  const body = await readJsonLimited(req, 1024);
  if (!body.ok) return json({ error: body.error }, body.error === "too_large" ? 413 : 400);
  const task = obj(body.value) ? body.value.task ?? "sync" : null;
  if (task !== "sync" && task !== "orphans") return json({ error: "bad_task" }, 400);
  const nb = obj(body.value) ? body.value.not_before : undefined;
  if (nb !== undefined && (typeof nb !== "string" || !Number.isFinite(Date.parse(nb)))) return json({ error: "bad_not_before" }, 400);
  if (!vapiKey) return json({ error: "not_configured" }, 503);
  const asked = Date.now();
  const wait = typeof nb === "string" ? Math.min(Math.max(Date.parse(nb) - asked, 0), MAX_WAIT_MS) : 0;
  const run = async () => {
    if (wait > 0) await (d.sleep ?? ((ms: number) => new Promise<void>((r) => setTimeout(r, ms))))(wait);
    const started = Date.now();
    const out = task === "orphans" ? await runOrphans(d, true) : await runOnce(d, true, asked + RUN_BUDGET_MS - LAST_START_MS);
    // outcome and timing only (BE-7, PRV-7): never an id, a payload or a provider body
    console.log(JSON.stringify({ fn: "assistant-sync", task, waited_ms: wait, ms: Date.now() - started, ...out }));
    return out;
  };
  // a wake: answer at once (pg_net never waits) and run at not_before in the background, where the runtime allows it
  const rt = (globalThis as { EdgeRuntime?: { waitUntil?: (p: Promise<unknown>) => void } }).EdgeRuntime;
  if (nb !== undefined && typeof rt?.waitUntil === "function") {
    rt.waitUntil(run().catch(() => undefined));
    return json({ accepted: true, waited_ms: wait }, 202);
  }
  const out = await run();
  if ("dispatch_failed" in out && out.dispatch_failed > 0) return json({ ...out, error: "dispatch_failed" }, 502);
  if ("error" in out) return json(out, out.error === "not_configured" ? 503 : 502);
  return json(out);
}
