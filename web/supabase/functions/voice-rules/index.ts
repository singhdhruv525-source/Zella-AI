// Zella Voice: the Vapi server endpoint (assistant server URL and every tool's server URL). Answers, without n8n:
//   tool-calls                         every tool call in the request, each under its own toolCallId:
//                                        call_rules -> zella_ai_voice; the 14 Receptionist Brain tools -> zella_ai_tool;
//                                        do_not_record -> zella_call_recording_optout (the caller asked not to be recorded)
//   assistant-request                  the assistant for this call (zella_assistant_for_call): the business's own saved
//                                        assistant by id, with this call's variables, while it holds exactly the current
//                                        settings (D-276, switch dedicated_receptionist_live); else built from the
//                                        business's current settings, so CRM changes reach the next call with no sync
//   transfer-destination-request       the number this call's own business authorised, or a refusal (zella_transfer_destination)
//   status-update                      the call's status, once and in order (zella_record_call_status)
//   end-of-call-report                 the call's record (zella_record_inbound_call / zella_record_call_result)
// Everything else is acknowledged and ignored. n8n Brain Tools runs the same parsing code and stays as the rollback path;
// both go through zella_ai_tool with the same idempotency key, so a tool call delivered to both runs once.
//
// Authentication: Vapi's HMAC credential (or Bearer). The database checks the exact request bytes, the signature, the
// timestamp (5 minutes) and that the request was not seen before (zella_vapi_authenticate); the secret lives only in
// Vault. A request that fails the check reads nothing and writes only its refusal count (zella_vapi_refusal_record).
// Junk filter first (gate.ts, SEC-12): a request with no credential, or from an address that keeps failing this minute,
// is refused with no database call at all, so a flood can't load the database that answers calls (REL-1).
// Public function (deploy with --no-verify-jwt: Vapi has no Supabase sign-in); the check above is the gate.
// Timing: Vapi waits up to the server timeout (20 s by default). Every database call here gives up after RPC_MS and the
// whole request after BUDGET_MS, answering with a safe failure (assistant takes no action; transfer refused).

import { createClient } from "@supabase/supabase-js";
import { lookupOrder } from "./orders.ts";
import { assistantReply, AUTH_OK, authHeaders, brainInvalidReply, brainToolReply, optOutCall, OPTOUT_FAILED, plan, recordRefusal, refusalArgs, type ToolCall, toolResult, transferReply, unsupported } from "./logic.ts";
import { readBodyLimited } from "../_shared/body.ts";
import { callerAddress, createRefusalGate, hasCredential } from "./gate.ts";

const json = (data: unknown, status = 200) => Response.json(data, { status });
const MAX_BODY = 256 * 1024;
const BODY_MS = Number(Deno.env.get("ZELLA_VOICE_BODY_MS") ?? 5000);   // Vapi sends its body at once
const RPC_MS = Number(Deno.env.get("ZELLA_VOICE_RPC_MS") ?? 4000);
const BUDGET_MS = Number(Deno.env.get("ZELLA_VOICE_BUDGET_MS") ?? 12000);
// deno-lint-ignore no-explicit-any
type Db = any;
type RpcOut = { data: unknown; error: { code?: string; message?: string } | null };
// one per function instance: failures per address this minute (only failures count; see gate.ts)
const gate = createRefusalGate();

// one database call with a time limit; a timeout or network failure is an error, never an answer
async function call(db: Db, fn: string, args: Record<string, unknown>, ms = RPC_MS): Promise<RpcOut> {
  try {
    const r = await db.rpc(fn, args).abortSignal(AbortSignal.timeout(Math.max(1, ms)));
    if (r.error) console.error(fn + " failed", r.error.code ?? "", (r.error.message ?? "").slice(0, 120));
    return { data: r.data, error: r.error };
  } catch (e) {
    console.error(fn + " failed", String(e).slice(0, 120));
    return { data: null, error: { message: "unreachable" } };
  }
}

// Timings for each request (milliseconds), in the Server-Timing header and one log line. No caller data is logged.
type Timing = Record<string, number>;
const respond = (data: unknown, status: number, t: Timing, started: number, kind: string) => {
  t.total = Date.now() - started;
  console.log(JSON.stringify({ voice: kind, status, ...t }));
  const r = Response.json(data, { status });
  r.headers.set("server-timing", Object.entries(t).map(([k, v]) => `${k};dur=${v}`).join(", "));
  return r;
};
const timed = async <T>(t: Timing, key: string, f: () => Promise<T>): Promise<T> => {
  const s0 = Date.now();
  try { return await f(); } finally { t[key] = (t[key] ?? 0) + Date.now() - s0; }
};

Deno.serve(async (req: Request) => {
  const started = Date.now();
  const t: Timing = {};
  const left = () => Math.min(RPC_MS, BUDGET_MS - (Date.now() - started));
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const ip = callerAddress(req.headers);
  if (!gate.allow(ip, Date.now())) return respond({ error: "Too many requests" }, 429, t, started, "refused_limited");
  const headers = authHeaders(req.headers);
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("ZELLA_SERVER_SECRET_KEY");
  if (!url || !key) {
    console.error("voice-rules configuration is missing");
    return json({ error: "Not configured" }, 500);
  }
  if (!hasCredential(headers)) {
    // no Vapi credential at all: refused before its body is read or any database call, counted for the address
    gate.failed(ip, Date.now());
    return respond({ error: "Unauthorized" }, 401, t, started, "refused_no_credential");
  }

  if (Number(req.headers.get("content-length") ?? 0) > MAX_BODY) return json({ error: "Too large" }, 413);
  // the exact bytes are needed for the signature, so the body is read as text first
  let raw: string | null;
  // a body still arriving after BODY_MS is given up and counted as a failure: a slow sender can't hold this open
  try { raw = await readBodyLimited(req, MAX_BODY, BODY_MS); } catch {
    gate.failed(ip, Date.now());
    return respond({ error: "Bad request" }, 400, t, started, "bad_body");
  }
  if (raw === null) return json({ error: "Too large" }, 413);

  const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  const auth = await timed(t, "auth", () => call(db, "zella_vapi_authenticate", { p_raw: raw, p_headers: headers }));
  if (auth.error) return respond({ error: "Unavailable" }, 503, t, started, "auth_unavailable");   // can't check: refuse, never guess
  if (auth.data !== AUTH_OK) {
    // which kind of message was refused and which auth header names it carried (names only, never values or content)
    let type = "unknown";
    try { const m = JSON.parse(raw)?.message; if (typeof m?.type === "string") type = m.type.slice(0, 40); } catch { /* not JSON */ }
    console.log(JSON.stringify({ voice_refused: type, headers: Object.keys(headers) }));
    // recorded once per address a minute (gate.ts), so junk can't turn into a stream of database writes
    if (gate.failed(ip, Date.now())) recordRefusal((a) => call(db, "zella_vapi_refusal_record", a, 1500), refusalArgs(type, Object.keys(headers), auth.data));
    return respond({ error: "Unauthorized" }, 401, t, started, "refused_" + String(auth.data).slice(0, 20));
  }

  let body: unknown;
  try { body = JSON.parse(raw); } catch { return respond({ error: "Bad request" }, 400, t, started, "bad_json"); }
  const p = plan(body);
  if (p.kind === "invalid") return respond({ error: "Bad request" }, 400, t, started, "bad_message");
  if (p.kind === "ignore") return respond(p.reply, 200, t, started, "ignored");

  if (p.kind === "status" || p.kind === "report") {
    // Vapi does not use the answer; a failure is logged and the call is picked up by reconciliation later
    await timed(t, "db", () => call(db, p.kind === "status" ? "zella_record_call_status" : p.rpc, p.record, left()));
    // the call's cost, after its record (CST-1; sql/zella_call_costs.sql): a failure is logged and never changes the answer
    if (p.kind === "report" && p.cost) { const cost = p.cost; await timed(t, "db", () => call(db, "zella_record_call_cost", cost, left())); }
    return respond({}, 200, t, started, p.kind);
  }

  if (p.kind === "assistant") {
    const r = await timed(t, "db", () => call(db, "zella_assistant_for_call", {
      p_called_number: p.calledNumber, p_vapi_phone_number_id: p.vapiNumberId, p_provider_call_id: p.providerCallId,
    }, left()));
    const reply = assistantReply(!r.error, r.data);
    return respond(reply, 200, t, started, "assistant" in reply ? "assistant" : "assistantOverrides" in reply ? "assistant_saved" : "assistantId" in reply ? "assistant_fallback" : "destination" in reply ? "assistant_forwarded" : "assistant_refused");
  }

  if (p.kind === "transfer") {
    const r = await timed(t, "db", () => call(db, "zella_transfer_destination", {
      p_provider_call_id: p.providerCallId, p_called_number: p.calledNumber, p_vapi_phone_number_id: p.vapiNumberId, p_from_number: p.callerNumber,
    }, left()));
    return respond(transferReply(!r.error, r.data as Record<string, unknown>), 200, t, started, "transfer");
  }

  // Tool calls: one answer per tool call id, in the same order; one failure never loses the others. The business is
  // looked up once (a registered number always wins over call settings; with no business the database refuses to act).
  // The tool calls of one turn are independent, so they run at the same time; the database serialises anything that
  // must not overlap (booking locks, in-flight idempotency).
  // After the signature check, the business lookup and each tool call's rate-limit check run together (both read-only
  // or counters), then the tool calls run together. Nothing runs before the signature check.
  const dbCalls = p.calls.filter((c) => c.kind === "rules" || c.kind === "brain" || c.kind === "optout");
  let businessId: string | null = null;
  let lookupFailed = false;
  const limited = new Set<ToolCall>();
  if (dbCalls.length) {
    await timed(t, "lookup", () => Promise.all([
      call(db, "zella_business_for_number", p.lookup, left()).then((found) => {
        lookupFailed = !!found.error;
        businessId = typeof found.data === "string" ? found.data : null;
      }),
      // a runaway assistant can't hammer the database: 30 tool calls a minute per call (a counter problem never blocks)
      ...(p.providerCallId ? dbCalls.map((c) => call(db, "zella_rate_limit", { p_key: "voice:" + p.providerCallId, p_max: 30, p_window_seconds: 60 }, left())
        .then((rl) => { if (!rl.error && rl.data === false) limited.add(c); })) : []),
    ]));
  }
  const fail = (c: ToolCall) => c.kind === "brain" ? brainToolReply(c.name, c.toolCallId, false, null)
    : c.kind === "optout" ? { name: c.name, toolCallId: c.toolCallId, error: OPTOUT_FAILED } : toolResult(c.toolCallId, false, null, c.name);
  let orderChain: Promise<unknown> = Promise.resolve();
  const runOne = async (c: ToolCall): Promise<Record<string, unknown>> => {
    if (c.kind === "unsupported") return unsupported(c.toolCallId, c.name);
    if (c.kind === "invalid") return brainInvalidReply(c.name, c.toolCallId, c.why ?? "bad arguments");
    if (lookupFailed || limited.has(c) || left() < 200) return fail(c);   // dependency down, over the limit or out of time
    // bound to this request's verified call and the business of the number called (owner, 14 Dec 2026)
    if (c.kind === "optout") return optOutCall((fn, a) => call(db, fn, a, left()), p.providerCallId, businessId, c.toolCallId);
    if (c.kind === "rules") {
      const r = await call(db, "zella_ai_voice", { p_provider_call_id: p.providerCallId, p_business_id: businessId, p_action: c.action, p_args: c.args }, left());
      return toolResult(c.toolCallId, !r.error, r.data as Record<string, unknown>, c.name);
    }
    if (c.name === "lookup_order") {
      // the store lookup happens here (the database can't call Shopify); the database gives the store and records the outcome.
      // One at a time: each lookup reads the failure counters before it records its own outcome, so parallel lookups
      // in one request could all see the same low count and go past the per-call guess limit.
      const run = orderChain.then(async () => {
        if (left() < 200) return fail(c);
        const args = (c.record?.p_args ?? {}) as Record<string, unknown>;
        const out = await lookupOrder((fn, a) => call(db, fn, a, left()), businessId, p.providerCallId, args, fetch, Math.max(500, left() - 300));
        return brainToolReply(c.name, c.toolCallId, true, out);
      });
      orderChain = run.catch(() => undefined);
      return run;
    }
    const r = await call(db, "zella_ai_tool", { ...c.record, p_business_id: businessId }, left());
    return brainToolReply(c.name, c.toolCallId, !r.error, r.data);
  };
  const results = await timed(t, "tools", () => Promise.all(p.calls.map(runOne)));
  t.calls = p.calls.length;
  t.failed = results.filter((r) => "error" in r).length;
  return respond({ results }, 200, t, started, "tools");
});
