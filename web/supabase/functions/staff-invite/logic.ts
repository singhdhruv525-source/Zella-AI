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
  // #169 rebuild R8 (D-115, D-173): an owner or Admin of the business, whatever their status (admin path only)
  protectedMember(businessId: string, userId: string): Promise<boolean>;
  // #169 rebuild R8 (D-150): the failed payment stop is enforced for this business (zella_payment_stop_note, #671),
  // asked by the admin path right before Auth
  // record: false reads the stop without recording a dry run (the second read right before Auth)
  paymentStopEnforced(businessId: string, record?: boolean): Promise<boolean>;
  // #169 rebuild R8: the invitation was made on the admin business page (its staff_invited audit row, by platform_admin)
  adminMade(invitationId: string, businessId: string): Promise<boolean>;
  inviteNewUser(email: string, name: string | null): Promise<AuthUser>;      // Supabase invitation email (new or never-confirmed account)
  sendSignInLink(email: string): Promise<void>;                               // email link for an existing account
  finalize(invitationId: string, actorId: string, userId: string, existing: boolean): Promise<string>;
  fail(invitationId: string, error: string): Promise<string>;
  rateLimit(key: string, max: number, windowSeconds: number): Promise<boolean>;  // the shared database counter (zella_rate_limit)
  // #169 rebuild R6 (D-113): the live switch auth_invite_emails_live, asked through zella_invite_email_gate, which records
  // a dry run on the invitation's business while it is off
  emailGate(invitationId: string, actorId: string): Promise<{ live: boolean }>;
  // #169 rebuild R8: a Zella Voice admin sending a staff invitation made on the admin business page. Their platform
  // permission (businesses.manage, zella_actor_can) and the server only finalizer, which checks that admin again
  // (sql/zella_admin_staff_invite.sql)
  platformCanManage(userId: string): Promise<boolean>;
  finalizeAsPlatformAdmin(invitationId: string, actorId: string, userId: string, existing: boolean): Promise<string>;
  // ZELLA_APP_URL is set: the email's link needs it, so it is checked only once an email would go out (CodeAnt on #704)
  appUrlSet(): boolean;
  // D-199: Send again's server step (zella_resend's checks, limits and re-dating, server only): ok or a stable code
  resendStep(invitationId: string, actorId: string, limits: readonly (readonly [string, number, number])[]): Promise<string>;
  // #169 rebuild R8 (D-199, D-187 on the admin path): the admin page's Send again step, zella_admin_staff_invite_resend,
  // run right before the email; "ok", or the database's refusal code
  // #169 rebuild R8: the invitation emails switch read as it is now, recording nothing (the admin Send again's last check)
  emailsLive(): Promise<boolean>;
  adminResendStep(invitationId: string, actorId: string, businessId: string, reason: string,
                  limits: readonly (readonly [string, number, number])[]): Promise<string>;
  // CodeAnt on #705: the admin first send's step, zella_admin_staff_invite_send_step (server only): the switch under its
  // lock, every email limit and the payment stop in one transaction, all or nothing; "ok" or the database's refusal code
  adminSendStep(invitationId: string, actorId: string, limits: readonly (readonly [string, number, number])[]): Promise<string>;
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
  // the admin finalizer only (sql/zella_admin_staff_invite.sql): an owner or Admin of the business, whatever their status
  NOT_ADMIN_INVITATION: [409, "This invitation was made in the business's own app, so it's sent from there."],
  MEMBER_ROLE_PROTECTED: [409, "This person is an owner or Admin of this business, so this invitation can't be used. Cancel it. Their role didn't change."],
};

// a finalizer refusal whose usual words would hide that the email already went out
const AFTER_EMAIL_MESSAGES: Record<string, [number, string]> = {
  NOT_ALLOWED: [403, "The email went out, but your permission changed meanwhile, so the invitation wasn't finished and can't be accepted. It's marked failed: someone allowed to invite can use Send again."],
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
// R8: asPlatformAdmin is a Zella Voice admin sending a staff invitation from the admin business page. A plain boolean is
// the business app's resend flag (D-199).
export type SendMode = { asPlatformAdmin?: boolean; resend?: boolean; reason?: string };

// the admin Send again step's refusals (sql/zella_admin_staff_invite_manage.sql); each says nothing was sent
// the admin first send's step refusals (zella_admin_staff_invite_send_step); nothing is counted or emailed for any
const ADMIN_SEND_MESSAGES: Record<string, [number, string]> = {
  TOO_MANY_EMAILS: [429, "Too many invitation emails were sent for this invitation or workspace. Try again later. Nothing was sent."],
  PAUSED_FOR_PAYMENT: [409, "This business is paused for payment, so the invitation wasn't emailed. It stays saved."],
  PAYMENT_STOP_UNKNOWN: [503, "The invitation is saved, but no email was sent because Zella Voice couldn't check the business's payment status. Use Send again in a few minutes."],
  CLOSED: [409, "This invitation is already closed."],
  BUSINESS_CLOSED: [409, "This workspace is closed."],
  NOT_FOUND: [404, "This invitation no longer exists."],
  NOT_ALLOWED: [403, "You don't have permission to do that."],
  NOT_ADMIN_INVITATION: [409, "This invitation wasn't made on the admin page, so it can't be sent from here."],
};
const ADMIN_RESEND_MESSAGES: Record<string, [number, string]> = {
  RESEND_TOO_SOON: [409, "An email for this invitation went out less than 10 minutes ago. Nothing was sent."],
  TOO_MANY_INVITES: [429, "Too many invitations for this business in a short time (20 an hour, 60 a day). Nothing was sent."],
  TOO_MANY_EMAILS: [429, "Too many invitation emails in a short time. Try again later. Nothing was sent."],
  ALREADY_INVITED: [409, "This email already has another open invitation. Nothing was sent."],
  TEAM_LIMIT_REACHED: [409, "Every seat on this business's plan is taken. Nothing was sent."],
  PAUSED_FOR_PAYMENT: [409, "This business is paused for payment. Nothing was sent."],
  PAYMENT_STOP_UNKNOWN: [503, "Zella Voice couldn't check this business's payment status. Nothing was sent."],
  BUSINESS_CLOSED: [409, "This business is canceled. Nothing was sent."],
  CLOSED: [409, "This invitation was accepted or canceled meanwhile. Reload the page. Nothing was sent."],
  NOT_ADMIN_INVITATION: [409, "This invitation was made in the business's own app. Nothing was sent."],
  NOT_ALLOWED: [403, "Your admin role doesn't allow this. Nothing was sent."],
};

export async function sendInvitation(deps: Deps, callerId: string, invitationId: string, mode: SendMode | boolean = {}): Promise<Result> {
  const m: SendMode = typeof mode === "boolean" ? { resend: mode } : mode;
  const platform = m.asPlatformAdmin === true;
  const resend = m.resend === true;
  // Two step sign in comes first: everything after this runs with the service role, which the database's MFA rules
  // do not cover. An error checking it refuses (fails closed).
  let mfaOk = false;
  try { mfaOk = await deps.mfaSatisfied(); } catch { mfaOk = false; }
  if (!mfaOk) return err(403, "Finish two step sign in first, then try again.", "MFA_REQUIRED");

  const invitation = await deps.getInvitation(invitationId);
  if (!invitation) return err(404, "Invitation not found");

  if (platform) {
    // R8: a Zella Voice admin with businesses.manage, checked here by the database's own rule and again when finishing.
    // A business membership is never asked: the admin path and the business app's path stay apart. An error refuses.
    // Send again from the admin page (D-199, D-187): a reason of 10 to 300 characters, as the database counts them
    if (resend) {
      const chars = [...String(m.reason ?? "").trim()].length;
      if (chars < 10 || chars > 300) return err(400, "Give a reason of 10 to 300 characters. Nothing was sent.", "REASON_REQUIRED");
    }
    let can = false;
    try { can = await deps.platformCanManage(callerId); } catch { can = false; }
    if (!can) return err(403, "Your admin role doesn't allow inviting people to a business.", "NOT_ALLOWED");
    if (invitation.role === "owner") return err(403, "The owner's invitation has its own Resend invitation.", "OWNER_NOT_HERE");
    // D-173, TEN-9: Zella Voice admins invite up to Manager only; only the business owner makes someone an Admin
    if (invitation.role === "admin") return err(403, "Only the business owner can invite someone as an Admin.", "ADMIN_OWNER_ONLY");
    // only an invitation the database just saved or reopened (pending: zella_admin_staff_invite or
    // zella_admin_staff_invite_resend, which hold the 10 minute wait and the shared limits); anything else needs Send
    // again, so posting an invitation id again can't skip those rules (CodeAnt on #705)
    if (!resend && invitation.status !== "pending") return err(409, "This invitation needs Send again on the row. Nothing was sent.", "RESEND_NEEDED");
    // pending isn't proof of origin: only an invitation made on the admin business page is sent from here; the admin
    // finalizer checks it again (CodeAnt on #705). One that can't be checked sends nothing.
    let adminMade: boolean | null = null;
    try { adminMade = await deps.adminMade(invitation.id, invitation.business_id); } catch { adminMade = null; }
    if (adminMade === null) return err(503, "Zella Voice couldn't check where this invitation was made, so nothing was sent. Try again in a few minutes.", "ORIGIN_UNKNOWN");
    if (!adminMade) return err(409, "This invitation was made in the business's own app, so it's sent from there. Nothing was sent.", "NOT_ADMIN_INVITATION");
  } else {
    // The caller must run this business, checked here and never taken from the request (and again when finishing).
    const role = await deps.callerRole(invitation.business_id, callerId);
    if (!role || !["owner", "admin"].includes(role)) return err(403, "You don't have permission to do that in this workspace.");
    if (invitation.role === "owner") return err(403, "Owner invitations are sent by the Zella Voice team.");
    if (invitation.role === "admin" && role !== "owner") return err(403, "Only the owner can invite an admin.");
  }
  if (!(resend ? ["pending", "sent", "failed", "expired"] : ["pending", "sent", "failed"]).includes(invitation.status)) return err(409, "This invitation is already closed.");
  // an expired one is reopened by Send again's server step
  if (!resend && invitation.expires_at && new Date(invitation.expires_at) <= deps.now()) return err(409, "This invitation has expired. Choose Send again.");
  if (!(await deps.businessOpen(invitation.business_id))) return err(409, "This workspace is closed.");
  // NN-3, ARC-8: no invitation email while the live switch is off. Asked before the send limits (CodeAnt on #704,
  // D-187): while off, or unreadable, a press counts nothing against them. The invitation stays saved as it is (never
  // marked sent), so Send again works once the switch is on. A switch that can't be read sends nothing (fails closed).
  // the admin Send again leaves this to its server step, which reads the switch under its lock and records nothing
  // while it is off (D-187; CodeAnt on #705)
  let gate: { live?: unknown } | null = platform && resend ? { live: true } : null;
  if (!(platform && resend)) { try { gate = await deps.emailGate(invitation.id, callerId); } catch { gate = null; } }
  if (!gate || typeof gate.live !== "boolean") {
    return err(503, "The invitation is saved, but no email was sent because Zella Voice couldn't check whether invitation emails are on. Use Send again in a few minutes.", "EMAIL_SWITCH_UNKNOWN");
  }
  if (!gate.live) return { status: 200, body: { sent: false, emailsOff: true } };
  // only an email needs the app address: refused here, after the switch (an off switch still records its dry run) and
  // before the send limits, so a refusal counts nothing against them (CodeAnt on #704)
  if (!deps.appUrlSet()) return err(503, APP_URL_MISSING, "APP_URL_MISSING");
  // D-150 on the admin path (CodeAnt on #705): a business paused for payment gets no invitation email, even when the
  // stop began after the invitation was saved, and it is checked before any email limit is counted, so a paused or
  // unreadable stop counts nothing. Recorded here once (a dry run while the stop isn't enforced); the admin Send again's
  // step records its own, so it isn't asked here.
  const stopCheck = async (record: boolean): Promise<Result | null> => {
    let stopped: boolean | null = null;
    try { stopped = await deps.paymentStopEnforced(invitation.business_id, record); } catch { stopped = null; }
    if (stopped === null) return err(503, "The invitation is saved, but no email was sent because Zella Voice couldn't check the business's payment status. Use Send again in a few minutes.", "PAYMENT_STOP_UNKNOWN");
    if (stopped) return err(409, "This business is paused for payment, so the invitation wasn't emailed. It stays saved.", "PAUSED_FOR_PAYMENT");
    return null;
  };
  if (platform && !resend) {
    const stop = await stopCheck(true);
    if (stop) return stop;
  }
  const limitKeys = SEND_LIMITS.map(([scope, max, seconds]) =>
    [`invite-email:${scope}:${scope === "invitation" ? invitation.id : invitation.business_id}:${seconds}`, max, seconds] as const);
  // the email limits, counted before the email; refused, nothing is sent and nothing changed (a resend that sent nothing
  // can be tried again: zella_resend_invitation waits 10 minutes only after an email went out)
  const countLimits = async (): Promise<Result | null> => {
    for (const [key, max, seconds] of limitKeys) {
      let allowed = false;
      try { allowed = await deps.rateLimit(key, max, seconds); } catch { allowed = false; }
      if (!allowed) {
        return err(429, key.startsWith("invite-email:invitation:") && seconds === 60 ? "This invitation was just sent. Wait a minute before sending it again." : "Too many invitation emails were sent from this workspace. Try again later.", "TOO_MANY_INVITES");
      }
    }
    return null;
  };
  // Send again (D-199): the server step counts them, together with its own checks. The admin first send counts them
  // last, after every check that can still refuse (CodeAnt on #705), so a refusal counts nothing.
  if (!resend && !platform) {
    const limited = await countLimits();
    if (limited) return limited;
  }
  const email = String(invitation.email).trim().toLowerCase();
  let target: AuthUser | null;
  let existingAccount = false;
  try {
    target = await deps.findUser(email);
    if (target && (await deps.isActiveMember(invitation.business_id, target.id))) return err(409, "That person is already on your team.");
    // the admin path never emails an owner or Admin of the business, whatever their status; the finalizer checks it again
    // for a change at the same moment (CodeAnt on #705)
    if (platform && target && (await deps.protectedMember(invitation.business_id, target.id))) {
      return err(...FINALIZE_MESSAGES.MEMBER_ROLE_PROTECTED, "MEMBER_ROLE_PROTECTED");
    }
  } catch (e) {
    // the admin Send again writes nothing before its step (D-187; CodeAnt on #705): a lookup that fails here leaves the
    // invitation as it is, with no failure recorded
    if (platform && resend) return err(503, "Zella Voice couldn't look up this person, so nothing was sent and nothing changed. Try again in a few minutes.", "LOOKUP_FAILED");
    return await sendFailed(deps, invitation.id, e);
  }
  // D-150 again right before the email (and before Send again's step), read without recording: a stop that began since
  // the first check is honored too
  if (platform) {
    const stop = await stopCheck(false);
    if (stop) return stop;
  }
  // D-199: Send again's server step, right before the email: the switch under its lock, the role in the invitation's own
  // business, the waits and limits, then the re-dating, all or nothing. Off: nothing changed, counted or recorded.
  if (resend) {
    let code: string;
    // the admin page's own step (D-199 and D-187 on the admin path): the same rules, as a Zella Voice admin, with the reason
    try {
      code = platform
        ? await deps.adminResendStep(invitation.id, callerId, invitation.business_id, String(m.reason ?? "").trim(), limitKeys)
        : await deps.resendStep(invitation.id, callerId, limitKeys);
    } catch { return err(500, "Something went wrong. Nothing was sent. Please try again."); }
    if (code === "INVITE_EMAILS_OFF") return { status: 200, body: { sent: false, emailsOff: true } };
    if (code !== "ok") {
      const [status, message] = (platform ? ADMIN_RESEND_MESSAGES[code] : RESEND_MESSAGES[code]) ?? [409, "The invitation could not be sent again. Reload and try again. Nothing was sent."];
      return err(status, message, code);
    }
  }
  // the admin first send counts its email limits here, after every check that can refuse before it, in one server step
  // (CodeAnt on #705): every limit and the payment stop in one transaction, under the switch's lock, all or nothing
  if (platform && !resend) {
    let code: string;
    try { code = await deps.adminSendStep(invitation.id, callerId, limitKeys); }
    catch { return err(500, "Something went wrong. Nothing was sent. Please try again."); }
    if (code === "INVITE_EMAILS_OFF") return { status: 200, body: { sent: false, emailsOff: true } };
    if (code !== "ok") {
      const [status, message] = ADMIN_SEND_MESSAGES[code] ?? [409, "The invitation could not be sent. Reload and try again. Nothing was sent."];
      return err(status, message, code);
    }
  }
  // on the admin path the payment stop, the owner or Admin check and the switch are the last reads before Auth, after
  // Send again's step (which can wait on locks) and after the first send's limits (CodeAnt on #705): a stop that began
  // meanwhile sends nothing; the invitation stays saved, not emailed
  if (platform) {
    const stop = await stopCheck(false);
    if (stop) return stop;
  }
  // the admin path asks once more, right before Auth, whether the person is an owner or Admin of the business (the step
  // can wait on locks; CodeAnt on #705): one who became one meanwhile gets no email. One that can't be checked sends
  // nothing. The finalizer still checks it in the database.
  if (platform && target) {
    let still: boolean | null = null;
    try { still = await deps.protectedMember(invitation.business_id, target.id); } catch { still = null; }
    if (still === null) return err(503, "Zella Voice couldn't check this person's role in the business, so nothing was sent. Try again in a few minutes.", "MEMBER_CHECK_UNKNOWN");
    if (still) return err(...FINALIZE_MESSAGES.MEMBER_ROLE_PROTECTED, "MEMBER_ROLE_PROTECTED");
  }
  // CodeAnt on #704 and #705: the switch once more, the last check before the email is handed to Auth (the dispatch
  // boundary). A switch turned off since the first check is honored: nothing is emailed and the invitation stays as
  // it is. A switch turned off after this point can't recall an email Auth already has (as for texts, rulebook Part 12).
  // The business app's Send again step above read it under its lock already.
  // The admin Send again reads it again too, without recording anything, so the switch stays in force until Auth has the
  // email (CodeAnt on #705, NN-3): switched off after its step, nothing is emailed and the invitation stays saved.
  // The step is the dispatch boundary (rulebook Part 12): D-187 (a switch-off changes nothing) holds up to it; after it
  // the reopening can't be taken back, so a switch-off then stops the email and the invitation shows saved, not emailed.
  let last: { live?: unknown } | null = resend && !platform ? { live: true } : null;
  if (!resend) { try { last = await deps.emailGate(invitation.id, callerId); } catch { last = null; } }
  else if (platform) { try { last = { live: await deps.emailsLive() }; } catch { last = null; } }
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
    outcome = platform
      ? await deps.finalizeAsPlatformAdmin(invitation.id, callerId, target.id, existingAccount)
      : await deps.finalize(invitation.id, callerId, target.id, existingAccount);
  } catch (e) {
    // the email went out but the invitation couldn't be marked; recording "failed" is safe (it never reopens)
    await deps.fail(invitation.id, "finalize: " + (e instanceof Error ? e.message : String(e))).catch(() => "");
    return err(500, "The email was sent but the invitation couldn't be updated. Reload and check the invitation.");
  }
  if (outcome !== "sent") {
    // the email went out but the finalizer refused (CodeAnt on #705): the invitation stays unbound, so nobody can accept
    // it. Recorded as failed (the conditional fail never reopens a closed one), so it shows as not usable and Send again
    // can be used; a revoked inviter's refusal stays, so a permission taken away never completes an invitation. CLOSED
    // (accepted or cancelled meanwhile) and NOT_FOUND have nothing to record
    if (outcome !== "CLOSED" && outcome !== "NOT_FOUND") await deps.fail(invitation.id, "finalize refused: " + outcome).catch(() => "");
    const [status, message] = AFTER_EMAIL_MESSAGES[outcome] ?? FINALIZE_MESSAGES[outcome] ?? [409, "The invitation could not be updated. Reload and try again."];
    return err(status, message, outcome);
  }
  return { status: 200, body: { sent: true, existingAccount } };
}
