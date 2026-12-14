// AI and phone admin actions (owner decisions AP1 to AP12 and AA4 to AA16, 2 Dec 2026): Today, setup test calls, number
// moves, emergencies, the weekly call samples, call search, knowledge gap counts and the platform AI change rollout.
// sql/zella_setup_test_calls.sql, zella_number_moves.sql, zella_emergency_ack.sql, zella_call_samples.sql,
// zella_call_search.sql, zella_knowledge_gap_counts.sql, zella_ai_rollouts.sql, zella_aiphone_today.sql.
//
// Every action runs after index.ts has checked the caller's sign in, two step sign in and businesses.view. Each asks one
// database function with the signed in admin as the actor; the database decides who may do it (the owner or the
// partner, telephony.manage, calls.content, support.manage, ai.configure) and writes the audit row in the same
// transaction. This file only checks the shape of the input and turns refusals into words (NN-6, ARC-3).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";

type Json = Record<string, unknown>;

export const AIPHONE_ACTIONS = ["aiphone_today", "setup_test_call_request", "setup_test_calls", "number_moves_list", "number_move_prepare",
  "number_move_decide", "number_move_complete", "number_move_cancel", "emergencies_list", "call_samples", "call_sample_open", "call_sample_verdict",
  "call_samples_summary", "call_search", "knowledge_gaps_overview", "ai_rollouts", "ai_rollout_propose", "ai_rollout_approve", "ai_rollout_reject",
  "ai_rollout_pilot", "ai_rollout_widen", "ai_rollout_cancel", "recording_status"] as const;
// index.ts checks this; the real rule is in the database
export const AIPHONE_PERMISSIONS: Record<string, string> = Object.fromEntries(AIPHONE_ACTIONS.map((a) => [a, "businesses.view"]));
// approving a move or a platform AI change needs a fresh authenticator code (mfa_gate.ts)
export const AIPHONE_FRESH_CODE = ["number_move_decide", "number_move_complete", "ai_rollout_approve"];

export const AIPHONE_REFUSALS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role doesn't allow this.", 403],
  APPROVER_REQUIRED: ["Only a Zella Voice owner can do this.", 403],
  OWN_REQUEST: ["Someone else has to decide this. Nobody approves their own request.", 403],
  REASON_REQUIRED: ["Give a short reason (it goes in the audit log).", 400],
  DECISION_REQUIRED: ["Choose approve or reject.", 400],
  NOT_IN_SETUP: ["Test calls are only for a business that is still being set up.", 409],
  NO_BUSINESS_NUMBER: ["This business has no valid US phone number to test. Add its number first.", 409],
  NUMBER_NOT_FOUND: ["That number wasn't found on this business.", 404],
  NOT_A_US_NUMBER: ["Test calls go only to US numbers.", 400],
  TOO_MANY: ["This business has had 5 test calls in the last 24 hours. Try again later.", 429],
  BUSINESS_NOT_FOUND: ["That business wasn't found.", 404],
  CONSENT_REQUIRED: ["Record the business's consent: who agreed, how and when.", 400],
  CONSENT_IN_FUTURE: ["The consent date can't be in the future.", 400],
  SAME_BUSINESS: ["The number already belongs to that business.", 409],
  BUSINESS_CLOSED: ["That business is closed.", 409],
  MOVE_OPEN: ["This number already has a move waiting. Finish or cancel that one first.", 409],
  CONSENT_BEFORE_STOP: ["The business stopped this move of its number. A new move needs its new consent, given after it stopped the move.", 409],
  ORDER_OPEN: ["This number has an open order. Finish or cancel it first.", 409],
  NOT_PENDING: ["This was already decided or cancelled.", 409],
  NOT_APPROVED: ["This hasn't been approved yet.", 409],
  ON_HOLD: ["The 24 hour hold hasn't ended yet. Nothing was moved.", 409],
  STALE: ["The number changed since this move was prepared, so nothing was moved. Prepare a new move.", 409],
  INVALID_VERDICT: ["Choose one of the verdicts.", 400],
  NOTE_REQUIRED: ["Add a short note saying what was wrong.", 400],
  ALREADY_REVIEWED: ["This call was already reviewed.", 409],
  SEARCH_REQUIRED: ["Enter a business name or the caller's last 4 digits.", 400],
  INVALID_SEARCH: ["Enter at least 2 letters of the business name, or exactly 4 digits.", 400],
  INVALID_WINDOW: ["Choose a period of up to 31 days.", 400],
  NOT_IN_ALLOWED_LIST: ["Choose a value from the allowed list.", 400],
  ROLLOUT_OPEN: ["A change to this setting is already rolling out. Finish or cancel it first.", 409],
  NEEDS_PASSING_EVAL: ["Needs a passing evaluation. No passing evaluation run is recorded for this value, so nothing was approved.", 409],
  NOT_WAITING_FOR_APPROVAL: ["This isn't waiting for an approval right now.", 409],
  NOT_LIVE: ["The pilot has to be a live business.", 409],
  REGULATED_INDUSTRY: ["A business in a regulated industry is never the pilot.", 409],
  NOT_IN_PILOT: ["Only a change in its pilot can move to 5%.", 409],
  NOT_OPEN: ["This rollout is already finished.", 409],
  NOT_FOUND: ["Not found.", 404],
};

export function aiphoneHandlers(admin: SupabaseClient, fields: Json, kit: PlatformKit, userId: string) {
  const { text, InputError, requireId } = kit;
  const rpc = async (fn: string, args: Json) => {
    const { data, error } = await admin.rpc(fn, { p_actor: userId, ...args });
    if (error) {
      const code = (String(error.message ?? "").match(/^([A-Z_]+)\b/) ?? [])[1];
      if (code && AIPHONE_REFUSALS[code]) {
        const e = new InputError(AIPHONE_REFUSALS[code][0], AIPHONE_REFUSALS[code][1]);
        (e as unknown as { code: string }).code = code;
        throw e;
      }
      if ((error as { code?: string }).code === "PGRST202" || /Could not find the function/.test(String(error.message ?? ""))) {
        throw new InputError("This isn't installed on the database yet, so nothing was changed.", 503);
      }
      throw error;
    }
    return data;
  };
  const reason = () => {
    const r = text(fields.reason, 300);
    if (r.length < 3) throw new InputError(AIPHONE_REFUSALS.REASON_REQUIRED[0]);
    return r;
  };
  const optionalId = (v: unknown, what: string) => v === undefined || v === null || v === "" ? null : requireId(v, what);
  const when = (v: unknown) => {
    if (v === undefined || v === null || v === "") return null;
    const d = new Date(String(v));
    if (isNaN(d.getTime())) throw new InputError("Enter a valid date and time.");
    return d.toISOString();
  };
  const int = (v: unknown, fallback: number) => Number.isInteger(v) ? v as number : fallback;
  const approve = () => {
    if (typeof fields.approve !== "boolean") throw new InputError(AIPHONE_REFUSALS.DECISION_REQUIRED[0]);
    return fields.approve;
  };

  const raw: Record<string, () => unknown> = {
    aiphone_today: () => rpc("zella_aiphone_today", {}),
    setup_test_call_request: () => rpc("zella_setup_test_call_request", {
      p_business: requireId(fields.businessId, "business"), p_number: optionalId(fields.numberId, "number"), p_reason: reason() }),
    setup_test_calls: () => rpc("zella_setup_test_calls", { p_business: requireId(fields.businessId, "business") }),
    number_moves_list: () => rpc("zella_number_moves", { p_limit: int(fields.limit, 50) }),
    number_move_prepare: () => rpc("zella_number_move_prepare", {
      p_number: requireId(fields.numberId, "number"), p_to: requireId(fields.toBusinessId, "business"),
      p_consent_note: text(fields.consentNote, 300), p_consent_at: when(fields.consentAt), p_reason: reason() }),
    number_move_decide: () => rpc("zella_number_move_decide", { p_id: requireId(fields.id, "move"), p_approve: approve(), p_reason: reason() }),
    number_move_complete: () => rpc("zella_number_move_complete", { p_id: requireId(fields.id, "move") }),
    number_move_cancel: () => rpc("zella_number_move_cancel", { p_id: requireId(fields.id, "move"), p_reason: reason() }),
    emergencies_list: () => rpc("zella_aiphone_emergencies", { p_days: int(fields.days, 7) }),
    call_samples: () => rpc("zella_call_samples", { p_week: text(fields.week, 10) || null, p_limit: int(fields.limit, 50), p_offset: int(fields.offset, 0) }),
    call_sample_open: () => rpc("zella_call_sample_open", { p_id: requireId(fields.id, "sample"), p_reason: reason() }),
    call_sample_verdict: () => rpc("zella_call_sample_verdict", { p_id: requireId(fields.id, "sample"), p_verdict: text(fields.verdict, 30), p_note: text(fields.note, 500) || null }),
    call_samples_summary: () => rpc("zella_call_samples_summary", { p_week: text(fields.week, 10) || null }),
    call_search: () => rpc("zella_aiphone_call_search", {
      p_business: text(fields.business, 100) || null, p_last4: text(fields.last4, 20) || null /* whole, so the database refuses anything but 4 digits */, p_from: when(fields.from), p_to: when(fields.to),
      p_reason: reason(), p_limit: int(fields.limit, 50), p_offset: int(fields.offset, 0) }),
    knowledge_gaps_overview: () => rpc("zella_aiphone_knowledge_gaps", {}),
    ai_rollouts: () => rpc("zella_ai_rollouts", {}),
    ai_rollout_propose: async () => ({ id: await rpc("zella_ai_rollout_propose", { p_key: text(fields.key, 60), p_value: text(fields.value, 80), p_reason: reason() }) }),
    ai_rollout_approve: () => rpc("zella_ai_rollout_approve", { p_id: requireId(fields.id, "rollout"), p_reason: reason() }),
    ai_rollout_reject: () => rpc("zella_ai_rollout_reject", { p_id: requireId(fields.id, "rollout"), p_reason: reason() }),
    ai_rollout_pilot: () => rpc("zella_ai_rollout_pilot", { p_id: requireId(fields.id, "rollout"), p_business: requireId(fields.businessId, "business") }),
    ai_rollout_widen: () => rpc("zella_ai_rollout_widen", { p_id: requireId(fields.id, "rollout") }),
    ai_rollout_cancel: () => rpc("zella_ai_rollout_cancel", { p_id: requireId(fields.id, "rollout"), p_reason: reason() }),
    // a business's call recording, as its plan sets it (Create a business, step 4; sql/zella_recording_per_plan.sql)
    recording_status: () => rpc("zella_recording_status", { p_business: requireId(fields.businessId, "business") }),
  };
  const handlers: Record<string, () => Promise<unknown>> = Object.fromEntries(Object.entries(raw).map(([k, f]) => [k, async () => await f()]));
  return { handlers };
}
