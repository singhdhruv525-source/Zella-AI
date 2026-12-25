// The admin Business detail page (/businesses/<id>): what one admin may see and do there.
//
// index.ts checks each action's permission before it runs (the permission lookup and the role grant there); this module
// adds what the page itself needs on top: the full permission set of the signed in admin, so business_detail can leave
// out what the admin may not read (activity without audit.view) and the web app can hide what they can't use.
// New actions for this page are listed in DETAIL_PERMISSIONS and joined to index.ts with one lookup line, like
// platform.ts.

import type { SupabaseClient } from "@supabase/supabase-js";
import { PERMISSION_CATALOG, RESTRICTED_ROLES } from "./settings.ts";
import { mask, maskText } from "./mask.ts";
import { OPEN_OWNER_INVITATION, latestOwnerInvitation } from "./ownerInvitation.ts";
import { missingColumn } from "./config.ts";
import { actorName, PLAN_SNAPSHOT_ACTION, seesPlanSnapshots } from "./access.ts";
import { MEMBER_SUPPORT_PERMISSION, type Member, reasonProblem, statusProblem } from "./member_support.ts";
import { TICKET_WORDS_PERMISSION, ticketAuditFor } from "./ticket_words.ts";

// What business_detail borrows from index.ts (passed in, so this module has no import cycle and can be tested).
export type DetailDeps = {
  // deno-lint-ignore no-explicit-any
  loadSetup: (admin: SupabaseClient, businessId: string) => Promise<any>;
  viewerId?: string;   // the signed in admin, for the support access record (BIZ-22)
  viewerRole?: string | null;   // index.ts ownerRole (owner_flag.ts): plan save rows only for a Zella Voice owner (D-72, D-80); none = left out
};

type Row = Record<string, unknown>;

// ---- What an audit row records about the state before a change (BIZ-17) ----
// A handler hangs the "before" values on its result under this Symbol key. JSON leaves Symbol keys out, so before values
// (an earlier owner name, setup slices) never reach the browser in the response; only the audit builders read them.
export const AUDIT_BEFORE = Symbol("audit before");
export function withBefore<T extends object>(result: T, before: Row | null): T {
  Object.defineProperty(result, AUDIT_BEFORE, { value: before, enumerable: false });
  return result;
}
export const beforeOf = (result: unknown): Row | null =>
  ((result as Record<symbol, unknown> | null)?.[AUDIT_BEFORE] as Row | null | undefined) ?? null;

// The lifecycle fields a suspend, reactivate, cancel or finish changes.
export const LIFECYCLE_FIELDS = ["is_active", "onboarding_status", "suspended_at", "cancel_at", "cancelled_at"] as const;
export const lifecycleOf = (b: Row | null) => b ? Object.fromEntries(LIFECYCLE_FIELDS.map((k) => [k, b[k] ?? null])) : null;

// A business's own contact details: an audit row names them when they change, never their values (DB-13, PRV-2).
export const CONTACT_FIELDS = ["email", "phone", "address_line_1", "address_line_2", "postal_code"];
export function businessChange(before: Row | null, after: Row) {
  const oldData: Row = {}, newData: Row = {}, contacts: string[] = [];
  for (const [k, v] of Object.entries(after)) {
    const was = before ? (before[k] ?? null) : null;
    const now = v === "" ? null : v;
    if (before && was === now) continue;
    if (CONTACT_FIELDS.includes(k)) { if (now !== null || was !== null) contacts.push(k); continue; }
    if (before) oldData[k] = was;
    newData[k] = now;
  }
  if (contacts.length) newData.contact_fields_changed = contacts;
  return { old_data: before ? oldData : null, new_data: newData };
}

// Permission each action of this module needs (index.ts: `?? DETAIL_PERMISSIONS[action]`).
export const DETAIL_PERMISSIONS: Record<string, string> = {
  business_size_save: "businesses.manage",   // BIZ-08: was a browser RPC open to owner and super admin only
  business_contacts_reveal: "businesses.manage",   // BIZ-22 (REVEAL_PERMISSION): needs the owner's approval to deploy
  invitation_cancel: "businesses.manage",   // BIZ-21 (CANCEL_PERMISSION): needs the owner's approval to deploy
  member_set_status: MEMBER_SUPPORT_PERMISSION,   // UI-06 part c: needs the owner's approval to deploy
  member_mfa_reset: MEMBER_SUPPORT_PERMISSION,   // UI-06 part d: needs the owner's approval to deploy
  member_set_role: MEMBER_SUPPORT_PERMISSION,   // #169 rebuild R7 (D-115): needs the owner's approval to deploy
  member_invite: MEMBER_SUPPORT_PERMISSION,   // #169 rebuild R8: needs the owner's approval to deploy
  member_invite_cancel: MEMBER_SUPPORT_PERMISSION,   // #169 rebuild R8
  business_pack_catalog: "billing.view",   // CFG-22
  business_pack_grant: "billing.manage",   // CFG-22: needs the owner's approval to deploy; each real grant too
};

// CFG-22: the database's refusals from zella_admin_pack_grant, in words.
export const PACK_GRANT_ERRORS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role can't grant packs (it needs billing.manage).", 403],
  REASON_REQUIRED: ["Give a reason of at least 5 characters.", 400],
  BAD_IDEMPOTENCY_KEY: ["Close the dialog and try again.", 400],
  UNKNOWN_PACK: ["That pack isn't on sale any more. Choose another.", 400],
  NO_CURRENT_PERIOD: ["This business has no current billing period (no active plan or trial), so a pack can't be added yet.", 409],
  IDEMPOTENCY_CONFLICT: ["This grant was already used for a different pack. Close the dialog and start again.", 409],
};
export function packGrantError(message: string | undefined): [string, number] | null {
  const code = Object.keys(PACK_GRANT_ERRORS).find((c) => (message ?? "").includes(c));
  return code ? PACK_GRANT_ERRORS[code] : null;
}

// ---- Owner invitations (BIZ-21; lane E defaults, owner can change; needs approval before deploy) ----
// Resend is refused for RESEND_COOLDOWN_MINUTES after the last invitation actually went out (invited_at is set only on
// a successful send, so a failed send can be retried at once). Cancelling needs a reason.
// #169 rebuild R7: what zella_admin_member_set_role's refusals mean (sql/zella_admin_member_role.sql). D-115: owners
// are made and changed only through ownership transfer.
export const MEMBER_ROLES = ["admin", "manager", "staff", "viewer"] as const;
export const MEMBER_ROLE_ERRORS: Record<string, [string, number]> = {
  OWNER_NOT_HERE: ["An owner can't be made or changed here. That needs an ownership transfer. Nothing was changed.", 409],
  BAD_ROLE: ["Choose Admin, Manager, Staff or Viewer.", 400],
  // L2 (owner, 5 Dec 2026, replaces D-115 for this path): only the business owner makes someone an Admin (REQ-LC-06)
  ADMIN_OWNER_ONLY: ["Only the business owner can make someone an Admin or change an Admin's role. Nothing was changed.", 403],
  REASON_REQUIRED: ["Give a reason of 10 to 300 characters.", 400],
  STALE: ["This member's role changed meanwhile. Reload the page to see it. Nothing was changed.", 409],
  NO_CHANGE: ["This member already has that role. Nothing was changed.", 409],
  NOT_MEMBER: ["This person isn't a member of this business anymore. Reload the page. Nothing was changed.", 404],
  NOT_FOUND: ["This business wasn't found. Nothing was changed.", 404],
  NOT_ALLOWED: ["Your admin role doesn't allow changing a member's role. Nothing was changed.", 403],
  // accepting it would give a member who isn't active the invitation's role back (zella_accept_my_invitations)
  OPEN_INVITATION: ["This person has an open invitation to this business, and accepting it would bring back the invitation's role. Cancel the invitation first. Nothing was changed.", 409],
};
// #169 rebuild R8: what the staff invitation functions' refusals mean (sql/zella_admin_staff_invite.sql,
// sql/zella_admin_staff_invite_manage.sql). Each says nothing was saved or changed (UX-10).
export const STAFF_INVITE_ERRORS: Record<string, [string, number]> = {
  OWNER_NOT_HERE: ["Owners can't be invited here. The owner joins through the owner invitation. Nothing was saved.", 409],
  ADMIN_OWNER_ONLY: ["Only the business owner can invite someone as an Admin. Nothing was saved.", 403],
  MEMBER_ROLE_PROTECTED: ["This email belongs to an owner or Admin of this business, so it can't be invited here. Only the business owner changes their role. Nothing was saved.", 409],
  NOT_ADMIN_INVITATION: ["This invitation was made in the business's own app, so it's sent again from there. Nothing was changed.", 409],
  PAYMENT_STOP_UNKNOWN: ["Zella Voice couldn't check this business's payment status. Nothing was saved. Try again in a few minutes.", 503],
  PAUSED_FOR_PAYMENT: ["This business is paused for payment, so no one can be invited until its plan bill is paid. Nothing was saved.", 409],
  INVITE_EMAILS_OFF: ["Invitation emails are off, so nothing was sent. Nothing was changed.", 409],
  BAD_ROLE: ["Choose Manager, Staff or Viewer. Nothing was saved.", 400],
  BAD_EMAIL: ["Enter a full email address, like name@example.com. Nothing was saved.", 400],
  REASON_REQUIRED: ["Give a reason of 10 to 300 characters. Nothing was saved.", 400],
  ALREADY_A_MEMBER: ["This email is already a member of this business. Nothing was saved.", 409],
  ALREADY_INVITED: ["This email already has an open invitation. Use Send again on it instead. Nothing was saved.", 409],
  TEAM_LIMIT_REACHED: ["Every seat on this business's plan is taken. Change the plan or remove someone first. Nothing was saved.", 409],
  TOO_MANY_INVITES: ["Too many invitations for this business in a short time (20 an hour, 60 a day). Try again later. Nothing was saved.", 429],
  RESEND_TOO_SOON: ["An email for this invitation went out less than 10 minutes ago. Try again after that. Nothing was changed.", 409],
  BUSINESS_CLOSED: ["This business is canceled, so no one can be invited. Nothing was saved.", 409],
  CLOSED: ["This invitation was accepted or canceled meanwhile. Reload the page to see it. Nothing was changed.", 409],
  NOT_FOUND: ["This invitation or business wasn't found. Reload the page. Nothing was changed.", 404],
  NOT_ALLOWED: ["Your admin role doesn't allow inviting people to a business. Nothing was saved.", 403],
};
const STAFF_INVITE_MISSING = "Staff invitations from this page need a database update that isn't applied yet. Nothing was saved.";
// the design system: never "database update" on screens
export const ROLE_CHANGE_MISSING = "Changing a member's role isn't available yet. Nothing was changed.";
export const STALE_PAGE = "This page is out of date. Reload the page and try again. Nothing was changed.";
// SEC-18: raising a role is a sensitive action and needs a second confirmation, the pop-up's check box. The order is
// the rulebook's role ladder (TEN-9). A role the page showed that isn't on the ladder counts as a raise, so the check is
// never skipped by a strange value.
const ROLE_RANK: Record<string, number> = { viewer: 1, staff: 2, manager: 3, admin: 4 };
export function isRoleRaise(from: string, to: string): boolean {
  const a = ROLE_RANK[from], b = ROLE_RANK[to];
  return a === undefined || b === undefined || b > a;
}
export const RAISE_CHECK_NEEDED = "Raising a role needs the check box ticked: confirm the business owner asked for it. Nothing was changed.";

export const RESEND_COOLDOWN_MINUTES = 5;
export const CANCEL_PERMISSION = "businesses.manage";
export const CANCEL_REASON = { min: 10, max: 300 };

// When the next resend may go out, or null when it may go now.
export function resendAllowedAt(invitedAt: string | null | undefined, now: Date): Date | null {
  if (!invitedAt) return null;
  const at = new Date(new Date(invitedAt).getTime() + RESEND_COOLDOWN_MINUTES * 60000);
  return at > now ? at : null;
}

// ---- Audited support access (BIZ-22; lane E defaults, owner can change; needs approval before deploy) ----
// Every open of a business is recorded once per admin and business in VIEW_DEDUPE_MINUTES. Those rows, and reveals,
// are kept out of the business's Activity list and shown in their own Support access list (audit.view).
export const VIEW_DEDUPE_MINUTES = 30;
export const SUPPORT_ACCESS_ACTIONS = ["business.viewed", "support.contacts_revealed"];
export const REVEAL_PERMISSION = "businesses.manage";
export const REVEAL_REASON = { min: 10, max: 300 };

// What index.ts lends this module's handlers (the same helpers platform.ts gets).
export type DetailKit = {
  text: (v: unknown, max?: number) => string;
  requireId: (v: unknown, label?: string) => string;
  InputError: new (message: string, status?: number) => Error;
};

type Audit = { action: string; business_id?: string | null; entity_type?: string | null; entity_id?: string | null; old_data?: Row | null; new_data?: Row | null };

export const BUSINESS_SIZES = ["small", "medium", "large"] as const;

// This page's actions. Each returns what the page shows; `audited` says what each records (null records nothing).
export function detailHandlers(admin: SupabaseClient, fields: Row, k: DetailKit, userId = "", caller?: SupabaseClient) {
  // #169 rebuild R8: one call to a staff invitation function, its refusals in words, its absence said plainly
  const staffInviteRpc = async (fn: string, args: Row): Promise<Row> => {
    const { data, error } = await admin.rpc(fn, args);
    if (error) {
      const m = error.message ?? "";
      const code = Object.keys(STAFF_INVITE_ERRORS).find((c) => new RegExp(`(^|\\W)${c}(\\W|$)`).test(m));
      if (code) throw new k.InputError(...STAFF_INVITE_ERRORS[code]);
      if (error.code === "PGRST202" || m.includes(fn)) throw new k.InputError(STAFF_INVITE_MISSING, 503);
      throw error;
    }
    return (data ?? {}) as Row;
  };
  const handlers: Record<string, () => Promise<unknown>> = {
    // CFG-22: the packs an admin can grant (active catalog rows).
    business_pack_catalog: async () => {
      const { data, error } = await admin.from("billing_pack_catalog").select("code, resource, quantity, price_cents, currency")
        .eq("active", true).order("resource").order("quantity");
      if (error) throw error;
      return { packs: data ?? [] };
    },
    // CFG-22: grant one pack, with a reason. Runs as the admin themselves (the caller's own client, after the function's
    // two step check), so zella_admin_pack_grant checks billing.manage for them and records billing.pack_granted with
    // their id; one idempotency key per dialog means a double click grants once. Never opens a period to make it work.
    business_pack_grant: async () => {
      if (!caller) throw new k.InputError("Not available", 500);
      const businessId = k.requireId(fields.businessId);
      const packCode = k.text(fields.packCode, 40);
      const reason = k.text(fields.reason, 500);
      const idempotencyKey = k.text(fields.idempotencyKey, 100);
      if (!packCode) throw new k.InputError("Choose a pack");
      if (reason.length < 5) throw new k.InputError(PACK_GRANT_ERRORS.REASON_REQUIRED[0]);
      const { data, error } = await caller.rpc("zella_admin_pack_grant", {
        p_business_id: businessId, p_pack_code: packCode, p_reason: reason, p_idempotency_key: idempotencyKey,
      });
      if (error) {
        const known = packGrantError(error.message);
        if (known) throw new k.InputError(known[0], known[1]);
        throw error;
      }
      return { businessId, ...(data as Row) };
    },
    // UI-06 part d: remove a member's two step sign in after the admin confirmed the identity check
    // (docs/ARCHITECTURE.md REQ-LC-19). The audit row is written FIRST; if it can't be, nothing is removed. Only that
    // person's verified authenticators are touched, and only their count is recorded. Never a platform admin's.
    member_mfa_reset: async () => {
      const businessId = k.requireId(fields.businessId);
      const memberId = k.requireId(fields.userId, "member");
      const reason = k.text(fields.reason, 301);
      const bad = reasonProblem(reason);
      if (bad) throw new k.InputError(bad);
      if (fields.identityChecked !== true) throw new k.InputError("Confirm you checked who is asking, as the identity check says");
      if (memberId === userId) throw new k.InputError("You can't reset your own two step sign in here", 403);
      const { data: member, error } = await admin.from("business_members").select("user_id, role, status")
        .eq("business_id", businessId).eq("user_id", memberId).maybeSingle();
      if (error) throw error;
      if (!member) throw new k.InputError("This person isn't a member of this business", 404);
      // An authenticator protects the person's sign in, not one membership: for someone who also belongs to another
      // business, a reset from this business would remove it there too. Refused (lane E default, owner can change).
      const { data: elsewhere, error: elsewhereError } = await admin.from("business_members").select("business_id")
        .eq("user_id", memberId).neq("business_id", businessId).in("status", ["active", "invited", "suspended"]).limit(1);
      if (elsewhereError) throw elsewhereError;
      if (elsewhere?.length) throw new k.InputError("This person also belongs to another business, and their two step sign in protects that one too, so it can't be reset from here.", 409);
      const { data: staff, error: staffError } = await admin.from("platform_admins").select("user_id").eq("user_id", memberId).maybeSingle();
      if (staffError) throw staffError;
      if (staff) throw new k.InputError("This person is a Zella Voice admin. Their two step sign in is reset through Users & access, not here.", 403);
      const { data: listed, error: listError } = await admin.auth.admin.mfa.listFactors({ userId: memberId });
      if (listError) throw listError;
      const verified = ((listed?.factors ?? []) as { id: string; status: string }[]).filter((f) => f.status === "verified");
      if (!verified.length) throw new k.InputError("This member has no two step sign in set up", 409);
      const { error: auditError } = await admin.from("audit_logs").insert({
        action: "member.mfa_reset", business_id: businessId, user_id: userId, entity_type: "business_member", entity_id: null,
        old_data: { user_id: memberId, verified_factors: verified.length },
        new_data: { user_id: memberId, reason, identity_checked: true },
      });
      if (auditError) {
        console.error("Two step reset audit failed; nothing removed", auditError);
        throw new k.InputError("The reset couldn't be recorded, so nothing was changed. Please try again.", 503);
      }
      let removed = 0;
      for (const f of verified) {
        const { error: deleteError } = await admin.auth.admin.mfa.deleteFactor({ id: f.id, userId: memberId });
        if (deleteError) {
          console.error("Two step factor removal failed", deleteError);
          throw new k.InputError(`Removed ${removed} of ${verified.length} authenticators; the rest could not be removed. Please try again.`, 502);
        }
        removed++;
      }
      return { businessId, userId: memberId, removed };
    },
    // UI-06 part c: deactivate or reactivate one member's access to this business, with a reason. The business always
    // keeps one active owner. Saved only from the status the page showed (expected) and only if nobody changed it
    // after the page read it (seenAt), in one locked database step (sql/zella_business_member_admin.sql), so two
    // admins can't each deactivate one of the last two owners.
    member_set_status: async () => {
      const businessId = k.requireId(fields.businessId);
      const memberId = k.requireId(fields.userId, "member");
      const next = k.text(fields.status, 20);
      const expected = k.text(fields.expected, 20);
      const seenAt = typeof fields.seenAt === "string" && !Number.isNaN(Date.parse(fields.seenAt)) ? new Date(fields.seenAt).toISOString() : null;
      const reason = k.text(fields.reason, 301);
      const bad = reasonProblem(reason);
      if (bad) throw new k.InputError(bad);
      if (!expected || !seenAt) throw new k.InputError("Reload the page and try again", 409);
      // the quick checks first, for a clear message; the database checks them again under its lock
      const { data: rows, error } = await admin.from("business_members").select("user_id, role, status").eq("business_id", businessId);
      if (error) throw error;
      const problem = statusProblem((rows ?? []) as Member[], memberId, next);
      if (problem) throw new k.InputError(problem.message, problem.status);
      const { data, error: rpcError } = await admin.rpc("zella_admin_member_set_status", {
        p_business_id: businessId, p_user_id: memberId, p_status: next, p_expected: expected, p_seen_at: seenAt,
        p_actor: userId, p_reason: reason,
      });
      if (rpcError) {
        const m = rpcError.message ?? "";
        if (/LAST_OWNER/.test(m)) throw new k.InputError("This is the business's only active owner, so they can't be deactivated", 409);
        // sql/zella_one_active_owner.sql (owner, 20 Dec 2026): a business has one active owner
        if (/ONE_OWNER_ONLY/.test(m)) throw new k.InputError("A business has one active owner. Ownership moves only by an ownership transfer. Nothing was changed.", 409);
        if (/STALE|UNCHANGED|NOT_SUSPENDED/.test(m)) throw new k.InputError("This member changed meanwhile. Reload the page to see them.", 409);
        if (/NOT_MEMBER|NOT_FOUND/.test(m)) throw new k.InputError("This person isn't a member of this business", 404);
        if (memberAdminMissing(m)) throw new k.InputError(MEMBER_ADMIN_MISSING, 503);
        throw rpcError;
      }
      const out = (data ?? {}) as Row;
      return { businessId, userId: memberId, role: out.role ?? null, before: out.before ?? expected, status: next, reason };
    },
    // #169 rebuild R7 (D-115): change one member's role (admin, manager, staff or viewer), with a reason, from the role
    // the page showed. The database checks the admin again, holds the business's members, refuses owners and writes
    // member.role_changed in the same transaction (sql/zella_admin_member_role.sql).
    member_set_role: async () => {
      const businessId = k.requireId(fields.businessId);
      const memberId = k.requireId(fields.userId, "member");
      const next = k.text(fields.role, 20);
      const expected = k.text(fields.expected, 20);
      // read past 300 UTF-16 units so a long reason in emoji isn't cut mid character; checked in characters below
      const reason = k.text(fields.reason, 1201);
      if (next === "owner") throw new k.InputError(...MEMBER_ROLE_ERRORS.OWNER_NOT_HERE);
      if (!(MEMBER_ROLES as readonly string[]).includes(next)) throw new k.InputError(...MEMBER_ROLE_ERRORS.BAD_ROLE);
      // and only they change an Admin's role, down included (owner, 5 Dec 2026); the database checks the real role again
      if (next === "admin" || expected === "admin") throw new k.InputError(...MEMBER_ROLE_ERRORS.ADMIN_OWNER_ONLY);
      // 10 to 300 characters as the database counts them (code points: an emoji is one, not two), CodeAnt nitpick
      const chars = [...reason].length;
      if (chars < 10 || chars > 300) throw new k.InputError(...MEMBER_ROLE_ERRORS.REASON_REQUIRED);
      if (!expected) throw new k.InputError(STALE_PAGE, 409);
      // only a real true counts as the second confirmation (SEC-18)
      if (isRoleRaise(expected, next) && fields.raiseChecked !== true) throw new k.InputError(RAISE_CHECK_NEEDED, 400);
      const { data, error } = await admin.rpc("zella_admin_member_set_role", {
        p_actor: userId, p_business: businessId, p_user: memberId, p_role: next, p_expected: expected, p_reason: reason,
      });
      if (error) {
        const m = error.message ?? "";
        const code = Object.keys(MEMBER_ROLE_ERRORS).find((c) => new RegExp(`(^|\\W)${c}(\\W|$)`).test(m));
        if (code) throw new k.InputError(...MEMBER_ROLE_ERRORS[code]);
        if (error.code === "PGRST202" || /zella_admin_member_set_role/.test(m)) throw new k.InputError(ROLE_CHANGE_MISSING, 503);
        throw error;
      }
      const out = (data ?? {}) as Row;
      return { businessId, userId: memberId, role: out.role ?? next, before: out.before ?? expected, status: out.status ?? null };
    },
    // #169 rebuild R8: invite a staff member, send it again or cancel it. The database checks the admin again, applies the
    // business app's limits and writes the audit row in the same transaction; nothing is emailed here (the page then
    // asks staff-invite, which sends only through the invitation emails switch, D-113, D-145).
    member_invite: async () => {
      const businessId = k.requireId(fields.businessId);
      // one character past the limit is kept, so a longer address is refused, never cut and saved as a different one
      const email = k.text(fields.email, 255);
      if (email.length > 254) throw new k.InputError(...STAFF_INVITE_ERRORS.BAD_EMAIL);
      const name = k.text(fields.name, 100);
      const role = k.text(fields.role, 20);
      const reason = k.text(fields.reason, 301);
      if (role === "owner") throw new k.InputError(...STAFF_INVITE_ERRORS.OWNER_NOT_HERE);
      // D-173: Zella Voice staff invite up to Manager only; only the business owner makes someone an Admin
      if (role === "admin") throw new k.InputError(...STAFF_INVITE_ERRORS.ADMIN_OWNER_ONLY);
      if (!(MEMBER_ROLES as readonly string[]).includes(role)) throw new k.InputError(...STAFF_INVITE_ERRORS.BAD_ROLE);
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) throw new k.InputError(...STAFF_INVITE_ERRORS.BAD_EMAIL);
      const bad = reasonProblem(reason);
      if (bad) throw new k.InputError(bad);
      const out = await staffInviteRpc("zella_admin_staff_invite", { p_actor: userId, p_business: businessId, p_email: email, p_name: name, p_role: role, p_reason: reason });
      return { businessId, invitationId: out.id ?? null, role: out.role ?? role, status: out.status ?? null, expiresAt: out.expires_at ?? null };
    },
    // Send again isn't an action here: staff-invite runs zella_admin_staff_invite_resend right before the email (D-199,
    // D-187 on the admin path), so the invitation is never reopened without the email it is for
    member_invite_cancel: async () => {
      const businessId = k.requireId(fields.businessId);
      const invitationId = k.requireId(fields.invitationId, "invitation");
      const reason = k.text(fields.reason, 301);
      const bad = reasonProblem(reason);
      if (bad) throw new k.InputError(bad);
      const out = await staffInviteRpc("zella_admin_staff_invite_cancel", { p_actor: userId, p_business: businessId, p_invitation: invitationId, p_reason: reason });
      return { businessId, invitationId, status: out.status ?? "revoked", before: out.before ?? null };
    },
    // BIZ-21: cancel the owner's open invitation. The link stops working (zella_accept_my_invitations only accepts an
    // open one) and the invited owner seat is removed, so inviting the same person again works.
    invitation_cancel: async () => {
      const businessId = k.requireId(fields.businessId);
      const reason = k.text(fields.reason, CANCEL_REASON.max + 1);
      if (reason.length < CANCEL_REASON.min) throw new k.InputError(`Give a reason of at least ${CANCEL_REASON.min} characters`);
      if (reason.length > CANCEL_REASON.max) throw new k.InputError(`Keep the reason under ${CANCEL_REASON.max} characters`);
      // the invitation the page showed: refused when a newer one exists or it is no longer open. The revoke and the
      // removal of its invited owner seat are one transaction (sql/zella_business_member_admin.sql): a failure
      // leaves both, so cancelling again finishes it.
      const invitationId = k.requireId(fields.invitationId, "invitation");
      const { data, error } = await admin.rpc("zella_admin_invitation_cancel", { p_business_id: businessId, p_invitation_id: invitationId });
      if (error) {
        const m = error.message ?? "";
        if (/ACCEPTED/.test(m)) throw new k.InputError("The owner has already accepted the invitation, so it can't be cancelled", 409);
        if (/STALE/.test(m)) throw new k.InputError("The invitation changed meanwhile. Reload the page to see it.", 409);
        if (/NOT_FOUND/.test(m)) throw new k.InputError("This business has no such owner invitation", 404);
        if (memberAdminMissing(m)) throw new k.InputError(MEMBER_ADMIN_MISSING, 503);
        throw error;
      }
      const out = (data ?? {}) as Row;
      return { businessId, invitationId, before: out.before ?? null, reason, seatRemoved: out.seat_removed === true, email: mask(out.email as string | null) };
    },
    // BIZ-22: the masked contact details for one response, with a reason recorded first.
    business_contacts_reveal: async () => {
      const businessId = k.requireId(fields.businessId);
      const reason = k.text(fields.reason, REVEAL_REASON.max + 1);
      if (reason.length < REVEAL_REASON.min) throw new k.InputError(`Give a reason of at least ${REVEAL_REASON.min} characters`);
      if (reason.length > REVEAL_REASON.max) throw new k.InputError(`Keep the reason under ${REVEAL_REASON.max} characters`);
      const { data: exists, error } = await admin.from("businesses").select("id").eq("id", businessId).maybeSingle();
      if (error) throw error;
      if (!exists) throw new k.InputError("Business not found", 404);
      const out = await revealContacts(admin, businessId, userId, reason);
      if (!out) throw new k.InputError("The reveal couldn't be recorded, so nothing was shown. Please try again.", 503);
      return out;
    },
    // BIZ-08: Small, Medium or Large (or not set), set by an admin and used by offers. Saved only if nobody changed it
    // since the page loaded it, so the audit's before value is the real one.
    business_size_save: async () => {
      const businessId = k.requireId(fields.businessId);
      const raw = fields.size === null || fields.size === "" ? null : k.text(fields.size, 20);
      if (raw !== null && !(BUSINESS_SIZES as readonly string[]).includes(raw)) throw new k.InputError("Choose Small, Medium, Large or Not set");
      const { data: current, error } = await admin.from("businesses").select("id, business_size").eq("id", businessId).maybeSingle();
      if (error) throw error;
      if (!current) throw new k.InputError("Business not found", 404);
      const before = (current.business_size as string | null) ?? null;
      // from the size the page showed: someone else's save in between is not overwritten from a stale page
      if ("expectedSize" in fields) {
        const expected = fields.expectedSize === null || fields.expectedSize === "" ? null : k.text(fields.expectedSize, 20);
        if (expected !== before) throw new k.InputError("The size was changed by someone else meanwhile. Reload the page and try again.", 409);
      }
      if (before === raw) return { businessId, size: raw, before, changed: false };
      const update = admin.from("businesses").update({ business_size: raw, updated_at: new Date().toISOString() }).eq("id", businessId);
      const { data: rows, error: updateError } = await (before === null ? update.is("business_size", null) : update.eq("business_size", before)).select("id");
      if (updateError) throw updateError;
      if (!rows?.length) throw new k.InputError("The size was changed by someone else meanwhile. Reload the page and try again.", 409);
      return { businessId, size: raw, before, changed: true };
    },
  };
  const audited: Record<string, (r: Row) => Audit | null> = {
    business_pack_grant: () => null,   // zella_admin_pack_grant records billing.pack_granted itself
    member_mfa_reset: () => null,   // recorded before anything was removed
    member_set_status: () => null,   // zella_admin_member_set_status writes member.suspended / member.reactivated itself
    member_set_role: () => null,   // zella_admin_member_set_role writes member.role_changed itself
    member_invite: () => null,   // zella_admin_staff_invite writes staff_invited itself
    member_invite_cancel: () => null,   // zella_admin_staff_invite_cancel writes invitation_revoked itself
    invitation_cancel: (r) => ({
      action: "invitation.revoked", business_id: r.businessId as string, entity_type: "business_invitation", entity_id: r.invitationId as string,
      old_data: { status: r.before ?? null }, new_data: { status: "revoked", reason: r.reason ?? null, seat_removed: r.seatRemoved ?? false, email: mask(r.email) },
    }),
    business_contacts_reveal: () => null,   // recorded before anything was read (revealContacts)
    business_size_save: (r) => r.changed
      ? { action: "business.size_changed", business_id: r.businessId as string, entity_type: "business", entity_id: r.businessId as string,
        old_data: { size: r.before ?? null }, new_data: { size: r.size ?? null } }
      : null,
  };
  return { handlers, audited };
}

const OWNER_ONLY = ["admins.manage", "roles.manage"];

// Everything the admin's role may do, worked out exactly as index.ts decides each action:
// - zella_owner: every permission;
// - super_admin: every permission except managing admins and roles;
// - a restricted role: only what the owner granted it in platform_role_permissions;
// - anything else: nothing.
// A failed lookup grants nothing (fails closed).
export async function adminPermissions(admin: SupabaseClient, role: string): Promise<Set<string>> {
  const catalog = PERMISSION_CATALOG.map(([p]) => p);
  if (role === "zella_owner") return new Set([...catalog, ...OWNER_ONLY]);
  if (role === "super_admin") return new Set(catalog);
  if (!RESTRICTED_ROLES.includes(role)) return new Set();
  const { data, error } = await admin.from("platform_role_permissions").select("permission").eq("role", role);
  if (error) {
    console.error("Permission lookup failed", error);
    return new Set();
  }
  return new Set(((data ?? []) as { permission: string }[]).map((r) => r.permission));
}

// Defaults taken for this page (owner can change; listed in the PR):
// - prices on the plan card only with billing.view (BIZ-11);
// - the activation report (go live checklist) only with businesses.manage, as the audit item reads it (BIZ-12);
// - each member's last sign in and two step status only with businesses.manage, until BIZ-22 is decided (UI-06).
export const PRICES_PERMISSION = "billing.view";
export const ACTIVATION_PERMISSION = "businesses.manage";
export const SIGN_IN_FACTS_PERMISSION = "businesses.manage";
// Every list on the page is capped, so one large business can't make the page slow.
export const DETAIL_LIMITS = { numbers: 20, alerts: 10, deliveries: 10, members: 100, deliveryDays: 7 };

type Reply = { data: unknown; error: { code?: string; message?: string } | null; count?: number | null };

// A read of a table or function that an environment may not have yet (a migration not applied): the page shows
// "not available" for that card instead of failing (PGRST202 missing function, PGRST205 or 42P01 missing table).
// Any other failure is logged and reported the same way, so one card never takes the whole page down.
export async function optional<T>(read: () => PromiseLike<Reply>, shape: (data: unknown, count: number | null) => T) {
  try {
    const r = await read();
    if (r.error) {
      if (!["PGRST202", "PGRST205", "42P01", "42883"].includes(r.error.code ?? "")) console.error("Business page read failed", r.error);
      return { available: false as const };
    }
    return { available: true as const, ...shape(r.data, r.count ?? null) };
  } catch (e) {
    console.error("Business page read failed", e);
    return { available: false as const };
  }
}

// The plan card: the latest plan version, without its prices for an admin who may not see billing.
export function planView(row: Row | null, canSeePrices: boolean) {
  if (!row) return null;
  return canSeePrices ? row : Object.fromEntries(Object.entries(row).filter(([k]) => !/price|amount|fee|cost|overage|estimate/i.test(k)));
}

// The current billing period (start <= now < end), or null when there is none or it has ended.
export function currentPeriod(rows: Row[], now: Date) {
  return rows.find((p) => new Date(String(p.period_start)) <= now && now < new Date(String(p.period_end))) ?? null;
}

// What is left of each allowance this period, from its balances (allowance_buckets for that period), counted the way
// zella_billing_balance counts it: the 5% reserve for appointment messages (kind "buffer") is kept apart.
export function usageSummary(buckets: Row[]) {
  const out: Record<string, { granted: number; used: number; remaining: number; reserve: number; reserveRemaining: number }> = {};
  for (const b of buckets) {
    const t = (out[String(b.resource)] ??= { granted: 0, used: 0, remaining: 0, reserve: 0, reserveRemaining: 0 });
    const granted = Number(b.granted) || 0, used = Number(b.used) || 0;
    if (b.kind === "buffer") {
      t.reserve += granted;
      t.reserveRemaining = Math.max(0, t.reserveRemaining + granted - used);
    } else {
      t.granted += granted;
      t.used += used;
      t.remaining = Math.max(0, t.granted - t.used);
    }
  }
  return out;
}

// Call routing as the Voice page's zella_admin_routing_get works it out, from the receptionist's escalation rules
// (that function refuses the server key, which has no admin behind it). routing_test checks both agree.
// The open alerts and their count: countExact says the database counted them; false means the count fell back to the
// rows sent, which stop at the read's limit, so the page says "10+" rather than a number it can't know.
export function alertsView(rows: Row[], count: number | null) {
  return { rows, count: count ?? rows.length, countExact: count !== null && count !== undefined };
}

export function routingFrom(rules: Row, extra: { timezone: string | null; hasAgent: boolean; hasHours: boolean | null; onCall: Row | null }) {
  const str = (v: unknown) => (typeof v === "string" && v !== "" ? v : null);
  const flag = (v: unknown) => (typeof v === "boolean" ? v : v === "true" ? true : v === "false" ? false : true);
  const transferTo = (rules.transfer_to ?? {}) as Row;
  return {
    has_agent: extra.hasAgent,
    timezone: extra.timezone,
    transfer_enabled: flag(rules.transfer_enabled),
    transfer_number: str(rules.transfer_number) ?? str(transferTo.phone),
    fallback_number: str(rules.fallback_number),
    transfer_route: str(rules.transfer_route) ?? "primary",
    transfer_open_hours_only: flag(rules.transfer_open_hours_only),
    on_call: extra.onCall ? { enabled: extra.onCall.enabled ?? null, scope: extra.onCall.scope ?? null } : null,
    has_hours: extra.hasHours,
  };
}

// The business's industry: its name, and its colors and picture where the server has industries.identity
// (sql/zella_industry_identity.sql). Without that column the name still loads and identity is null; any other failure
// is returned as the error, so the page refuses.
async function industryOf(admin: SupabaseClient, industryId: unknown) {
  const full = await admin.from("industries").select("id, name, identity").eq("id", industryId).maybeSingle();
  if (!missingColumn(full.error)) return full;
  const named = await admin.from("industries").select("id, name").eq("id", industryId).maybeSingle();
  return { ...named, data: named.data ? { ...named.data, identity: null } : null };
}

// The signed in accounts behind member and actor ids: email, last sign in, whether two step sign in is set up.
async function people(admin: SupabaseClient, ids: (string | null)[]) {
  const unique = [...new Set(ids.filter((id): id is string => Boolean(id)))].slice(0, DETAIL_LIMITS.members);
  // two_step is null when the account couldn't be read: unknown, never "off"
  const out: Record<string, { email: string | null; last_sign_in_at: string | null; two_step: boolean | null }> = {};
  await Promise.all(unique.map(async (id) => {
    const { data, error } = await admin.auth.admin.getUserById(id);
    if (error || !data?.user) { out[id] = { email: null, last_sign_in_at: null, two_step: null }; return; }
    const factors = ((data.user as { factors?: { status?: string }[] }).factors ?? []);
    out[id] = { email: data.user.email ?? null, last_sign_in_at: data.user.last_sign_in_at ?? null, two_step: factors.some((f) => f.status === "verified") };
  }));
  return out;
}

// the database functions for these actions (sql/zella_business_member_admin.sql) aren't applied yet
const memberAdminMissing = (m: string) => /zella_admin_member_set_status|zella_admin_invitation_cancel|PGRST202|does not exist/i.test(m);
const MEMBER_ADMIN_MISSING = "Nothing was changed. Managing team members here isn't switched on yet. Ask the Zella Voice team.";

// One business's page. `can` is the signed in admin's permission set (detail.ts adminPermissions): the activity list
// and who did each action are returned only with audit.view (BIZ-04); without it activity is [] and
// activityAllowed false, never null, so an older web app still renders. Caller numbers and connection accounts are
// masked (mask.ts, the zella_admin_mask rule; BIZ-22): revealing them is a separate, audited action.
export async function businessDetail(admin: SupabaseClient, businessId: string, can: Set<string>, deps: DetailDeps) {
  const setup = await deps.loadSetup(admin, businessId);
  const activityAllowed = can.has("audit.view");
  // one rule for everything on this page that is a support ticket's words: the ticket list's subjects and the activity's entries about a ticket
  // (ticket_words.ts). The answer says it once: ticketSubjectsShown
  const ticketWords = can.has(TICKET_WORDS_PERMISSION);
  if (deps.viewerId) await recordView(admin, deps.viewerId, businessId);
  const now = new Date();
  const since = new Date(now.getTime() - DETAIL_LIMITS.deliveryDays * 86400000).toISOString();

  const [
    industryResult, invitationsResult, membersResult, integrationsResult,
    _calls, callCountResult, logsResult, ticketsResult,
  ] = await Promise.all([
    industryOf(admin, setup.business.industry_id),
    admin.from("business_invitations")
      .select("id, email, owner_name, role, status, invited_at, accepted_at, expires_at, last_error, created_at")
      .eq("business_id", businessId)
      .order("created_at", { ascending: false }),
    admin.from("business_members")
      .select("user_id, role, status, created_at")
      .eq("business_id", businessId)
      .order("created_at", { ascending: true })
      .limit(DETAIL_LIMITS.members),
    admin.from("integrations")
      .select("id, provider, integration_type, status, account_email, error_message, last_synced_at, updated_at")
      .eq("business_id", businessId),
    // UI-10 part b, BIZ-22 part c: the Calls tab reads zella_admin_calls (masked, paged), so the page no longer reads
    // calls here at all. `calls` stays [] for one release because older web apps read data.calls.length.
    Promise.resolve({ data: [] as Row[], error: null }),
    admin.from("calls").select("id", { count: "exact", head: true }).eq("business_id", businessId),
    activityAllowed
      ? (seesPlanSnapshots(deps.viewerRole)   // plan save rows only for a Zella Voice owner (D-72)
        ? admin.from("audit_logs").select("id, action, user_id, entity_type, old_data, new_data, created_at")
        : admin.from("audit_logs").select("id, action, user_id, entity_type, old_data, new_data, created_at").neq("action", PLAN_SNAPSHOT_ACTION))
        .eq("business_id", businessId)
        .not("action", "in", `(${SUPPORT_ACCESS_ACTIONS.join(",")})`)
        .order("created_at", { ascending: false })
        .limit(30)
      : Promise.resolve({ data: [], error: null }),
    // a ticket's subject is the business's own words (an integration request's holds the first 80 characters of its note). Support
    // shows them only with support.manage, and so does this page (CodeAnt on #1021): without it the subject is never read
    admin.from("support_tickets")
      .select(ticketWords ? "id, subject, status, priority, category, created_at" : "id, status, priority, category, created_at")
      .eq("business_id", businessId)
      .order("created_at", { ascending: false })
      .limit(10),
  ]);

  const queryError = industryResult.error ?? invitationsResult.error ??
    membersResult.error ?? integrationsResult.error ??
    callCountResult.error ?? logsResult.error ?? ticketsResult.error;
  if (queryError) throw queryError;

  const members = membersResult.data ?? [];
  // an entry about a support ticket leaves out what the ticket says without it too (ticket_words.ts): the audit record is not changed, the entry
  // is marked ticket_words_hidden, and ticketSubjectsShown below says so for the page
  const logs = (logsResult.data ?? []).map((l) => ticketAuditFor(l, ticketWords));
  const userIds = [...members.map((m) => m.user_id), ...logs.map((l) => l.user_id)];

  const [who, profilesResult, extra] = await Promise.all([
    people(admin, userIds),
    members.length
      ? admin.from("profiles").select("id, first_name, last_name")
        .in("id", members.map((m) => m.user_id))
      : Promise.resolve({ data: [], error: null }),
    detailExtras(admin, businessId, setup, can, now, since, seesPlanSnapshots(deps.viewerRole)),
  ]);
  if (profilesResult.error) throw profilesResult.error;
  const signInFacts = can.has(SIGN_IN_FACTS_PERMISSION);

  const profileById = new Map((profilesResult.data ?? []).map((p) => [p.id, p]));

  return {
    ...setup,
    industryName: industryResult.data?.name ?? "Unassigned",
    // the industry's colors and picture for the page's hero (industries.identity; null on a server without it)
    industryIdentity: industryResult.data?.identity ?? null,
    // The owner's invitation first (it is the one the page acts on), then the newest.
    invitation: setup.invitation ? { ...setup.invitation, email: mask(setup.invitation.email), last_error: maskText(setup.invitation.last_error) } : null,
    invitations: [...(invitationsResult.data ?? [])].sort((a, b) =>
      Number((b.role ?? "owner") === "owner") - Number((a.role ?? "owner") === "owner")
    ).map((i) => ({ ...i, email: mask(i.email), last_error: maskText(i.last_error) })),
    contactsMasked: true,
    members: members.map((m) => {
      const profile = profileById.get(m.user_id);
      return {
        ...m,
        email: mask(who[m.user_id]?.email ?? null),
        name: [profile?.first_name, profile?.last_name].filter(Boolean).join(" ") || null,
        ...(signInFacts ? { last_sign_in_at: who[m.user_id]?.last_sign_in_at ?? null, two_step: who[m.user_id] ? who[m.user_id].two_step : null } : {}),
      };
    }),
    integrations: (integrationsResult.data ?? []).map((i) => ({
      ...i,
      account_email: mask(i.account_email),
      error_message: maskText(i.error_message),
    })),
    calls: [],
    callCount: callCountResult.count ?? 0,
    tickets: ticketsResult.data ?? [],
    ticketSubjectsShown: ticketWords,
    activityAllowed,
    activity: activityAllowed ? logs.map((l) => ({ ...l, actor: actorName(l, who[l.user_id]?.email) })) : [],
    supportAccess: activityAllowed ? await supportAccessList(admin, businessId) : [],
    permissions: [...can].sort(),
    signInFactsAllowed: signInFacts,
    ...extra,
  };
}

// Payload v2 (BIZ-11, BIZ-12 phase 1, UI-07, UI-08, COM-03, BIZ-30 part b): each card's data, read with the server key
// (auth.uid() is null, which takes each function's server branch). Every part is additive and reports
// {available:false} on its own when it can't be read. Nothing here calls zella_billing_overview or
// zella_billing_open_period, which can create a billing period: opening the page writes nothing.
// deno-lint-ignore no-explicit-any
// planSaves: the viewer is a Zella Voice owner (D-72); otherwise the Activity total leaves plan save rows out, as the list does
async function detailExtras(admin: SupabaseClient, businessId: string, setup: any, can: Set<string>, now: Date, since: string, planSaves: boolean) {
  const agentId = setup.receptionist?.agentId ?? null;
  const rules = (setup.receptionist?.escalationRules ?? {}) as Row;
  const [readiness, plan, periods, numbers, alerts, activation, lastTest, deliveryStatus, deliveries, notReadyCount, unknownCount, onCall, hours, activityCount, connections] =
    await Promise.all([
      optional(() => admin.rpc("zella_business_readiness", { p_business_id: businessId }), (d) => ({ report: d })),
      optional(() => admin.from("business_plans").select("*").eq("business_id", businessId).order("version", { ascending: false }).limit(1),
        (d) => ({ plan: planView(((d as Row[]) ?? [])[0] ?? null, can.has(PRICES_PERMISSION)), pricesShown: can.has(PRICES_PERMISSION) })),
      optional(() => admin.from("billing_periods").select("id, period_start, period_end, is_trial").eq("business_id", businessId)
        .order("period_start", { ascending: false }).limit(3), (d) => ({ rows: (d as Row[]) ?? [] })),
      optional(() => admin.from("business_phone_numbers").select("id, e164, label, status, created_at, location_id").eq("business_id", businessId)
        .order("created_at", { ascending: false }).limit(DETAIL_LIMITS.numbers), (d) => ({ rows: (d as Row[]) ?? [] })),
      optional(() => admin.from("platform_alerts").select("id, kind, severity, title, status, occurrences, last_seen_at", { count: "exact" })
        .eq("business_id", businessId).neq("status", "resolved").order("last_seen_at", { ascending: false }).limit(DETAIL_LIMITS.alerts),
        (d, count) => alertsView((d as Row[]) ?? [], count)),
      can.has(ACTIVATION_PERMISSION)
        ? optional(() => admin.rpc("zella_activation_report", { p_business_id: businessId }), (d) => ({ report: d }))
        : Promise.resolve({ available: false as const, notAllowed: true }),
      can.has(ACTIVATION_PERMISSION)
        ? optional(() => admin.from("activation_tests").select("ok, detail, created_at").eq("business_id", businessId)
          .order("created_at", { ascending: false }).limit(1), (d) => ({ test: ((d as Row[]) ?? [])[0] ?? null }))
        : Promise.resolve({ available: false as const }),
      optional(() => admin.rpc("zella_assistant_delivery_status", { p_business_id: businessId }), (d) => ({ status: d })),
      // no caller data: no provider call id, no numbers
      optional(() => admin.from("assistant_deliveries").select("id, outcome, problems, config_hash, created_at").eq("business_id", businessId)
        .order("created_at", { ascending: false }).limit(DETAIL_LIMITS.deliveries), (d) => ({ rows: (d as Row[]) ?? [] })),
      // counted by the database (every row in the window, not a capped list)
      optional(() => admin.from("assistant_deliveries").select("id", { count: "exact", head: true }).eq("business_id", businessId)
        .gte("created_at", since).eq("outcome", "not_ready"), (_d, count) => ({ count: count ?? 0 })),
      optional(() => admin.from("assistant_deliveries").select("id", { count: "exact", head: true }).eq("business_id", businessId)
        .gte("created_at", since).eq("outcome", "unknown_number"), (_d, count) => ({ count: count ?? 0 })),
      optional(() => admin.from("on_call_settings").select("enabled, scope").eq("business_id", businessId).limit(1),
        (d) => ({ row: ((d as Row[]) ?? [])[0] ?? null })),
      optional(() => admin.from("business_hours").select("weekday").eq("business_id", businessId).limit(1), (d) => ({ any: ((d as Row[]) ?? []).length > 0 })),
      can.has("audit.view")
        ? optional(() => (planSaves ? admin.from("audit_logs").select("id", { count: "exact", head: true })
          : admin.from("audit_logs").select("id", { count: "exact", head: true }).neq("action", PLAN_SNAPSHOT_ACTION))
          .eq("business_id", businessId).not("action", "in", `(${SUPPORT_ACCESS_ACTIONS.join(",")})`), (_d, count) => ({ count }))
        : Promise.resolve({ available: false as const }),
      // the one definition of connected, answering and live (lane C, sql/zella_connection_state.sql; COM-01):
      // zella_business_connections(p_business_ids uuid[]), one row per business. Unavailable until that file is applied.
      optional(() => admin.rpc("zella_business_connections", { p_business_ids: [businessId] }),
        (d) => ({ state: (Array.isArray(d) ? d[0] : null) ?? null })),
    ]);

  // the read is capped at the newest numbers; an active one older than those is read too, so the business's own number is
  // never missed (the setup panel would offer to buy another; CodeAnt on #832). Rows read past the cap say so (older), and
  // the list says it was capped, so the page counts them apart from the newest (CodeAnt on #837)
  const capped = numbers.available && numbers.rows.length >= DETAIL_LIMITS.numbers;
  const older = (rows: Row[]) => rows.map((r) => ({ ...r, older: true }));
  if (capped && numbers.available) {
    const active = await optional(() => admin.from("business_phone_numbers").select("id, e164, label, status, created_at, location_id")
      .eq("business_id", businessId).eq("status", "active").order("created_at", { ascending: false }).limit(DETAIL_LIMITS.numbers),
      (d) => ({ rows: (d as Row[]) ?? [] }));
    if (active.available) {
      const seen = new Set(numbers.rows.map((r) => r.id));
      numbers.rows = [...numbers.rows, ...older(active.rows.filter((r) => !seen.has(r.id)))];
    }
  }

  // each number says whether it is the main location's (the business's own number, CodeAnt on #829): a number of another
  // location is not. Without the main location read, every number counts as before.
  if (numbers.available && (capped || numbers.rows.some((r) => r.location_id))) {
    const main = await optional(() => admin.from("locations").select("id").eq("business_id", businessId).eq("is_main", true).maybeSingle(),
      (d) => ({ id: ((d as Row | null)?.id as string | undefined) ?? null }));
    const isMain = (r: Row) => !r.location_id || !main.available || !main.id || r.location_id === main.id;
    // whether the business has its own active number never depends on a cap (CodeAnt 4921443128): past the cap, the main
    // location's active number (no location, or the main one) is read on its own, one row each
    if (capped && !numbers.rows.some((r) => r.status === "active" && isMain(r))) {
      const cols = "id, e164, label, status, created_at, location_id";
      const own = await Promise.all([
        optional(() => admin.from("business_phone_numbers").select(cols).eq("business_id", businessId).eq("status", "active")
          .is("location_id", null).order("created_at", { ascending: false }).limit(1), (d) => ({ rows: (d as Row[]) ?? [] })),
        main.available && main.id
          ? optional(() => admin.from("business_phone_numbers").select(cols).eq("business_id", businessId).eq("status", "active")
            .eq("location_id", main.id).order("created_at", { ascending: false }).limit(1), (d) => ({ rows: (d as Row[]) ?? [] }))
          : Promise.resolve({ available: false as const }),
      ]);
      const seen = new Set(numbers.rows.map((r) => r.id));
      for (const o of own) if (o.available) numbers.rows = [...numbers.rows, ...older(o.rows.filter((r) => !seen.has(r.id)))];
    }
    numbers.rows = numbers.rows.map((r) => ({ ...r, main: isMain(r) }));
  } else if (numbers.available) {
    numbers.rows = numbers.rows.map((r) => ({ ...r, main: true }));
  }

  const period = periods.available ? currentPeriod(periods.rows, now) : null;
  const buckets = period
    ? await optional(() => admin.from("allowance_buckets").select("resource, kind, granted, used, expires_at").eq("period_id", period.id)
      .order("resource"), (d) => ({ rows: (d as Row[]) ?? [] }))
    : { available: periods.available, rows: [] as Row[] };
  const counts = notReadyCount.available && unknownCount.available ? { not_ready: notReadyCount.count, unknown_number: unknownCount.count } : null;

  return {
    readiness,
    plan,
    usage: !periods.available ? { available: false } : {
      available: buckets.available,
      period: period ? { from: period.period_start, to: period.period_end, trial: period.is_trial } : null,
      totals: usageSummary(buckets.available ? buckets.rows : []),
      balances: buckets.available ? buckets.rows : [],
    },
    numbers: numbers.available ? { ...numbers, capped } : numbers,
    alerts,
    // lastTestAvailable: false when the read failed, so the page says "not available" instead of "none yet"
    activation: { ...activation, lastTest: lastTest.available ? lastTest.test : null, lastTestAvailable: lastTest.available },
    routing: routingFrom(rules, {
      timezone: (setup.business?.timezone as string) ?? null, hasAgent: Boolean(agentId),
      hasHours: hours.available ? hours.any : null, onCall: onCall.available ? onCall.row : null,
    }),
    deliveries: {
      // statusAvailable: the status read itself answered; without it the page never says "no call served yet"
      status: deliveryStatus.available ? deliveryStatus.status : null,
      statusAvailable: deliveryStatus.available && deliveryStatus.status != null,
      available: deliveryStatus.available || deliveries.available,
      recent: deliveries.available ? deliveries.rows : [],
      lastDays: DETAIL_LIMITS.deliveryDays,
      counts,
    },
    activityCount: activityCount.available ? activityCount.count : null,
    connections,
    readAt: now.toISOString(),   // when this was read (server time); a member change is refused if made after it
  };
}

// One "business.viewed" row per admin and business in VIEW_DEDUPE_MINUTES. A failed write never blocks reading the page;
// it raises the same audit_write_failed alert as any other missed audit row.
async function recordView(admin: SupabaseClient, userId: string, businessId: string) {
  const since = new Date(Date.now() - VIEW_DEDUPE_MINUTES * 60000).toISOString();
  const { data: recent, error } = await admin.from("audit_logs").select("id").eq("action", "business.viewed")
    .eq("user_id", userId).eq("business_id", businessId).gte("created_at", since).limit(1);
  if (!error && recent?.length) return;
  const { error: insertError } = await admin.from("audit_logs").insert({
    action: "business.viewed", business_id: businessId, user_id: userId, entity_type: "business", entity_id: businessId,
    new_data: { dedupe_minutes: VIEW_DEDUPE_MINUTES },
  });
  if (insertError) {
    console.error("Support access record failed", insertError);
    await admin.rpc("zella_platform_alert", {
      p_kind: "audit_write_failed", p_title: "An admin action was not recorded in the audit log", p_detail: `business.viewed by admin ${userId}`,
      p_severity: "urgent", p_business_id: businessId, p_dedupe_key: "business.viewed", p_meta: { audit_action: "business.viewed" },
    });
  }
}

// Who opened this business or revealed its contacts, newest first (for audit.view holders).
async function supportAccessList(admin: SupabaseClient, businessId: string) {
  const { data, error } = await admin.from("audit_logs").select("id, action, user_id, new_data, created_at")
    .eq("business_id", businessId).in("action", SUPPORT_ACCESS_ACTIONS).order("created_at", { ascending: false }).limit(20);
  if (error) return null;   // unavailable: the page says so, never "nobody has opened it"
  const rows = (data ?? []) as Row[];
  const who = await people(admin, rows.map((r) => r.user_id as string | null));
  return rows.map((r) => ({ ...r, actor: who[r.user_id as string]?.email ?? null }));
}

// The contact details business_detail masks, for one response, after the reason is recorded. The audit row is written
// FIRST: if it can't be written, nothing is revealed (fails closed). Callers' numbers are never revealed (D-292: the
// admin dashboard never shows a customer's phone number).
export async function revealContacts(admin: SupabaseClient, businessId: string, userId: string, reason: string) {
  const [invitations, members, integrations] = await Promise.all([
    admin.from("business_invitations").select("id, email, last_error").eq("business_id", businessId),
    admin.from("business_members").select("user_id").eq("business_id", businessId).limit(DETAIL_LIMITS.members),
    admin.from("integrations").select("id, account_email, error_message").eq("business_id", businessId),
  ]);
  const failed = invitations.error ?? members.error ?? integrations.error;
  if (failed) throw failed;
  const fields = ["member_emails", "invitation_emails", "connection_accounts"];
  const { error: auditError } = await admin.from("audit_logs").insert({
    action: "support.contacts_revealed", business_id: businessId, user_id: userId, entity_type: "business", entity_id: businessId,
    new_data: { reason, fields, counts: { members: members.data?.length ?? 0, invitations: invitations.data?.length ?? 0, connections: integrations.data?.length ?? 0 } },
  });
  if (auditError) {
    console.error("Reveal audit failed; nothing revealed", auditError);
    return null;
  }
  const who = await people(admin, (members.data ?? []).map((m) => m.user_id));
  return {
    businessId,
    members: (members.data ?? []).map((m) => ({ user_id: m.user_id, email: who[m.user_id]?.email ?? null })),
    invitations: invitations.data ?? [],
    integrations: integrations.data ?? [],
  };
}
