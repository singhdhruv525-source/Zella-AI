// "Manage after setup" on the admin's business page: numbers and plan limits, users, plan and billing state, closed days
// (docs/admin/MANAGE_BACKEND.md has each action's request, answer and refusal codes).
//
// Every action runs after index.ts has checked the caller's sign-in, platform role, two step sign in and the permission
// in MANAGE_PERMISSIONS. Then it runs as the admin themselves (the caller's own client, never the server key): the
// database checks the permission and two step sign in again, decides, and writes the audit row in its own transaction
// (sql/zella_admin_numbers.sql, zella_admin_members.sql, zella_admin_billing_state.sql, zella_admin_closures.sql).
// This module only checks the shape of the request and puts the database's codes into words (ARC-3, BE-1).
// When a function isn't in the database yet, reads answer { available: false } and changes NOT_INSTALLED; nothing falls
// back to an older direct write (number_assign used to update business_phone_numbers itself: audit risk #1).

import type { SupabaseClient } from "@supabase/supabase-js";

type Json = Record<string, unknown>;

export type ManageKit = {
  text: (v: unknown, max?: number) => string;
  requireId: (v: unknown, label?: string) => string;
  InputError: new (message: string, status?: number) => Error;
};

// The staff-invite path (staff-invite/logic.ts sendInvitation in platform_admin mode), wired by index.ts.
export type ManageOptions = {
  sendInvitation: (invitationId: string) => Promise<{ status: number; body: Json }>;
  appUrlReady: boolean;
};

export const MANAGE_PERMISSIONS: Record<string, string> = {
  business_limits: "businesses.view",
  number_assign: "telephony.manage",   // replaces the direct write in settings.ts (audit risk #1)
  member_role_set: "businesses.manage",
  member_invite: "businesses.manage",
  member_invite_resend: "businesses.manage",
  member_invite_cancel: "businesses.manage",
  billing_state: "billing.view",
  plan_change_start: "billing.manage",
  plan_version_stripe: "billing.manage",   // and a Zella Voice owner (the database checks)
  closures_list: "businesses.view",
  closure_add: "businesses.manage",
  closure_remove: "businesses.manage",
};

export const MANAGE_ROLES = ["owner", "admin", "manager", "staff", "viewer"] as const;
export const INVITE_ROLES = ["admin", "manager", "staff", "viewer"] as const;

// The database's refusals (DB-12): [words, HTTP status]. The code goes back too (response field `code`).
export const MANAGE_ERRORS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role doesn't allow this. Nothing was changed.", 403],
  MFA_REQUIRED: ["Enter the code from your authenticator app to continue. Nothing was changed.", 403],
  NOT_FOUND: ["That is no longer there. Reload the page. Nothing was changed.", 404],
  BUSINESS_CLOSED: ["This business has been cancelled, so it can't be changed. Nothing was changed.", 409],
  REASON_REQUIRED: ["Say why, in 5 to 300 characters, so the activity log shows the business's request. Nothing was changed.", 400],
  REASON_TOO_LONG: ["Keep each reason to 300 characters. Nothing was changed.", 400],
  // numbers
  INVALID_NUMBER: ["Enter the number with its country code, like +15551234567. Nothing was changed.", 400],
  ALREADY_ASSIGNED: ["This business already has that number. Nothing was changed.", 409],
  EXPECTED_OWNER_REQUIRED: ["Moving a number needs the business it belongs to now. Reload the page and try again. Nothing was changed.", 409],
  SEND_IN_PROGRESS: ["This invitation is being sent right now. Wait a minute, then check its status. Nothing was changed.", 409],
  TRANSFER_REASON_REQUIRED: ["That number belongs to another business. Moving it sends that business's calls here, so give a transfer reason of at least 10 characters. Nothing was changed.", 409],
  PHONE_NUMBER_LIMIT_REACHED: ["This business's plan has no room for another number. Nothing was changed.", 409],
  NUMBER_RELEASE_OPEN: ["This number has an open release order, so it can't be given to a business. Nothing was changed.", 409],
  NUMBER_IN_USE: ["Another number already uses that number or provider number id. Nothing was changed.", 409],
  // users
  INVALID_ROLE: ["Choose owner, admin, manager, staff or viewer. Nothing was changed.", 400],
  NOT_ACTIVE: ["This person isn't active on the team. Reactivate them first. Nothing was changed.", 409],
  STALE: ["Someone changed this while you had it open. Reload to see the latest. Nothing was changed.", 409],
  NO_CHANGE: ["That is already the current value. Nothing was changed.", 409],
  OWNER_CHANGE_NOT_ALLOWED: ["Only a Zella Voice owner can make or remove a business owner. Nothing was changed.", 403],
  LAST_OWNER: ["The business must keep at least one active owner. Make someone else owner first. Nothing was changed.", 409],
  OWNER_INVITE_NOT_HERE: ["Owners are invited with the owner invitation, not here. Nothing was changed.", 400],
  BAD_EMAIL: ["Enter a valid email address. Nothing was changed.", 400],
  ALREADY_A_MEMBER: ["That person is already on this business's team. Nothing was changed.", 409],
  ALREADY_INVITED: ["That email already has an open invitation for this business. Nothing was changed.", 409],
  TOO_MANY_INVITES: ["Too many invitations were sent for this business. Try again later. Nothing was changed.", 429],
  TEAM_LIMIT_REACHED: ["This business's plan has no seat for another person. Nothing was changed.", 409],
  CLOSED: ["This invitation is already accepted or canceled. Reload the page. Nothing was changed.", 409],
  RESEND_TOO_SOON: ["This invitation was emailed a few minutes ago. Wait 10 minutes before sending it again. Nothing was changed.", 409],
  // plan and billing
  KEY_REQUIRED: ["Close the dialog and try again. Nothing was changed.", 400],
  KEY_REUSED: ["This request was already used for another change. Close the dialog and try again. Nothing was changed.", 409],
  NO_ACTIVE_SUBSCRIPTION: ["This business has no active Stripe subscription, so its plan can't be changed through Stripe. Nothing was changed.", 409],
  INVALID_INPUT: ["Choose a different plan version from this business's saved versions. Nothing was changed.", 400],
  INTERVAL_CHANGE_NOT_BUILT: ["Changing between monthly and yearly isn't available yet. Nothing was changed.", 409],
  SAME_PRICE: ["The new version has the same price, so there is nothing to change at Stripe. Nothing was changed.", 409],
  DOWNGRADE_SCHEDULED: ["A downgrade is already scheduled. Cancel it first or wait until it takes effect. Nothing was changed.", 409],
  NO_STRIPE_PRODUCT: ["This business has no Stripe product yet. Nothing was changed.", 409],
  NOT_STRIPE_MANAGED: ["This business doesn't pay through Stripe. Save a new version in Plan and pricing instead. Nothing was changed.", 409],
  INVALID_PLAN: ["These plan values aren't valid. Check the price and allowances. Nothing was changed.", 400],
  IDEMPOTENCY_CONFLICT: ["A different request was already queued for this change. Reload the page. Nothing was changed.", 409],
  // closed days
  BAD_DATES: ["Check the dates: the last day can't be before the first, and they can be at most a year apart. Nothing was changed.", 400],
  IN_THE_PAST: ["That day has already passed in the business's time zone. Nothing was changed.", 400],
  BAD_HOURS: ["Special hours need an opening and a closing time, closing after opening. Nothing was changed.", 400],
  OVERLAPS: ["These days overlap a closed day this business already has. Remove or change that one first. Nothing was changed.", 409],
  BAD_TIMEZONE: ["This business's time zone isn't valid. Fix it in About and hours first. Nothing was changed.", 409],
};
const NOT_INSTALLED = "This needs the latest Zella Voice database update. Nothing was changed.";
const APP_URL_MISSING = "The app address (ZELLA_APP_URL) isn't set, so the invitation link wouldn't open. Nothing was changed.";

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;

// What the staff-invite sender answered, said as it is. Delivery and finalization are told apart: an email that went
// out stays sent even when the invitation couldn't be updated afterwards (finalized: false, with the reason).
function emailOutcome(sent: { status: number; body: Json }): Json {
  const failure = { status: sent.status, error: String(sent.body.error ?? "The invitation email could not be sent."), code: typeof sent.body.code === "string" ? sent.body.code : null };
  return sent.status === 200 && sent.body.sent === false && sent.body.reason === "switch_off"
    ? { sent: false, reason: "switch_off" }   // invitation emails are switched off: saved, nothing sent (NN-3)
    : sent.status === 200 && sent.body.sent === true
    ? { sent: true, existingAccount: Boolean(sent.body.existingAccount) }
    : sent.body.emailSent === true
      ? { sent: true, existingAccount: Boolean(sent.body.existingAccount), finalized: false, ...failure }
      : { sent: false, ...failure };
}

export function manageHandlers(fields: Json, kit: ManageKit, caller: SupabaseClient | undefined, opts: ManageOptions) {
  const { text, requireId, InputError } = kit;

  const refusal = (error: { message?: string; code?: string }) => {
    const code = Object.keys(MANAGE_ERRORS).find((c) => new RegExp(`\\b${c}\\b`).test(error.message ?? ""));
    if (!code) return error;
    return Object.assign(new InputError(MANAGE_ERRORS[code][0], MANAGE_ERRORS[code][1]), { code });
  };
  const notInstalled = () => Object.assign(new InputError(NOT_INSTALLED, 503), { code: "NOT_INSTALLED" });
  const need = () => {
    if (!caller) throw new InputError("Not available", 500);
    return caller;
  };
  // optional text: a string trimmed to max, or null when empty or missing; anything else is refused
  const optional = (v: unknown, label: string, max = 300): string | null => {
    if (v === undefined || v === null) return null;
    if (typeof v !== "string") throw new InputError(`The ${label} must be text`);
    return v.trim().slice(0, max) || null;
  };
  // the reason whole, trimmed: the database checks its length (5 to 300, or 500 for a plan change) and refuses one that
  // is too long, so it is never silently cut here (PR #169 review)
  // optional text kept whole: trimmed, null when empty; the database checks its length (REASON_TOO_LONG), so it is
  // never cut here (PR #169 review)
  const whole = (v: unknown, label: string): string | null => {
    if (v === undefined || v === null) return null;
    if (typeof v !== "string") throw new InputError(`The ${label} must be text`);
    return v.trim() || null;
  };
  // the email for an invitation already saved: a sender that throws (for example, the invitation couldn't be read) is
  // said as saved, email not sent, never as a failed invitation, so a retry uses Send again (no details are passed on)
  const send = async (id: string) => {
    try {
      return emailOutcome(await opts.sendInvitation(id));
    } catch {
      return { sent: false, status: 502, error: "The invitation is saved, but its email couldn't be sent. Use Send again to try again.", code: "EMAIL_SEND_FAILED" };
    }
  };
  const reason = (v: unknown) => {
    if (v === undefined || v === null) return "";
    if (typeof v !== "string") throw new InputError("The reason must be text");
    return v.trim();
  };
  const read = async (fn: string, args: Json) => {
    const { data, error } = await need().rpc(fn, args);
    if (error?.code === "PGRST202") return { available: false };
    if (error) throw refusal(error);
    return { available: true, ...(data as Json) };
  };
  const change = async (fn: string, args: Json) => {
    const { data, error } = await need().rpc(fn, args);
    if (error?.code === "PGRST202") throw notInstalled();
    if (error) throw refusal(error);
    return data;
  };

  // plain functions; each is run as a promise below, so a refused input rejects like a database refusal
  const actions: Record<string, () => unknown> = {
    business_limits: () => read("zella_admin_business_limits", { p_business_id: requireId(fields.businessId) }),

    number_assign: () => {
      const businessId = requireId(fields.businessId);
      const e164 = text(fields.e164, 30);
      if (!e164) throw new InputError("Enter the number with its country code, like +15551234567");
      const id = fields.id === undefined || fields.id === null || fields.id === "" ? null : requireId(fields.id, "number");
      return change("zella_admin_number_assign", {
        p_business_id: businessId, p_e164: e164, p_vapi_id: optional(fields.vapiPhoneNumberId, "provider number id", 100),
        p_label: optional(fields.label, "label", 60), p_number_id: id, p_reason: whole(fields.reason, "reason"),
        p_transfer_reason: whole(fields.transferReason, "transfer reason"),
        // the business the page showed as the number's current owner: the database refuses a transfer without it, or
        // STALE when the number moved meanwhile (owner decision 4 Dec 2026)
        p_expected_business: fields.expectedBusinessId === undefined || fields.expectedBusinessId === null || fields.expectedBusinessId === ""
          ? null : requireId(fields.expectedBusinessId, "current business"),
      });
    },

    member_role_set: () => {
      const businessId = requireId(fields.businessId);
      const userId = requireId(fields.userId, "person");
      const role = text(fields.role, 20), expected = text(fields.expectedRole, 20);
      if (!(MANAGE_ROLES as readonly string[]).includes(role)) throw new InputError("Choose owner, admin, manager, staff or viewer");
      if (!(MANAGE_ROLES as readonly string[]).includes(expected)) throw new InputError("Reload the page and try again");
      return change("zella_admin_member_set_role", { p_business_id: businessId, p_user_id: userId, p_role: role, p_expected_role: expected, p_reason: reason(fields.reason) });
    },

    member_invite: async () => {
      const businessId = requireId(fields.businessId);
      const email = text(fields.email, 254), role = text(fields.role, 20);
      if (!email) throw new InputError("Enter the person's email address");
      if (!(INVITE_ROLES as readonly string[]).includes(role)) throw new InputError("Choose admin, manager, staff or viewer");
      if (!opts.appUrlReady) throw Object.assign(new InputError(APP_URL_MISSING, 503), { code: "APP_URL_MISSING" });
      const invitation = await change("zella_admin_staff_invite", {
        p_business_id: businessId, p_email: email, p_name: optional(fields.name, "name", 100), p_role: role, p_reason: reason(fields.reason),
      }) as Json;
      // The invitation exists from here. The email goes through the one staff-invite path; its outcome is said as it is.
      return { invitation, email: await send(String(invitation.id)) };
    },

    // Reopen a staff invitation, then send it the same way (the email switch decides; off sends nothing, NN-3).
    member_invite_resend: async () => {
      const businessId = requireId(fields.businessId), invitationId = requireId(fields.invitationId, "invitation");
      if (!opts.appUrlReady) throw Object.assign(new InputError(APP_URL_MISSING, 503), { code: "APP_URL_MISSING" });
      const invitation = await change("zella_admin_staff_invite_resend", { p_business_id: businessId, p_invitation_id: invitationId, p_reason: reason(fields.reason) }) as Json;
      return { invitation, email: await send(String(invitation.id)) };
    },

    // Revoke a staff invitation: its link stops working. Nothing is emailed.
    member_invite_cancel: () => change("zella_admin_staff_invite_cancel", {
      p_business_id: requireId(fields.businessId), p_invitation_id: requireId(fields.invitationId, "invitation"), p_reason: reason(fields.reason),
    }),

    billing_state: () => read("zella_admin_billing_state", { p_business_id: requireId(fields.businessId) }),

    plan_change_start: () => change("zella_admin_plan_change_request", {
      p_business_id: requireId(fields.businessId), p_plan_id: requireId(fields.planId, "plan version"),
      p_reason: reason(fields.reason), p_key: requireId(fields.key, "request key"),
    }),

    // A new version for a business paying through Stripe (owner decision 4 Dec 2026): only price and allowance changes,
    // whole numbers; the database builds the version from the one in effect, creates its Stripe Price first (a dry run
    // while payments are off) and saves it as a draft for Change plan (sql/zella_stripe_plan_version.sql).
    plan_version_stripe: () => {
      const businessId = requireId(fields.businessId);
      const c = fields.changes;
      const allowed = ["price_cents", "minutes", "texts", "emails", "team_seats", "phone_numbers", "locations"];
      if (!c || typeof c !== "object" || Array.isArray(c) || Object.keys(c).length === 0) throw new InputError("Say what changes: the price or an allowance");
      for (const [k, v] of Object.entries(c as Json)) {
        if (!allowed.includes(k)) throw new InputError("Only the price and the allowances can change here");
        if (typeof v !== "number" || !Number.isInteger(v) || v < 0) throw new InputError("Each value is a whole number");
      }
      return change("zella_admin_plan_version_stripe", {
        p_business_id: businessId, p_changes: c, p_reason: reason(fields.reason), p_key: requireId(fields.key, "request key"),
      });
    },

    closures_list: () => {
      const page = Math.floor(Number(fields.page));
      return read("zella_admin_closures", { p_business_id: requireId(fields.businessId), p_page: Number.isFinite(page) && page > 0 ? Math.min(page, 10_000) : 0 });
    },

    closure_add: () => {
      const businessId = requireId(fields.businessId);
      const startsOn = text(fields.startsOn, 10);
      const endsOn = optional(fields.endsOn, "last day", 10) ?? startsOn;
      if (!DATE_RE.test(startsOn) || !DATE_RE.test(endsOn)) throw new InputError("Enter the days as dates");
      const opens = optional(fields.opens, "opening time", 5), closes = optional(fields.closes, "closing time", 5);
      for (const t of [opens, closes]) if (t !== null && !TIME_RE.test(t)) throw new InputError("Enter times like 09:30");
      return change("zella_admin_closure_add", {
        p_business_id: businessId, p_starts_on: startsOn, p_ends_on: endsOn, p_label: optional(fields.label, "label", 80),
        p_opens: opens, p_closes: closes, p_reason: reason(fields.reason),
      });
    },

    closure_remove: () => change("zella_admin_closure_remove", {
      p_business_id: requireId(fields.businessId), p_closure_id: requireId(fields.closureId, "closed day"), p_reason: reason(fields.reason),
    }),
  };

  const handlers: Record<string, () => Promise<unknown>> = Object.fromEntries(
    Object.entries(actions).map(([name, run]) => [name, () => Promise.resolve().then(run)]));

  // Each database function writes its own audit row in the same transaction as the change (DB-13); none here.
  const audited: Record<string, (r: Json) => Json | null> = Object.fromEntries(Object.keys(MANAGE_PERMISSIONS).map((a) => [a, () => null]));
  return { handlers, audited };
}
