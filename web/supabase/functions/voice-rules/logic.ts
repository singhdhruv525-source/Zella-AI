// Pure parts of the voice-rules function (no network), shared with its tests. Brain tool parsing and replies come from
// the shared vapi-brain-tools.js (the same code n8n Brain Tools runs).
// Request and reply shapes follow Vapi's ServerMessage schema (@vapi-ai/server-sdk 3.0.0): a tool-calls request is
// answered with { results: [{ name, toolCallId, result | error }] }, one entry per tool call, each a single-line string,
// always HTTP 200. Call events (status-update, end-of-call-report) are planned by the shared vapi-call-events.js.
import { planCallCost, planCallEvent } from "../_shared/vapi-call-events.js";
import { BRAIN_TOOLS, planBrainTool, toolArgs, toolCallList, toolName, vapiCallContext } from "../_shared/vapi-brain-tools.js";
export { brainInvalidReply, brainToolReply } from "../_shared/vapi-brain-tools.js";

export type Json = Record<string, unknown>;
// One tool call, as decided before any database work:
//   rules       call_rules with a known action  -> zella_ai_voice
//   brain       one of the 14 Receptionist Brain tools with valid arguments -> zella_ai_tool (the audited gateway)
//   optout      do_not_record: the caller asked not to be recorded -> zella_call_recording_optout for the verified call
//   invalid     a Brain tool with malformed arguments -> error answer, nothing done
//   unsupported anything else -> error answer, nothing done
export type ToolCall = {
  toolCallId: string; name: string; kind: "rules" | "brain" | "optout" | "invalid" | "unsupported";
  action: string | null; args: Json; record?: Json; why?: string;
};
export type Plan =
  | { kind: "invalid" }
  | { kind: "ignore"; reply: Json }
  | { kind: "tools"; providerCallId: string | null; calls: ToolCall[]; lookup: Json }
  | { kind: "assistant"; providerCallId: string | null; calledNumber: string | null; vapiNumberId: string | null }
  | { kind: "transfer"; providerCallId: string | null; calledNumber: string | null; vapiNumberId: string | null; callerNumber: string | null }
  | { kind: "status"; record: Json }
  | { kind: "report"; rpc: "zella_record_call_result" | "zella_record_inbound_call"; record: Json; cost: Json | null };

const ACTIONS = ["rules", "message", "emergency", "transfer"];
const obj = (v: unknown): Json => (v && typeof v === "object" && !Array.isArray(v) ? v as Json : {});

export function plan(body: unknown): Plan {
  // every Vapi server message is { message: { type, ... } }; anything else is refused before any database work
  const raw = obj(body).message;
  if (!raw || typeof raw !== "object" || Array.isArray(raw) || typeof (raw as Json).type !== "string") return { kind: "invalid" };
  const m = obj(raw);
  const ctx = vapiCallContext(m);

  // the start of an inbound call: Vapi asks which assistant to use; it is built from the business's current settings
  if (m.type === "assistant-request") {
    return { kind: "assistant", providerCallId: ctx.callId, calledNumber: ctx.calledNumber, vapiNumberId: ctx.vapiNumberId };
  }

  if (m.type === "transfer-destination-request") {
    return { kind: "transfer", providerCallId: ctx.callId, calledNumber: ctx.calledNumber, vapiNumberId: ctx.vapiNumberId, callerNumber: ctx.callerNumber };
  }

  if (m.type === "status-update" || m.type === "end-of-call-report") {
    const ev = planCallEvent(m);
    if (ev.status) return { kind: "status", record: ev.status };
    const cost = planCallCost(m) as Json | null;
    if (ev.record) return { kind: "report", rpc: "zella_record_call_result", record: ev.record, cost };
    if (ev.inbound) return { kind: "report", rpc: "zella_record_inbound_call", record: ev.inbound, cost };
    return { kind: "ignore", reply: {} };
  }

  // a tool call without a usable id can't be answered; a repeated id in one request is answered once; at most 10
  const list = m.type === "tool-calls" ? toolCallList(m) : [];
  if (!list.length) return { kind: "ignore", reply: { results: [] } };

  const calls: ToolCall[] = list.map((tc) => {
    const name = toolName(tc);
    const id = tc.id as string;
    if (name === "call_rules") {
      const a = toolArgs(tc);
      const action = typeof a.action === "string" ? a.action.trim().toLowerCase() : "rules";
      const clean: Json = {};
      for (const k of ["message", "name", "phone", "summary", "reason"]) {
        if (typeof a[k] === "string") clean[k] = (a[k] as string).replace(/\s+/g, " ").trim().slice(0, 1500);
      }
      // the caller's own number comes from the phone network, never from what they say
      if (ctx.callerNumber) { clean.caller_number = ctx.callerNumber; if (!clean.phone) clean.phone = ctx.callerNumber; }
      return ACTIONS.includes(action) ? { toolCallId: id, name, kind: "rules", action, args: clean } : { toolCallId: id, name, kind: "unsupported", action: null, args: clean };
    }
    // the call and the business come from the signed message and the registered number, never from the model's arguments
    if (name === "do_not_record") return { toolCallId: id, name, kind: "optout", action: null, args: {} };
    if (BRAIN_TOOLS.includes(name)) {
      const p = planBrainTool(tc, ctx);
      return p.invalid ? { toolCallId: id, name, kind: "invalid", action: null, args: {}, why: p.invalid }
        : { toolCallId: id, name, kind: "brain", action: null, args: {}, record: p.record };
    }
    return { toolCallId: id, name, kind: "unsupported", action: null, args: {} };
  });
  return { kind: "tools", providerCallId: ctx.callId, calls,
    lookup: { p_called_number: ctx.calledNumber, p_vapi_phone_number_id: ctx.vapiNumberId, p_fallback: ctx.fallbackBusinessId } };
}

export const FAILED = "This could not be done right now. Tell the caller the team will call them back. Do not promise anything else.";
export const UNSUPPORTED = "This tool is not available here. Offer to take a message instead.";
const line = (s: unknown, n: number) => String(s).replace(/[\r\n]+/g, " ").slice(0, n);

// The answer for one tool call. A caller the backend screened out gets the screening instruction (end politely, use no
// tools) in place of everything else. The transfer number is never given to the model: the system chooses it when Vapi
// sends transfer-destination-request.
export function toolResult(toolCallId: string, ok: boolean, b: Json | null, name = "call_rules"): Json {
  if (!ok || !b || typeof b.say !== "string") return { name, toolCallId, error: FAILED };
  const caller = obj(b.caller);
  const scr = obj(caller.screening);
  const decision = typeof scr.decision === "string" ? scr.decision : null;
  let result: Json;
  if (b.status === "screened" || (decision && ["blocked", "restricted", "screened"].includes(decision) && typeof caller.say === "string")) {
    result = { status: "screened", instruction: line(b.status === "screened" ? b.say : caller.say, 600), can_transfer: false };
    if (Array.isArray(b.emergency_keywords)) result.emergency_words = b.emergency_keywords.slice(0, 20);   // emergencies are still allowed
  } else {
    result = { status: b.status, instruction: line(b.say + (typeof caller.say === "string" && caller.say ? " About this caller: " + caller.say : ""), 900) };
    if (typeof b.open === "boolean") result.open = b.open;
    if (typeof b.can_transfer === "boolean") result.can_transfer = b.can_transfer;
    if (b.status === "transfer") result.use_transfer_tool = true;
    if (Array.isArray(b.emergency_keywords)) result.emergency_words = b.emergency_keywords.slice(0, 20);
    if (decision === "flagged") result.caution = true;
  }
  return { name, toolCallId, result: JSON.stringify(result) };
}

export const unsupported = (toolCallId: string, name = ""): Json => ({ name, toolCallId, error: UNSUPPORTED });

// Answer to Vapi's transfer-destination-request. Only a number the database authorised for this call's own business
// is returned; anything else is a refusal, so the assistant never says the transfer worked when it can't.
export function transferReply(ok: boolean, d: Json | null): Json {
  const r = obj(d);
  if (ok && r.ok === true && typeof r.number === "string" && /^\+[1-9][0-9]{7,14}$/.test(r.number)) {
    return { destination: { type: "number", number: r.number, message: line(typeof r.message === "string" ? r.message : "Please hold while I connect you.", 200) } };
  }
  return { error: line(typeof r.message === "string" ? r.message : "Transfer is not available right now.", 200) };
}

// Answer to Vapi's assistant-request (ServerMessageResponseAssistantRequest, @vapi-ai/server-sdk 3.0.0): the business's
// own saved assistant (its id, with this call's variables as assistantOverrides.variableValues) while it holds exactly
// the current settings, else the transient
// assistant built from the business's current settings, or the standby assistant the platform set, or an error, which
// Vapi speaks to the caller before ending the call. Nothing about a business is returned for a number that isn't its.
export const CANT_TAKE = "Sorry, we can't take your call right now. Please call again a little later.";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
// A business at its usage limit (sql/zella_usage_enforcement.sql, switch on) gets the call forwarded to its own number:
// `destination` of type "number" transfers at once without an assistant (ServerMessageResponseAssistantRequestDestination).
const E164 = /^\+[1-9][0-9]{7,14}$/;
export const FORWARD_MESSAGE = "Connecting you now.";
// Minutes used up (or unknown) with no number to forward to, or the business's limit on calls at the same time
// (sql/zella_call_limits.sql): Vapi says this and ends the call (owner's wording, 18 Nov 2026).
export const CLOSED_MESSAGE = "Sorry, we can't take your call right now. Please try again later.";
// The saved assistant's per-call variables: a plain object of short strings with Liquid-safe names, else null.
const VAR_NAME = /^[a-z][a-z0-9_]{0,40}$/;
function savedVariables(v: unknown): Record<string, string> | null {
  if (!v || typeof v !== "object" || Array.isArray(v)) return null;
  const out: Record<string, string> = {};
  const entries = Object.entries(v as Json);
  if (entries.length > 20) return null;
  for (const [k, x] of entries) {
    if (!VAR_NAME.test(k) || typeof x !== "string" || x.length > 20000) return null;
    out[k] = x;
  }
  return out;
}
export function assistantReply(ok: boolean, d: unknown): Json {
  const r = obj(d);
  if (ok && r.outcome === "closed") return { error: CLOSED_MESSAGE };
  if (ok && r.outcome === "forward" && typeof r.forward_number === "string" && E164.test(r.forward_number)) {
    return { destination: { type: "number", number: r.forward_number, message: FORWARD_MESSAGE } };
  }
  if (ok && r.ok === true && r.assistant && typeof r.assistant === "object" && !Array.isArray(r.assistant)) return { assistant: r.assistant };
  // the business's own saved assistant (D-276): its Vapi id and this call's Liquid variables. Only with ok true and
  // outcome served, so it can never be confused with the standby branch below (ok false, fallback_assistant_id)
  const vars = savedVariables(r.variables);
  if (ok && r.ok === true && r.outcome === "served" && typeof r.assistant_id === "string" && UUID.test(r.assistant_id) && vars) {
    return { assistantId: r.assistant_id, assistantOverrides: { variableValues: vars } };
  }
  if (ok && typeof r.fallback_assistant_id === "string" && UUID.test(r.fallback_assistant_id)) return { assistantId: r.fallback_assistant_id };
  return { error: CANT_TAKE };
}

// Headers handed to the database's signature check: only the ones it reads, lower-cased, short.
export const AUTH_HEADERS = ["x-signature", "x-timestamp", "authorization"];
export function authHeaders(h: Headers): Json {
  const out: Json = {};
  for (const k of AUTH_HEADERS) { const v = h.get(k); if (v !== null) out[k] = v.slice(0, 1000); }
  return out;
}

// What the caller of the endpoint is told when the check fails. Nothing more specific: a probe learns nothing.
export const AUTH_OK = "ok";

// A refused request is counted (COM-09): its message type, the auth header NAMES it carried and the refusal reason;
// never a value or content. The count is best effort and never waits: the 401 goes back at once whatever happens.
export const refusalArgs = (type: string, headerNames: string[], reason: unknown) =>
  ({ p_message_type: String(type).slice(0, 40), p_header_names: headerNames.slice(0, AUTH_HEADERS.length), p_reason: String(reason ?? "").slice(0, 30) });
export function recordRefusal(record: (args: Record<string, unknown>) => Promise<unknown>, args: Record<string, unknown>): void {
  let p: Promise<unknown>;
  try { p = Promise.resolve(record(args)).catch(() => undefined); } catch { return; }
  // keep the edge runtime alive for the count after the answer is sent, where it can
  try { (globalThis as { EdgeRuntime?: { waitUntil?: (p: Promise<unknown>) => void } }).EdgeRuntime?.waitUntil?.(p); } catch { /* not on the edge runtime */ }
}

// The caller asked not to be recorded (owner, 14 Dec 2026, option a; sql/zella_recording_per_plan.sql). Vapi can't stop
// a recording part way, so the call is marked and the database keeps nothing of it, whenever its report arrives. Only a
// call this request verified (its signed call id and the business of the number called) is marked; anything else, or a
// failure, tells the receptionist plainly that the recording can't be stopped and to offer a call back.
export const OPTOUT_FAILED = "This could not be noted. Tell the caller you cannot stop the recording on this call, and offer to have a person from the team call them back instead.";
type Rpc = (fn: string, args: Record<string, unknown>) => Promise<{ data: unknown; error: unknown }>;
export async function optOutCall(rpc: Rpc, providerCallId: string | null, businessId: string | null, toolCallId: string): Promise<Json> {
  const name = "do_not_record";
  if (!providerCallId || !businessId) return { name, toolCallId, error: OPTOUT_FAILED };
  const r = await rpc("zella_call_recording_optout", { p_provider_call_id: providerCallId, p_business_id: businessId });
  const d = obj(r.data);
  if (r.error || typeof d.say !== "string") return { name, toolCallId, error: OPTOUT_FAILED };
  if (d.ok !== true) return { name, toolCallId, error: line(d.say, 600) };
  return { name, toolCallId, result: JSON.stringify({ status: "noted", instruction: line(d.say, 600) }) };
}
