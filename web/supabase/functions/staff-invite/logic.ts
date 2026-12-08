// The decisions of staff-invite, separated from Supabase so they can be tested with fakes (logic_test.ts).
//
// Order: check the caller and the invitation, send the email, then finish through the database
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
  // #169 rebuild R6 (D-113): the live switch auth_invite_emails_live, asked through zella_invite_email_gate, which records
  // a dry run on the invitation's business while it is off
  emailGate(invitationId: string, actorId: string): Promise<{ live: boolean }>;
  // ZELLA_APP_URL is set: the email's link needs it, so it is checked only once an email would go out (CodeAnt on #704)
  appUrlSet(): boolean;
  // D-199: Send again's server step (zella_resend's checks, limits and re-dating, server only): ok or a stable code
  resendStep(invitationId: string, actorId: string, limits: readonly (readonly [string, number, number])[]): Promise<string>;
  now(): Date;
}

export type Result = { status: number; body: Record<string, unknown> };
// Invitation emails come from the Zella Voice sender, so they are capped here too (security audit 18 Nov 2026, M10):
// one email per invitation a minute and 5 an hour, and 30 an hour per business. A counter that can't be checked refuses.
export const APP_URL_MISSING = "The app address (ZELLA_APP_URL) is not set, so the invitation link would not open. Ask the Zella Voice team.";
export const SEND_LIMITS = [["invitation", 1, 60], ["invitation", 5, 3600], ["business", 30, 3600]] as const;
const err = (status: number, error: string, code?: string): Result => ({ status, body: code ? { error, code } : { error } });

const FINALIZE_MESSAGES: Record<string, [number, string]> = {
  CLOSED: [409, "This invitation was cancelled or accepted meanwhile, so it wasn't changed."],
  EXPIRED: [409, "This invitation has expired. Choose Send again."],
  NOT_ALLOWED: [403, "You don't have permission to do that in this workspace."],
  BUSINESS_CLOSED: [409, "This workspace is closed."],
  EMAIL_MISMATCH: [409, "The account for this email address changed meanwhile. Please try again."],
  ALREADY_MEMBER: [409, "That person is already on your team."],
  NOT_FOUND: [404, "Invitation not found"],
};

// a lookup or the email failed: recorded through the conditional fail, and said plainly
async function sendFailed(deps: Deps, invitationId: string, e: unknown): Promise<Result> {
  const message = e instanceof Error ? e.message : String(e);
  try { await deps.fail(invitationId, message); } catch { /* still return the email failure */ }
  return err(502, /rate limit|security purposes|too many/i.test(message)
    ? "Too many emails were sent in a short time. Wait a minute and try again."
    : "The invitation email could not be sent. Please try again.");
}

// D-199: what the server step's refusals say (DB-12 codes, words for the business app)
const RESEND_MESSAGES: Record<string, [number, string]> = {
  RESEND_TOO_SOON: [429, "This invitation was sent a few minutes ago. Wait 10 minutes before sending it again."],
  TOO_MANY_INVITES: [429, "Too many invitations were sent from this workspace in a short time. Try again later."],
  TOO_MANY_EMAILS: [429, "Too many invitation emails were sent from this workspace. Try again later."],
  NOT_ALLOWED: [403, "You don't have permission to do that in this workspace."],
  ONLY_OWNER_CAN_INVITE_ADMIN: [403, "Only the owner can invite an admin."],
  CANNOT_RESEND: [409, "This invitation is already closed."],
  NOT_FOUND: [404, "Invitation not found"],
};

// resend (D-199): Send again from the business app, one request: the checks, limits and re-dating run in the server
// step right before the email, so a switch-off before it changes nothing
export async function sendInvitation(deps: Deps, callerId: string, invitationId: string, resend = false): Promise<Result> {
  // Two step sign in comes first: everything after this runs with the service role, which the database's MFA rules
  // do not cover. An error checking it refuses (fails closed).
  let mfaOk = false;
  try { mfaOk = await deps.mfaSatisfied(); } catch { mfaOk = false; }
  if (!mfaOk) return err(403, "Finish two step sign in first, then try again.", "MFA_REQUIRED");

  const invitation = await deps.getInvitation(invitationId);
  if (!invitation) return err(404, "Invitation not found");

  // The caller must run this business, checked here and never taken from the request (and again when finishing).
  const role = await deps.callerRole(invitation.business_id, callerId);
  if (!role || !["owner", "admin"].includes(role)) return err(403, "You don't have permission to do that in this workspace.");
  if (invitation.role === "owner") return err(403, "Owner invitations are sent by the Zella Voice team.");
  if (invitation.role === "admin" && role !== "owner") return err(403, "Only the owner can invite an admin.");
  if (!(resend ? ["pending", "sent", "failed", "expired"] : ["pending", "sent", "failed"]).includes(invitation.status)) return err(409, "This invitation is already closed.");
  // an expired one is reopened by Send again's server step
  if (!resend && invitation.expires_at && new Date(invitation.expires_at) <= deps.now()) return err(409, "This invitation has expired. Choose Send again.");
  if (!(await deps.businessOpen(invitation.business_id))) return err(409, "This workspace is closed.");
  // NN-3, ARC-8: no invitation email while the live switch is off. Asked before the send limits (CodeAnt on #704,
  // D-187): while off, or unreadable, a press counts nothing against them. The invitation stays saved as it is (never
  // marked sent), so Send again works once the switch is on. A switch that can't be read sends nothing (fails closed).
  let gate: { live?: unknown } | null = null;
  try { gate = await deps.emailGate(invitation.id, callerId); } catch { gate = null; }
  if (!gate || typeof gate.live !== "boolean") {
    return err(503, "The invitation is saved, but no email was sent because Zella Voice couldn't check whether invitation emails are on. Use Send again in a few minutes.", "EMAIL_SWITCH_UNKNOWN");
  }
  if (!gate.live) return { status: 200, body: { sent: false, emailsOff: true } };
  // only an email needs the app address: refused here, after the switch (an off switch still records its dry run) and
  // before the send limits, so a refusal counts nothing against them (CodeAnt on #704)
  if (!deps.appUrlSet()) return err(503, APP_URL_MISSING, "APP_URL_MISSING");
  const limitKeys = SEND_LIMITS.map(([scope, max, seconds]) =>
    [`invite-email:${scope}:${scope === "invitation" ? invitation.id : invitation.business_id}:${seconds}`, max, seconds] as const);
  // Send again (D-199): the server step counts them, together with its own checks
  if (!resend) for (const [key, max, seconds] of limitKeys) {
    let allowed = false;
    try { allowed = await deps.rateLimit(key, max, seconds); } catch { allowed = false; }
    // nothing is sent and nothing is changed: a resend that sent nothing can be tried again (zella_resend_invitation
    // waits 10 minutes only after an email went out)
    if (!allowed) {
      return err(429, key.startsWith("invite-email:invitation:") && seconds === 60 ? "This invitation was just sent. Wait a minute before sending it again." : "Too many invitation emails were sent from this workspace. Try again later.", "TOO_MANY_INVITES");
    }
  }

  const email = String(invitation.email).trim().toLowerCase();
  let target: AuthUser | null;
  let existingAccount = false;
  try {
    target = await deps.findUser(email);
    if (target && (await deps.isActiveMember(invitation.business_id, target.id))) return err(409, "That person is already on your team.");
  } catch (e) {
    return await sendFailed(deps, invitation.id, e);
  }
  // D-199: Send again's server step, right before the email: the switch under its lock, the role in the invitation's own
  // business, the waits and limits, then the re-dating, all or nothing. Off: nothing changed, counted or recorded.
  if (resend) {
    let code: string;
    try { code = await deps.resendStep(invitation.id, callerId, limitKeys); }
    catch { return err(500, "Something went wrong. Nothing was sent. Please try again."); }
    if (code === "INVITE_EMAILS_OFF") return { status: 200, body: { sent: false, emailsOff: true } };
    if (code !== "ok") {
      const [status, message] = RESEND_MESSAGES[code] ?? [409, "The invitation could not be sent again. Reload and try again."];
      return err(status, message, code);
    }
  }
  // CodeAnt on #704: the switch once more, right before the email is handed to Auth (the dispatch boundary). A switch
  // turned off since the first check is honored: nothing is emailed and the invitation stays as it is. A switch turned
  // off after this point can't recall an email Auth already has (as for texts, rulebook Part 12). Send again's server
  // step above read it under its lock already.
  let last: { live?: unknown } | null = resend ? { live: true } : null;
  if (!resend) { try { last = await deps.emailGate(invitation.id, callerId); } catch { last = null; } }
  if (!last || typeof last.live !== "boolean") {
    return err(503, "The invitation is saved, but no email was sent because Zella Voice couldn't check whether invitation emails are on. Use Send again in a few minutes.", "EMAIL_SWITCH_UNKNOWN");
  }
  if (!last.live) return { status: 200, body: { sent: false, emailsOff: true } };
  try {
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
    return await sendFailed(deps, invitation.id, e);
  }

  let outcome: string;
  try {
    outcome = await deps.finalize(invitation.id, callerId, target.id, existingAccount);
  } catch (e) {
    // the email went out but the invitation couldn't be marked; recording "failed" is safe (it never reopens)
    await deps.fail(invitation.id, "finalize: " + (e instanceof Error ? e.message : String(e))).catch(() => "");
    return err(500, "The email was sent but the invitation couldn't be updated. Reload and check the invitation.");
  }
  if (outcome !== "sent") {
    const [status, message] = FINALIZE_MESSAGES[outcome] ?? [409, "The invitation could not be updated. Reload and try again."];
    return err(status, message, outcome);
  }
  return { status: 200, body: { sent: true, existingAccount } };
}
