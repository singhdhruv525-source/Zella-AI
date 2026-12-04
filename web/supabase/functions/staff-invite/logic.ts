// The decisions of staff-invite, separated from Supabase so they can be tested with fakes (logic_test.ts).
//
// Order: check the caller and the invitation, ask the invitation email live switch (zella_invite_email_gate; off sends
// nothing and records a dry run), send the email, then finish through the database
// (zella_staff_invite_finalize), which locks the invitation and changes it only if it is still open and the caller
// may still invite. A failure is recorded with zella_staff_invite_fail, which never reopens a closed invitation.
//
// Email ownership: a new person gets Supabase's invitation email; someone who already has an account gets a sign-in
// link at that address. Either way the invitation is accepted only from a session signed in through such a link
// (zella_accept_staff_invitations_v2 checks the session's sign-in method), never because the account signed in once.

export type Invitation = { id: string; business_id: string; email: string; owner_name: string | null; role: string; status: string; expires_at: string | null };
export type AuthUser = { id: string; email?: string | null; email_confirmed_at?: string | null; last_sign_in_at?: string | null; invited_at?: string | null };

export interface Deps {
  mfaSatisfied(): Promise<boolean>;                                          // the database's own rule, run as the caller
  getInvitation(id: string): Promise<Invitation | null>;
  callerRole(businessId: string, userId: string): Promise<string | null>;   // active membership role, or null
  businessOpen(businessId: string): Promise<boolean>;
  findUser(email: string): Promise<AuthUser | null>;
  isActiveMember(businessId: string, userId: string): Promise<boolean>;
  inviteNewUser(email: string, name: string | null): Promise<AuthUser>;      // Supabase invitation email (new or never-confirmed account)
  sendSignInLink(email: string): Promise<void>;                               // email link for an existing account
  finalize(invitationId: string, actorId: string, userId: string, existing: boolean): Promise<string>;
  fail(invitationId: string, error: string): Promise<string>;
  rateLimit(key: string, max: number, windowSeconds: number): Promise<boolean>;  // the shared database counter (zella_rate_limit)
  // the invitation email live switch (zella_invite_email_gate): off records the dry run in the database and answers
  // live false; a missing function throws with code NOT_INSTALLED
  // live: the switch is on; claim: this send's claim on the invitation (2 minutes); busy: another send holds it
  emailGate(invitationId: string, actorId: string): Promise<{ live: boolean; claim?: string | null; busy?: boolean }>;
  releaseSend(invitationId: string, claim: string): Promise<boolean>;
  now(): Date;
}

export type Result = { status: number; body: Record<string, unknown> };
// Invitation emails come from the Zella Voice sender, so they are capped here too (security audit 18 Nov 2026, M10):
// one email per invitation a minute and 5 an hour, and 30 an hour per business. A counter that can't be checked refuses.
export const SEND_LIMITS = [["invitation", 1, 60], ["invitation", 5, 3600], ["business", 30, 3600]] as const;
const err = (status: number, error: string, code?: string): Result => ({ status, body: code ? { error, code } : { error } });
// A refusal after the email went out: emailSent says it was sent, apart from whether the invitation was updated, so a
// caller never reports a sent email as not sent (BIZ-5). Refusals before or during the send carry no emailSent.
const afterEmail = (r: Result, existingAccount: boolean): Result => ({ ...r, body: { ...r.body, emailSent: true, existingAccount } });

const FINALIZE_MESSAGES: Record<string, [number, string]> = {
  CLOSED: [409, "This invitation was cancelled or accepted meanwhile, so it wasn't changed."],
  EXPIRED: [409, "This invitation has expired. Choose Send again."],
  NOT_ALLOWED: [403, "You don't have permission to do that in this workspace."],
  BUSINESS_CLOSED: [409, "This workspace is closed."],
  EMAIL_MISMATCH: [409, "The account for this email address changed meanwhile. Please try again."],
  ALREADY_MEMBER: [409, "That person is already on your team."],
  NOT_FOUND: [404, "Invitation not found"],
  // the switch went off while this email was being sent: it may have gone out, but it isn't marked sent
  SEND_IN_PROGRESS: [409, "This invitation is being sent right now. Wait a minute, then check its status."],
  SWITCH_OFF: [409, "Invitation emails were switched off while this one was being sent, so it wasn't marked as sent. Check the invitation before sending it again."],
};

// mode "member": a business owner or admin in the business app (this function's own endpoint).
// mode "platform_admin": a Zella Voice admin from the admin's business page (owner-provision-business member_invite).
// The caller isn't a member there; deps.finalize is zella_admin_staff_invite_finalize, server only, naming the caller it
// acts for (checked again by id in the database, after this function checked the caller's two step sign in). Every
// other check below applies to both.
export type InviteMode = "member" | "platform_admin";

export async function sendInvitation(deps: Deps, callerId: string, invitationId: string, mode: InviteMode = "member"): Promise<Result> {
  // Two-step sign-in comes first: everything after this runs with the service role, which the database's MFA rules
  // do not cover. An error checking it refuses (fails closed).
  let mfaOk = false;
  try { mfaOk = await deps.mfaSatisfied(); } catch { mfaOk = false; }
  if (!mfaOk) return err(403, "Finish two step sign in first, then try again.", "MFA_REQUIRED");

  const invitation = await deps.getInvitation(invitationId);
  if (!invitation) return err(404, "Invitation not found");

  // The caller must run this business, checked here and never taken from the request (and again when finishing).
  if (mode === "member") {
    const role = await deps.callerRole(invitation.business_id, callerId);
    if (!role || !["owner", "admin"].includes(role)) return err(403, "You don't have permission to do that in this workspace.");
    if (invitation.role === "admin" && role !== "owner") return err(403, "Only the owner can invite an admin.");
  }
  if (invitation.role === "owner") return err(403, "Owner invitations are sent by the Zella Voice team.");
  if (!["pending", "sent", "failed"].includes(invitation.status)) return err(409, "This invitation is already closed.");
  if (invitation.expires_at && new Date(invitation.expires_at) <= deps.now()) return err(409, "This invitation has expired. Choose Send again.");
  if (!(await deps.businessOpen(invitation.business_id))) return err(409, "This workspace is closed.");

  // The invitation email live switch (NN-3, ARC-8), asked only once every check above passed. Off: nothing is sent,
  // the invitation is left as it was and the database records the dry run. A switch that can't be read sends nothing.
  let gate: { live: boolean; claim?: string | null; busy?: boolean };
  try {
    gate = await deps.emailGate(invitation.id, callerId);
  } catch (e) {
    return (e as { code?: string })?.code === "NOT_INSTALLED"
      ? err(503, "This needs the latest Zella Voice update. The invitation is saved and no email was sent.", "NOT_INSTALLED")
      : err(503, "Invitation emails couldn't be checked, so no email was sent. The invitation is saved. Try again later.", "EMAIL_SWITCH_UNAVAILABLE");
  }
  if (gate?.live !== true) return { status: 200, body: { sent: false, reason: "switch_off" } };
  // the send claim (owner decision 4 Dec 2026): another send of this invitation is in flight, so this one sends nothing
  if (gate.busy === true || !gate.claim) {
    return err(409, "This invitation is being sent right now. Wait a minute, then check its status before sending it again.", "SEND_IN_PROGRESS");
  }
  const claim = gate.claim;
  const send = async (): Promise<Result> => {
    for (const [scope, max, seconds] of SEND_LIMITS) {
      const key = `invite-email:${scope}:${scope === "invitation" ? invitation.id : invitation.business_id}:${seconds}`;
      let allowed = false;
      try { allowed = await deps.rateLimit(key, max, seconds); } catch { allowed = false; }
      // nothing is sent and nothing is changed: a resend that sent nothing can be tried again (zella_resend_invitation
      // waits 10 minutes only after an email went out)
      if (!allowed) {
        return err(429, scope === "invitation" && seconds === 60 ? "This invitation was just sent. Wait a minute before sending it again." : "Too many invitation emails were sent from this workspace. Try again later.", "TOO_MANY_INVITES");
      }
    }

    const email = String(invitation.email).trim().toLowerCase();
    let target: AuthUser | null;
    let existingAccount = false;
    try {
      target = await deps.findUser(email);
      if (target && (await deps.isActiveMember(invitation.business_id, target.id))) return err(409, "That person is already on your team.");
      // An account that was only ever invited (never confirmed, never signed in) gets the invitation email again.
      // Any other existing account gets a sign-in link: having signed in before proves nothing about the address.
      const onlyInvited = Boolean(target && !target.email_confirmed_at && !target.last_sign_in_at);
      if (!target || onlyInvited) {
        target = await deps.inviteNewUser(email, invitation.owner_name);
      } else {
        existingAccount = true;
        await deps.sendSignInLink(email);
      }
    } catch (e) {
      const message = e instanceof Error ? e.message : String(e);
      try { await deps.fail(invitation.id, message); } catch { /* still return the email failure */ }
      return err(502, /rate limit|security purposes|too many/i.test(message)
        ? "Too many emails were sent in a short time. Wait a minute and try again."
        : "The invitation email could not be sent. Please try again.");
    }

    let outcome: string;
    try {
      outcome = await deps.finalize(invitation.id, callerId, target.id, existingAccount);
    } catch (e) {
      // the email went out but the invitation couldn't be marked; recording "failed" is safe (it never reopens)
      await deps.fail(invitation.id, "finalize: " + (e instanceof Error ? e.message : String(e))).catch(() => "");
      return afterEmail(err(500, "The email was sent but the invitation couldn't be updated. Reload and check the invitation."), existingAccount);
    }
    if (outcome !== "sent") {
      const [status, message] = FINALIZE_MESSAGES[outcome] ?? [409, "The invitation could not be updated. Reload and try again."];
      return afterEmail(err(status, message, outcome), existingAccount);
    }
    return { status: 200, body: { sent: true, existingAccount } };
  };
  try {
    return await send();
  } finally {
    // always end this send's claim; one that can't be released lapses by itself after 2 minutes
    try { await deps.releaseSend(invitation.id, claim); } catch { /* lapses */ }
  }
}
