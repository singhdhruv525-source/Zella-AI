// Admin safety actions (owner decisions C2, D2 and E4, 2 Dec 2026, and AA1, AA2, AA12 and AA13): requests for a second
// person (the owner role and the permission matrix), live switches and per business "message only", the owner's
// partner, and AI model changes behind a recorded passing evaluation. sql/zella_admin_access_safety.sql,
// sql/zella_live_switches.sql, sql/zella_platform_approvers.sql, sql/zella_ai_model_gate.sql.
// Only the owner and the partner approve (zella_platform_is_approver): switching on needs both of them, switching off
// is either of them, and other admins ask to stop.
//
// Every action runs after index.ts has checked the caller's sign in, two step sign in, platform role and the permission
// in SAFETY_PERMISSIONS. Each one asks a single database function, passing the signed in admin as the actor; the
// database decides who may do it (an approver, never the requester; an owner for AI models; platform.configure or
// platform.on_call to switch off) and writes the audit row in the same transaction, so nothing is audited here.
// This file only checks the shape of the input and turns the database's refusals into words (NN-6, ARC-3).

import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";
import { PERMISSION_CATALOG, RESTRICTED_ROLES } from "./settings.ts";

type Json = Record<string, unknown>;

export const SAFETY_PERMISSIONS: Record<string, string> = {
  access_requests_list: "security.view",
  admin_owner_request: "admins.manage",
  admin_owner_change_request: "admins.manage",
  roles_request: "roles.manage",
  access_request_decide: "security.view",
  access_request_cancel: "security.view",
  live_switches: "businesses.view",
  live_switch_off: "businesses.view",
  live_switch_request: "businesses.view",
  live_switch_decide: "businesses.view",
  live_switch_cancel: "businesses.view",
  live_switch_ask_stop: "businesses.view",
  live_switch_stop_dismiss: "businesses.view",
  platform_approvers: "security.view",
  platform_partner_set: "admins.manage",
  // owner decision D-119: a Zella Voice owner (the owner or the partner, D-80) approves one guarded rollback, with a
  // fresh code (mfa_gate.ts); the database decides who is an owner, records the approval and audits it
  rollback_approve: "security.view",
  ai_models: "businesses.view",
  ai_model_request: "ai.configure",
  ai_model_decide: "businesses.view",
  ai_model_cancel: "businesses.view",
  ai_model_choice_add: "ai.configure",
};

// Actions whose database function also admits the owner and the partner, whatever their role's permissions: the
// approvers read and the access request list (security.view, or an approver), and deciding a live switch or an access
// request (owner decision, 4 Dec 2026: the owner and the partner approve whatever their role; zella_live_switch_decide
// and zella_access_decide check that the actor is the owner or the partner). For these, when the role lacks the
// permission, index.ts asks the database whether the signed in admin is the owner or the partner, so the two checks
// admit the same people.
// rollback_approve (owner decision D-119): the owner or the partner approves undoing a security rule
// provider_deletion_retry (retention.ts, owner decision D-118): the owner or the partner retries a stuck deletion
export const APPROVER_ACTIONS = ["platform_approvers", "access_requests_list", "live_switch_decide", "access_request_decide", "rollback_approve", "provider_deletion_retry"];

export async function approverMayAct(admin: SupabaseClient, action: string, userId: string): Promise<boolean> {
  if (!APPROVER_ACTIONS.includes(action)) return false;
  const { data, error } = await admin.rpc("zella_platform_is_approver", { p_user: userId });
  return !error && data === true;   // fails closed, also before sql/zella_platform_approvers.sql is applied
}

// The rollbacks that undo a security rule and need a Zella Voice owner's approval (sql/zella_rollback_approvals.sql)
export const GUARDED_ROLLBACKS = ["zella_admin_mfa_enrollment", "zella_platform_approvers"];

// What the admin types to confirm. The database checks it too.
export const OFF_WORD = "OFF";
export const ON_WORD = "ON";
export const AI_MODEL_KEYS = ["voice_llm_provider", "voice_llm_model", "call_intel_model", "knowledge_ai_model", "review_ai_model", "spam_ai_model"];

export const SAFETY_REFUSALS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role doesn't allow this.", 403],
  OWNER_REQUIRED: ["Only a Zella Voice owner can do this.", 403],
  APPROVER_REQUIRED: ["Only a Zella Voice owner can do this. You can ask the owners.", 403],
  ALREADY_APPROVED: ["You've already approved this. It waits for the other person.", 409],
  PARTNER_NOT_SET: ["Switching on needs the two Zella Voice owners, and the second owner isn't named yet. Nothing was changed.", 409],
  PARTNER_IS_OWNER: ["The second Zella Voice owner has to be a different person from the first, and can't also hold the owner role. Nothing was changed.", 400],
  PARTNER_FUNCTION_REQUIRED: ["Approving admins are replaced by the second Zella Voice owner. Name the second owner instead.", 409],
  OWN_ACCESS: ["You can't do this for your own account.", 403],
  ALREADY_OFF: ["This is already off.", 409],
  OWN_REQUEST: ["Someone else has to decide this. Nobody approves their own request, or one about themselves.", 403],
  REASON_REQUIRED: ["Give a short reason (it goes in the audit log).", 400],
  DECISION_REQUIRED: ["Choose approve or reject.", 400],
  CONFIRM_MISMATCH: ["What you typed doesn't match the word the dialog asks for.", 400],
  SECOND_PERSON_REQUIRED: ["This needs a second person. Ask for it, and the other Zella Voice owner approves it.", 409],
  REQUEST_OPEN: ["There is already a request waiting for this. Decide or cancel that one first.", 409],
  NOT_REQUESTED: ["This request was already decided, cancelled or expired.", 409],
  ALREADY_OWNER: ["This person is already a Zella Voice owner.", 409],
  ALREADY_ON: ["This is already on.", 409],
  UNCHANGED: ["That's what it is already. Nothing to ask for.", 409],
  INVALID_ROLE: ["Only the restricted roles can be changed.", 400],
  INVALID_PERMISSION: ["One of those permissions can't be given to a role.", 400],
  INVALID_KIND: ["That kind of request isn't known.", 400],
  UNKNOWN_SWITCH: ["That switch can't be changed here.", 400],
  BUSINESS_NOT_FOUND: ["That business wasn't found.", 404],
  TARGET_GONE: ["That admin no longer has access, so nothing was changed.", 409],
  UNKNOWN_SETTING: ["That isn't an AI model setting.", 400],
  INVALID_VALUE: ["Enter the value exactly as the provider writes it (letters, numbers, dots, dashes).", 400],
  ALREADY_LISTED: ["That value is already on the list.", 409],
  NOT_IN_ALLOWED_LIST: ["Choose a value from the allowed list.", 400],
  NEEDS_PASSING_EVAL: ["Needs a passing evaluation. There is no recorded passing evaluation run for this value, so nothing was changed.", 409],
  NOT_INSTALLED: ["This isn't installed on the database right now, so nothing was changed.", 503],
  NOT_FOUND: ["Not found.", 404],
  // D-80: removing or demoting either Zella Voice owner needs both owners (sql/zella_partner_equal_owner.sql)
  OWNER_CHANGE_NEEDS_REQUEST: ["Removing or changing a Zella Voice owner needs both owners. Ask, and the other owner confirms it. Nothing was changed.", 409],
  NOT_AN_OWNER: ["That person isn't a Zella Voice owner, so there is nothing to ask the other owner. Nothing was changed.", 409],
  INVALID_OWNER_CHANGE: ["That change can't be asked for this owner. Nothing was changed.", 400],
  // sql/zella_rollback_approvals.sql (owner decision D-119)
  ROLLBACK_NOT_GUARDED: ["That rollback doesn't need an owner's approval, or doesn't exist.", 400],
  ROLLBACK_ALREADY_APPROVED: ["This rollback is already approved and waiting to be run (an approval lasts 24 hours).", 409],
  LAST_OWNER: ["Zella Voice must keep at least one active owner. Nothing was changed.", 409],
};

// What an owner change may ask for: deactivate, clear the partner, or another role for the owner role account
export const OWNER_CHANGES = ["deactivate", "clear_partner", "super_admin", "platform_operations", "billing_admin", "support_admin", "security_admin", "read_only_admin"];

// A database call. The refusal's code is the first word of the error, so BUSINESS_NOT_FOUND never reads as NOT_FOUND.
function rpcWith(admin: SupabaseClient, kit: PlatformKit) {
  return async (fn: string, args: Json) => {
    const { data, error } = await admin.rpc(fn, args);
    if (error) {
      const message = String(error.message ?? "");
      const code = (message.match(/^([A-Z_]+)\b/) ?? [])[1];
      if (code && SAFETY_REFUSALS[code]) {
        const e = new kit.InputError(SAFETY_REFUSALS[code][0], SAFETY_REFUSALS[code][1]);
        (e as unknown as { code: string }).code = code;
        throw e;
      }
      if ((error as { code?: string }).code === "PGRST202" || /Could not find the function/.test(message)) {
        throw new kit.InputError("This isn't installed on the database yet, so nothing was changed.", 503);
      }
      throw error;
    }
    return data;
  };
}

export function safetyHandlers(admin: SupabaseClient, fields: Json, kit: PlatformKit, userId: string) {
  const { text, InputError, requireId } = kit;
  const rpc = rpcWith(admin, kit);
  const reason = (required = true) => {
    const r = text(fields.reason, 300);
    if (required && r.length < 3) throw new InputError("Give a short reason (it goes in the audit log).");
    return r || null;
  };
  const decision = () => {
    if (typeof fields.approve !== "boolean") throw new InputError("Choose approve or reject.");
    return fields.approve;
  };
  // a business's switch is its full service; without a business, a platform switch by key
  const target = () => {
    if (fields.businessId !== undefined && fields.businessId !== null) return { key: "full_service", business: requireId(fields.businessId) };
    const key = text(fields.key, 60);
    if (!/^[a-z0-9_]+_(live|enabled)$/.test(key)) throw new InputError(SAFETY_REFUSALS.UNKNOWN_SWITCH[0]);
    return { key, business: null };
  };
  const modelKey = () => {
    const key = text(fields.key, 60);
    if (!AI_MODEL_KEYS.includes(key)) throw new InputError("That isn't an AI model setting.");
    return key;
  };

  const raw: Record<string, () => unknown> = {
    access_requests_list: () => rpc("zella_access_requests", { p_actor: userId }),
    admin_owner_request: async () => ({
      id: await rpc("zella_access_request", { p_actor: userId, p_kind: "owner_role", p_target: requireId(fields.userId, "admin"), p_role: null, p_permissions: null, p_reason: reason() }),
      status: "requested",
    }),
    // D-80: one owner asks to deactivate or demote an owner, or to clear the partner; the other owner confirms it
    // (access_request_decide). The database checks who may ask and about whom.
    admin_owner_change_request: async () => {
      const change = text(fields.change, 40);
      if (!OWNER_CHANGES.includes(change)) throw new InputError(SAFETY_REFUSALS.INVALID_OWNER_CHANGE[0]);
      const target = requireId(fields.userId, "admin");
      return { id: await rpc("zella_access_request", { p_actor: userId, p_kind: "owner_change", p_target: target, p_role: change, p_permissions: null, p_reason: reason() }), status: "requested", change };
    },
    roles_request: async () => {
      const role = text(fields.role, 40);
      if (!RESTRICTED_ROLES.includes(role)) throw new InputError("Only the restricted roles can be changed");
      const known = new Set(PERMISSION_CATALOG.map(([p]) => p));
      const permissions = [...new Set((Array.isArray(fields.permissions) ? fields.permissions : []).map((p) => text(p, 60)))].filter((p) => known.has(p));
      const r = reason();
      return { id: await rpc("zella_access_request", { p_actor: userId, p_kind: "role_permissions", p_target: null, p_role: role, p_permissions: permissions, p_reason: r }), role, status: "requested" };
    },
    access_request_decide: async () => {
      const id = requireId(fields.id, "request");
      const approve = decision();
      const r = reason(!approve);
      const out = await rpc("zella_access_decide", { p_actor: userId, p_id: id, p_approve: approve, p_reason: r }) as Json | null;
      // ACC-18: an owner deactivated or given another role is signed out everywhere, as admin_update does; clearing only
      // the partner place changes no role. The change itself stands either way, and the answer says if signing out failed.
      if (out?.kind === "owner_change" && out.status === "applied" && out.role !== "clear_partner" && typeof out.target_user === "string") {
        const { data, error } = await admin.rpc("zella_end_user_sessions", { p_user_id: out.target_user });
        if (error || typeof data !== "number") return { ...out, sessionsWarning: "The change is saved, but their devices could not be signed out. Use Sign out everywhere on Users and access." };
        return { ...out, sessionsEnded: data };
      }
      return out;
    },
    access_request_cancel: async () => ({ status: await rpc("zella_access_cancel", { p_actor: userId, p_id: requireId(fields.id, "request") }) }),

    live_switches: () => rpc("zella_live_switches", { p_actor: userId }),
    live_switch_off: () => {
      const t = target();
      const confirm = text(fields.confirm, 20);
      if (confirm.toUpperCase() !== OFF_WORD) throw new InputError(`Type ${OFF_WORD} to confirm.`);
      return rpc("zella_live_switch_off", { p_actor: userId, p_key: t.key, p_business: t.business, p_confirm: confirm, p_reason: reason() });
    },
    live_switch_request: async () => {
      const t = target();
      return { id: await rpc("zella_live_switch_request_on", { p_actor: userId, p_key: t.key, p_business: t.business, p_reason: reason() }), status: "requested" };
    },
    live_switch_decide: () => {
      const id = requireId(fields.id, "request");
      const approve = decision();
      const confirm = text(fields.confirm, 20);
      if (approve && confirm.toUpperCase() !== ON_WORD) throw new InputError(`Type ${ON_WORD} to confirm.`);
      const r = reason(!approve);
      return rpc("zella_live_switch_decide", { p_actor: userId, p_id: id, p_approve: approve, p_confirm: approve ? confirm : null, p_reason: r });
    },
    live_switch_cancel: async () => ({ status: await rpc("zella_live_switch_cancel", { p_actor: userId, p_id: requireId(fields.id, "request") }) }),
    live_switch_ask_stop: () => {
      const t = target();
      return rpc("zella_live_switch_ask_stop", { p_actor: userId, p_key: t.key, p_business: t.business, p_reason: reason() });
    },
    live_switch_stop_dismiss: async () => ({
      status: await rpc("zella_live_switch_stop_dismiss", { p_actor: userId, p_id: requireId(fields.id, "ask"), p_reason: reason() }),
    }),

    platform_approvers: () => rpc("zella_platform_approvers", { p_actor: userId }),
    // D-119: the database checks the owner, the rollback and the reason again, and audits it
    rollback_approve: () => {
      const migration = text(fields.migration, 80);
      if (!GUARDED_ROLLBACKS.includes(migration)) throw new InputError(SAFETY_REFUSALS.ROLLBACK_NOT_GUARDED[0], SAFETY_REFUSALS.ROLLBACK_NOT_GUARDED[1]);
      return rpc("zella_rollback_approve", { p_actor: userId, p_migration: migration, p_reason: reason() });
    },
    // null clears the partner; the database checks the caller is the owner
    platform_partner_set: () => rpc("zella_platform_partner_set", {
      p_actor: userId, p_user: fields.userId === null ? null : requireId(fields.userId, "admin"), p_reason: reason(),
    }),

    ai_models: () => rpc("zella_ai_model_overview", { p_actor: userId }),
    ai_model_request: async () => {
      const key = modelKey();
      const value = text(fields.value, 80);
      if (!value) throw new InputError(SAFETY_REFUSALS.NOT_IN_ALLOWED_LIST[0]);
      return { id: await rpc("zella_ai_model_request", { p_actor: userId, p_key: key, p_value: value, p_reason: reason() }), status: "requested" };
    },
    ai_model_decide: () => {
      const id = requireId(fields.id, "request");
      const approve = decision();
      return rpc("zella_ai_model_decide", { p_actor: userId, p_id: id, p_approve: approve, p_reason: reason(!approve) });
    },
    ai_model_cancel: async () => ({ status: await rpc("zella_ai_model_cancel", { p_actor: userId, p_id: requireId(fields.id, "request") }) }),
    ai_model_choice_add: () => {
      const key = modelKey();
      return rpc("zella_ai_model_choice_add", { p_actor: userId, p_key: key, p_value: text(fields.value, 80), p_reason: reason() });
    },
  };
  // every handler answers with a promise, so a refusal before the database is asked is a rejection like any other
  const handlers: Record<string, () => Promise<unknown>> = Object.fromEntries(Object.entries(raw).map(([k, f]) => [k, async () => await f()]));
  return { handlers, audited: {} as Record<string, (r: Json) => Json> };
}
