// deno test web/supabase/functions/staff-invite/logic_test.ts   (fakes only: no Supabase, no email)
import { assertEquals } from "jsr:@std/assert@1";
import { type AuthUser, type Deps, type Invitation, sendInvitation } from "./logic.ts";

const OWNER = "u-owner", ADMIN = "u-admin", PLATFORM = "u-zella-admin";
function fake(over: Partial<Deps> = {}, inv: Partial<Invitation> = {}) {
  const calls: string[] = [];
  const invitation: Invitation = { id: "i1", business_id: "b1", email: "Person@Example.com", owner_name: "Pat", role: "staff", status: "pending", expires_at: null, ...inv };
  const deps: Deps = {
    mfaSatisfied: async () => true,
    getInvitation: async () => invitation,
    callerRole: async (_b, u) => (u === OWNER ? "owner" : u === ADMIN ? "admin" : null),
    businessOpen: async () => true,
    findUser: async () => null,
    isActiveMember: async () => false,
    protectedMember: async () => false,
    paymentStopEnforced: async () => false,
    adminMade: async () => true,
    inviteNewUser: async (email) => { calls.push(`invite:${email}`); return { id: "u-new", email }; },
    sendSignInLink: async (email) => { calls.push(`link:${email}`); },
    finalize: async (_i, actor, user, existing) => { calls.push(`finalize:${actor}:${user}:${existing}`); return "sent"; },
    fail: async (_i, e) => { calls.push(`fail:${e}`); return "failed"; },
    rateLimit: async () => true,
    emailGate: async (_i, actor) => { calls.push(`gate:${actor}`); return { live: true }; },
    platformCanManage: async (u) => u === PLATFORM,
    finalizeAsPlatformAdmin: async (_i, actor, user, existing) => { calls.push(`admin-finalize:${actor}:${user}:${existing}`); return "sent"; },
    resendStep: async (_i, actor, limits) => { calls.push(`resend:${actor}:${limits.length}`); return "ok"; },
    emailsLive: async () => { calls.push("live"); return true; },
    adminSendStep: async (_i, actor, limits) => { calls.push(`admin-send:${actor}:${limits.length}`); return "ok"; },
    adminResendStep: async (_i, actor, business, reason, limits) => { calls.push(`admin-resend:${actor}:${business}:${reason}:${limits.length}`); return "ok"; },
    appUrlSet: () => true,
    now: () => new Date("2026-11-04T12:00:00Z"),
    ...over,
  };
  return { deps, calls };
}

Deno.test("new person: invitation email, then atomic finalize", async () => {
  const { deps, calls } = fake();
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r, { status: 200, body: { sent: true, existingAccount: false } });
  assertEquals(calls, ["gate:u-owner", "gate:u-owner", "invite:person@example.com", "finalize:u-owner:u-new:false"]);
});

Deno.test("existing account (even one that signed in before) gets an email sign-in link, never a silent bind", async () => {
  const user: AuthUser = { id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01", last_sign_in_at: "2026-11-01" };
  const { deps, calls } = fake({ findUser: async () => user });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.body, { sent: true, existingAccount: true });
  assertEquals(calls, ["gate:u-owner", "gate:u-owner", "link:person@example.com", "finalize:u-owner:u-old:true"]);
});

Deno.test("account that was only ever invited gets the invitation email again", async () => {
  const user: AuthUser = { id: "u-inv", email: "person@example.com", email_confirmed_at: null, last_sign_in_at: null };
  const { deps, calls } = fake({ findUser: async () => user, inviteNewUser: async (e) => { calls.push(`invite:${e}`); return user; } });
  await sendInvitation(deps, OWNER, "i1");
  assertEquals(calls, ["gate:u-owner", "gate:u-owner", "invite:person@example.com", "finalize:u-owner:u-inv:false"]);
});

Deno.test("cancelled while sending: finalize says CLOSED, answered 409, no 'failed' written", async () => {
  const { deps, calls } = fake({ finalize: async () => "CLOSED" });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.status, 409);
  assertEquals(r.body.code, "CLOSED");
  assertEquals(calls.some((c) => c.startsWith("fail:")), false);
});

Deno.test("send error is recorded through the conditional fail (never a plain update)", async () => {
  const { deps, calls } = fake({ inviteNewUser: async () => { throw new Error("SMTP down"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.status, 502);
  assertEquals(calls, ["gate:u-owner", "gate:u-owner", "fail:SMTP down"]);
});

Deno.test("rate limit has its own message", async () => {
  const { deps } = fake({ sendSignInLink: async () => { throw new Error("For security purposes, you can only request this after 60 seconds"); },
    findUser: async () => ({ id: "u1", email: "person@example.com", email_confirmed_at: "x", last_sign_in_at: "x" }) });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.body.error, "Too many emails were sent in a short time. Wait a minute and try again.");
});

Deno.test("finalize throwing records a safe failure and says so", async () => {
  const { deps, calls } = fake({ finalize: async () => { throw new Error("timeout"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.status, 500);
  assertEquals(calls.at(-1), "fail:finalize: timeout");
});

Deno.test("refusals before any email", async () => {
  const cases: [Partial<Deps>, Partial<Invitation>, string, number][] = [
    [{}, {}, "u-stranger", 403],
    [{}, { role: "owner" }, OWNER, 403],
    [{}, { role: "admin" }, ADMIN, 403],
    [{}, { status: "revoked" }, OWNER, 409],
    [{}, { status: "accepted" }, OWNER, 409],
    [{}, { expires_at: "2026-11-01T00:00:00Z" }, OWNER, 409],
    [{ businessOpen: async () => false }, {}, OWNER, 409],
    [{ getInvitation: async () => null }, {}, OWNER, 404],
    [{ findUser: async () => ({ id: "u-m", email: "person@example.com" }), isActiveMember: async () => true }, {}, OWNER, 409],
  ];
  for (const [over, inv, caller, status] of cases) {
    const { deps, calls } = fake(over, inv);
    const r = await sendInvitation(deps, caller, "i1");
    assertEquals(r.status, status, JSON.stringify(inv) + JSON.stringify(Object.keys(over)));
    assertEquals(calls.filter((c) => c.startsWith("invite:") || c.startsWith("link:")), [], "an email was sent for a refused request");
  }
});

Deno.test("each finalize refusal maps to a clear answer", async () => {
  for (const [code, status] of [["NOT_ALLOWED", 403], ["EXPIRED", 409], ["BUSINESS_CLOSED", 409], ["EMAIL_MISMATCH", 409], ["ALREADY_MEMBER", 409], ["NOT_FOUND", 404], ["WEIRD", 409]] as const) {
    const { deps } = fake({ finalize: async () => code });
    const r = await sendInvitation(deps, OWNER, "i1");
    assertEquals(r.status, status, code);
    assertEquals(typeof r.body.error, "string");
  }
});

Deno.test("failure bookkeeping throwing still returns the email error", async () => {
  const { deps } = fake({ findUser: async () => { throw new Error("rate limit"); }, fail: async () => { throw new Error("RPC down"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.status, 502);
  assertEquals(r.body.error, "Too many emails were sent in a short time. Wait a minute and try again.");
});
Deno.test("membership lookup errors stop email delivery", async () => {
  const { deps, calls } = fake({ findUser: async () => ({ id: "u" }), isActiveMember: async () => { throw new Error("query failed"); } });
  assertEquals((await sendInvitation(deps, OWNER, "i1")).status, 502);
  assertEquals(calls, ["gate:u-owner", "fail:query failed"]);   // the lookup fails before the final check
});

Deno.test("a session that has not finished two step sign in is refused before anything else", async () => {
  const { deps, calls } = fake({ mfaSatisfied: async () => false });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r, { status: 403, body: { error: "Finish two step sign in first, then try again.", code: "MFA_REQUIRED" } });
  assertEquals(calls, []);
});

Deno.test("an error checking two step sign in refuses (fails closed)", async () => {
  const { deps, calls } = fake({ mfaSatisfied: async () => { throw new Error("rpc down"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.status, 403);
  assertEquals(calls, []);
});

Deno.test("invitation emails are capped: a minute between sends, and a counter that can't be checked refuses", async () => {
  const seen: string[] = [];
  const { deps, calls } = fake({ rateLimit: async (key) => { seen.push(key); return !key.includes(":invitation:i1:60"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, r.body.code, calls], [429, "TOO_MANY_INVITES", ["gate:u-owner"]]);   // only the switch asked: nothing sent, nothing changed
  assertEquals(seen, ["invite-email:invitation:i1:60"]);
  const busy = fake({ rateLimit: async (key) => !key.includes(":business:") });
  assertEquals((await sendInvitation(busy.deps, OWNER, "i1")).status, 429);
  const down = fake({ rateLimit: async () => { throw new Error("db down"); } });
  const d = await sendInvitation(down.deps, OWNER, "i1");
  assertEquals([d.status, down.calls], [429, ["gate:u-owner"]]);
});

Deno.test("a refused second send of a delivered invitation keeps it sent", async () => {
  const { deps, calls } = fake({ rateLimit: async () => false }, { status: "sent" });
  assertEquals([(await sendInvitation(deps, OWNER, "i1")).status, calls], [429, ["gate:u-owner"]]);   // no email, no finalize
});

// #169 rebuild R6 (D-113): every invitation email asks the live switch auth_invite_emails_live first (NN-3, ARC-8)
Deno.test("emails switched off: saved, nothing sent, nothing finalized, and the answer says so", async () => {
  const { deps, calls } = fake({ emailGate: async (_i, actor) => { calls.push(`gate:${actor}`); return { live: false }; } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r, { status: 200, body: { sent: false, emailsOff: true } });
  assertEquals(calls, ["gate:u-owner"]);   // no Auth email, no sign in link, no finalize, no failure written
});

Deno.test("the switch can't be checked: nothing is sent, and the words say so plainly with Send again (D-168)", async () => {
  const { deps } = fake({ emailGate: async () => { throw new Error("function missing"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.body.error, "The invitation is saved, but no email was sent because Zella Voice couldn't check whether invitation emails are on. Use Send again in a few minutes.");
});

// CodeAnt on #704 (staff-invite/index.ts): the app address is needed only for an email, so with emails off a missing
// ZELLA_APP_URL still records the dry run and answers saved, not emailed; with emails on it refuses before any email
Deno.test("no app address, emails off: the gate is asked and the answer is saved, not emailed", async () => {
  const { deps, calls } = fake({ appUrlSet: () => false, emailGate: async (_i, actor) => { calls.push(`gate:${actor}`); return { live: false }; } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r, calls], [{ status: 200, body: { sent: false, emailsOff: true } }, ["gate:u-owner"]]);
});

// CodeAnt on #704 (P2): with emails on and no app address nothing can be sent, so no send limit is counted either
Deno.test("no app address, emails on: refused before the send limits are counted", async () => {
  const counted: string[] = [];
  const { deps, calls } = fake({ appUrlSet: () => false, rateLimit: async (key) => { counted.push(key); return true; } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, r.body.code, calls, counted], [503, "APP_URL_MISSING", ["gate:u-owner"], []]);
});

Deno.test("no app address, emails on: refused before any email, nothing written", async () => {
  const { deps, calls } = fake({ appUrlSet: () => false });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, r.body.code, calls], [503, "APP_URL_MISSING", ["gate:u-owner"]]);
});

Deno.test("the switch can't be checked: nothing is sent (fails closed)", async () => {
  const { deps, calls } = fake({ emailGate: async () => { throw new Error("function missing"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, r.body.code, calls], [503, "EMAIL_SWITCH_UNKNOWN", []]);
});

Deno.test("an odd answer from the switch is treated as off-limits: nothing is sent", async () => {
  const { deps, calls } = fake({ emailGate: async () => ({ live: "yes" } as unknown as { live: boolean }) });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, r.body.code, calls], [503, "EMAIL_SWITCH_UNKNOWN", []]);
});

// CodeAnt on #704 (P2) and D-187: the switch is asked after every refusal but BEFORE the send limits, so while emails
// are off a press counts nothing against the invitation's or the business's email limits
Deno.test("the switch is asked after every refusal, and before the send limits", async () => {
  const closed = fake({}, { status: "accepted" });
  await sendInvitation(closed.deps, OWNER, "i1");
  assertEquals(closed.calls, []);
  const limited = fake({ rateLimit: async (key) => { limited.calls.push(`limit:${key}`); return false; } });
  await sendInvitation(limited.deps, OWNER, "i1");
  assertEquals(limited.calls[0], "gate:u-owner");   // the switch first, then the limits
});

Deno.test("emails switched off: no email-send limit is counted (D-187)", async () => {
  const counted: string[] = [];
  const { deps } = fake({ rateLimit: async (key) => { counted.push(key); return true; }, emailGate: async () => ({ live: false }) });
  for (let i = 0; i < 3; i++) assertEquals((await sendInvitation(deps, OWNER, "i1")).body, { sent: false, emailsOff: true });
  assertEquals(counted, []);
  const unknown = fake({ rateLimit: async (key) => { counted.push(key); return true; }, emailGate: async () => { throw new Error("down"); } });
  assertEquals((await sendInvitation(unknown.deps, OWNER, "i1")).body.code, "EMAIL_SWITCH_UNKNOWN");
  assertEquals(counted, []);   // a switch that can't be read counts nothing either
});

// #169 rebuild R8: a Zella Voice admin sends a staff invitation made on the admin business page
Deno.test("platform admin mode: businesses.manage checked, the one gate asked (again right before the email, #704), the admin finalizer used", async () => {
  const { deps, calls } = fake({}, { role: "manager" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals(r, { status: 200, body: { sent: true, existingAccount: false } });
  assertEquals(calls, ["gate:u-zella-admin", "admin-send:u-zella-admin:3", "gate:u-zella-admin", "invite:person@example.com", "admin-finalize:u-zella-admin:u-new:false"]);
});

Deno.test("platform admin mode: an admin without businesses.manage is refused before any email or gate", async () => {
  const { deps, calls } = fake();
  const r = await sendInvitation(deps, OWNER, "i1", { asPlatformAdmin: true });   // a business owner has no platform role
  assertEquals(r.status, 403);
  assertEquals(calls, []);
});

Deno.test("platform admin mode: a permission that can't be checked refuses (fails closed)", async () => {
  const { deps, calls } = fake({ platformCanManage: async () => { throw new Error("db down"); } });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals(r.status, 403);
  assertEquals(calls, []);
});

Deno.test("platform admin mode: two step sign in first, owner invitations refused, emails off sends nothing", async () => {
  const mfa = fake({ mfaSatisfied: async () => false });
  assertEquals((await sendInvitation(mfa.deps, PLATFORM, "i1", { asPlatformAdmin: true })).body.code, "MFA_REQUIRED");
  const own = fake({}, { role: "owner" });
  assertEquals((await sendInvitation(own.deps, PLATFORM, "i1", { asPlatformAdmin: true })).status, 403);
  assertEquals(own.calls, []);
  const off = fake({ emailGate: async (_i, a) => { off.calls.push(`gate:${a}`); return { live: false }; } });
  const r = await sendInvitation(off.deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals(r, { status: 200, body: { sent: false, emailsOff: true } });
  assertEquals(off.calls, ["gate:u-zella-admin"]);
});

Deno.test("platform admin mode: the business app's finalizer is never used, and a business member isn't asked", async () => {
  const { deps, calls } = fake({ callerRole: async () => { throw new Error("must not be asked"); } });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals(r.status, 200);
  assertEquals(calls.some((c) => c.startsWith("finalize:")), false);
});

Deno.test("business app mode never uses the admin finalizer", async () => {
  const { deps, calls } = fake();
  await sendInvitation(deps, OWNER, "i1");
  assertEquals(calls.some((c) => c.startsWith("admin-finalize:")), false);
});

// D-173, TEN-9: Zella Voice admins invite up to Manager only, so an existing Admin invitation (made by the business's
// owner in the app) is never sent from the admin path: no gate, no email, no finalize (CodeAnt review on #705)
Deno.test("platform admin mode: an Admin invitation is refused before any gate, email or finalize", async () => {
  const { deps, calls } = fake({}, { role: "admin" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals(r.status, 403);
  assertEquals(r.body.code, "ADMIN_OWNER_ONLY");
  assertEquals(calls, []);
});

Deno.test("platform admin mode: the finalizer's MEMBER_ROLE_PROTECTED says why, and never that it was sent (D-115, D-173)", async () => {
  const { deps } = fake({ finalizeAsPlatformAdmin: async () => "MEMBER_ROLE_PROTECTED" }, { role: "manager" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.status, r.body.code], [409, "MEMBER_ROLE_PROTECTED"]);
  assertEquals(r.body.error, "This person is an owner or Admin of this business, so this invitation can't be used. Cancel it. Their role didn't change.");
});

Deno.test("platform admin mode: an owner or Admin of the business, whatever their status, gets no email; checked before the send (CodeAnt on #705)", async () => {
  const { deps, calls } = fake({
    findUser: async () => ({ id: "u-old-admin", email: "person@example.com", email_confirmed_at: "2026-01-01T00:00:00Z" }),
    protectedMember: async (b, u) => { calls.push(`protected:${b}:${u}`); return true; },
  }, { role: "manager" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.status, r.body.code], [409, "MEMBER_ROLE_PROTECTED"]);
  assertEquals(calls.filter((c) => /^(invite|link|admin-finalize|finalize|fail):/.test(c)), []);
  assertEquals(calls.includes("protected:b1:u-old-admin"), true);
});

Deno.test("business app mode doesn't ask the admin path's protected check (its own rules are unchanged)", async () => {
  const { deps, calls } = fake({ protectedMember: async () => { calls.push("protected"); return true; } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.status, 200);
  assertEquals(calls.includes("protected"), false);
});

// CodeAnt on #704 (P1): the switch is asked again right before the email is handed to Auth (the dispatch boundary), so
// a switch-off after the first check and the lookups is honored: nothing is emailed, nothing finalized or failed
Deno.test("switched off between the first check and the email: nothing is sent, the answer says not emailed", async () => {
  let asks = 0;
  const { deps, calls } = fake({ emailGate: async (_i, actor) => { calls.push(`gate:${actor}`); asks += 1; return { live: asks === 1 }; } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r, calls], [{ status: 200, body: { sent: false, emailsOff: true } }, ["gate:u-owner", "gate:u-owner"]]);
});

Deno.test("the switch can't be read at the final check: nothing is sent (fails closed)", async () => {
  let asks = 0;
  const { deps, calls } = fake({ emailGate: async () => { asks += 1; if (asks === 1) return { live: true }; throw new Error("down"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, r.body.code, calls], [503, "EMAIL_SWITCH_UNKNOWN", []]);
});

// D-150 at the dispatch boundary (CodeAnt on #705): the admin path asks the failed payment stop right before Auth, so a
// stop that started after the invitation was saved is honored and no email goes out
Deno.test("platform admin mode: a business paused for payment gets no email; asked right before Auth (before the last switch check and Send again's step)", async () => {
  const { deps, calls } = fake({ paymentStopEnforced: async (b) => { calls.push(`stop:${b}`); return true; } }, { role: "manager" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.status, r.body.code], [409, "PAUSED_FOR_PAYMENT"]);
  assertEquals(calls, ["gate:u-zella-admin", "stop:b1"]);
});

Deno.test("platform admin mode: a payment stop that can't be checked sends nothing (fails closed)", async () => {
  const { deps, calls } = fake({ paymentStopEnforced: async () => { throw new Error("down"); } }, { role: "staff" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.status, r.body.code], [503, "PAYMENT_STOP_UNKNOWN"]);
  assertEquals(calls.filter((c) => /^(invite|link|admin-finalize|fail):/.test(c)), []);
});

Deno.test("business app mode doesn't ask the admin path's payment stop check (the member write guard covers it)", async () => {
  const { deps, calls } = fake({ paymentStopEnforced: async () => { calls.push("stop"); return true; } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, calls.includes("stop")], [200, false]);
});

// CodeAnt on #705: the admin path emails only an invitation the database just saved or reopened (status pending, set
// only by zella_admin_staff_invite and zella_admin_staff_invite_resend, which hold the 10 minute wait and the shared
// limits). Anything else needs Send again, so posting an invitation id again can't skip those rules.
Deno.test("platform admin mode: only a just saved or reopened (pending) invitation is emailed; others need Send again", async () => {
  for (const status of ["sent", "failed", "expired"]) {
    const { deps, calls } = fake({}, { role: "staff", status });
    const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
    assertEquals([r.status, r.body.code, calls], [409, "RESEND_NEEDED", []], status);
  }
  const ok = fake({}, { role: "staff", status: "pending" });
  assertEquals((await sendInvitation(ok.deps, PLATFORM, "i1", { asPlatformAdmin: true })).status, 200);
});

// D-199 (owner, 5 Dec 2026): Send again from the business app is one request to staff-invite. Its checks, limits and
// re-dating run in the server step (zella_staff_invite_resend) right before the email, instead of the switch's second
// check; the step counts the email limits too, so nothing is counted here
Deno.test("D-199: Send again: the switch, then the server step with the email limits, then the email", async () => {
  const counted: string[] = [];
  const { deps, calls } = fake({ rateLimit: async (k) => { counted.push(k); return true; } }, { status: "expired", expires_at: "2026-10-01T00:00:00Z" });
  const r = await sendInvitation(deps, OWNER, "i1", true);
  assertEquals([r, calls, counted], [{ status: 200, body: { sent: true, existingAccount: false } },
    ["gate:u-owner", "resend:u-owner:3", "invite:person@example.com", "finalize:u-owner:u-new:false"], []]);
});

Deno.test("D-199: switched off between the press and the email: nothing sent, nothing changed or counted here", async () => {
  const counted: string[] = [];
  const { deps, calls } = fake({ rateLimit: async (k) => { counted.push(k); return true; },
    resendStep: async (_i, actor) => { calls.push(`resend:${actor}`); return "INVITE_EMAILS_OFF"; } });
  const r = await sendInvitation(deps, OWNER, "i1", true);
  assertEquals([r, calls, counted], [{ status: 200, body: { sent: false, emailsOff: true } }, ["gate:u-owner", "resend:u-owner"], []]);
});

Deno.test("D-199: the server step's refusals are said plainly and nothing is sent", async () => {
  for (const [code, status] of [["RESEND_TOO_SOON", 429], ["TOO_MANY_INVITES", 429], ["TOO_MANY_EMAILS", 429], ["NOT_ALLOWED", 403],
    ["ONLY_OWNER_CAN_INVITE_ADMIN", 403], ["CANNOT_RESEND", 409], ["NOT_FOUND", 404]] as const) {
    const { deps, calls } = fake({ resendStep: async () => code });
    const r = await sendInvitation(deps, OWNER, "i1", true);
    assertEquals([r.status, r.body.code, calls.filter((c) => c.startsWith("invite:") || c.startsWith("finalize"))], [status, code, []]);
  }
  const { deps } = fake({ resendStep: async () => { throw new Error("db down"); } });
  assertEquals((await sendInvitation(deps, OWNER, "i1", true)).status, 500);
});

// #704's closer and #705: the business app's Send again step (D-199) is never reached from the admin path
// D-199 and D-187 on the admin path (owner, 5 Dec 2026, relayed by main): the admin page's Send again is one request.
// The reopening (zella_admin_staff_invite_resend) is the server step right before the email, after the first switch
// check, and it reads the switch again under its lock; a switch turned off between the two changes nothing
Deno.test("platform Send again: the admin server step (it reads the switch under its lock) with the reason and the email limits, the switch once more, then the email", async () => {
  const counted: string[] = [];
  const { deps, calls } = fake({ rateLimit: async (k) => { counted.push(k); return true; } }, { role: "staff", status: "sent" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r, calls, counted], [{ status: 200, body: { sent: true, existingAccount: false } },
    ["admin-resend:u-zella-admin:b1:The owner asked us again:3", "live", "invite:person@example.com", "admin-finalize:u-zella-admin:u-new:false"], []]);
});

Deno.test("platform Send again while emails are off: the step says so, nothing sent, nothing changed or recorded (no dry run gate)", async () => {
  const { deps, calls } = fake({ adminResendStep: async (_i, actor) => { calls.push(`admin-resend:${actor}`); return "INVITE_EMAILS_OFF"; } }, { role: "staff", status: "expired" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r, calls], [{ status: 200, body: { sent: false, emailsOff: true } }, ["admin-resend:u-zella-admin"]]);
});

Deno.test("platform Send again: the step's refusal is said, nothing is emailed; a step that fails says nothing was sent", async () => {
  const no = fake({ adminResendStep: async () => "RESEND_TOO_SOON" }, { role: "staff", status: "sent" });
  const r = await sendInvitation(no.deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r.status, r.body.code, no.calls.some((c) => /^(invite|link|admin-finalize):/.test(c))], [409, "RESEND_TOO_SOON", false]);
  const down = fake({ adminResendStep: async () => { throw new Error("db down"); } }, { role: "staff", status: "sent" });
  const d = await sendInvitation(down.deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([d.status, down.calls.some((c) => /^(invite|link|admin-finalize):/.test(c))], [500, false]);
});

Deno.test("platform Send again needs a reason of 10 to 300 characters, checked before anything", async () => {
  for (const reason of [undefined, "short", "x".repeat(301)]) {
    const { deps, calls } = fake({}, { role: "staff", status: "sent" });
    const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason });
    assertEquals([r.status, r.body.code, calls], [400, "REASON_REQUIRED", []], String(reason));
  }
});

Deno.test("platform Send again: the business app's step is never used, and a business app invitation is refused first", async () => {
  const { deps, calls } = fake({ resendStep: async () => { calls.push("app-step"); return "ok"; } }, { role: "staff", status: "sent" });
  await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals(calls.includes("app-step"), false);
  const app = fake({ adminMade: async () => false }, { role: "staff", status: "sent" });
  const r = await sendInvitation(app.deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r.body.code, app.calls], ["NOT_ADMIN_INVITATION", []]);
});

// CodeAnt on #705: pending isn't proof of where an invitation came from; the admin path emails only one made on the
// admin business page (its staff_invited audit row by platform_admin), before any switch check, email or finalize
Deno.test("platform admin mode: a business app invitation is refused before anything (NOT_ADMIN_INVITATION)", async () => {
  const { deps, calls } = fake({ adminMade: async (i) => { calls.push(`origin:${i}`); return false; } }, { role: "staff" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.status, r.body.code, calls], [409, "NOT_ADMIN_INVITATION", ["origin:i1"]]);
});

Deno.test("platform admin mode: an origin that can't be read sends nothing (fails closed)", async () => {
  const { deps, calls } = fake({ adminMade: async () => { throw new Error("down"); } }, { role: "staff" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.status, r.body.code, calls], [503, "ORIGIN_UNKNOWN", []]);
});

// CodeAnt on #705: the switch stays in force until the email is handed to Auth. Turned off after the step: no email
// (the invitation stays reopened, saved and not emailed; nothing reaches the real world while the switch is off, NN-3)
Deno.test("platform Send again: switched off after the step, before Auth: no email, no finalize", async () => {
  const { deps, calls } = fake({ emailsLive: async () => { calls.push("live"); return false; } }, { role: "staff", status: "sent" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r, calls.filter((c) => /^(invite|link|admin-finalize|fail):/.test(c))], [{ status: 200, body: { sent: false, emailsOff: true } }, []]);
});

Deno.test("platform Send again: a switch that can't be read after the step sends nothing (fails closed)", async () => {
  const { deps, calls } = fake({ emailsLive: async () => { throw new Error("down"); } }, { role: "staff", status: "sent" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r.status, r.body.code, calls.filter((c) => /^(invite|link|admin-finalize|fail):/.test(c))], [503, "EMAIL_SWITCH_UNKNOWN", []]);
});

// CodeAnt on #705: on the admin path the payment stop is checked before any email limit is counted, so a paused or
// unreadable stop counts nothing; it is read once more, recording nothing, right before Auth
Deno.test("platform first send: a paused or unreadable payment stop counts no email limit", async () => {
  for (const stop of [async () => true, async () => { throw new Error("down"); }]) {
    const counted: string[] = [];
    const { deps } = fake({ paymentStopEnforced: stop, adminSendStep: async (_i, _a, l) => { counted.push(...l.map((x) => x[0])); return "ok"; } }, { role: "staff" });
    const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
    assertEquals([r.status >= 400, counted], [true, []]);
  }
});

Deno.test("platform first send: the stop is recorded once, before the limits, and read again without recording before Auth", async () => {
  const seen: string[] = [];
  const { deps } = fake({ paymentStopEnforced: async (_b, record) => { seen.push(record === false ? "read" : "note"); return false; },
    adminSendStep: async () => { seen.push("limits"); return "ok"; } }, { role: "staff" });
  assertEquals((await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true })).status, 200);
  assertEquals(seen, ["note", "read", "limits", "read"]);
});

// CodeAnt on #705: the step can wait on locks, so the payment stop is read once more after it, right before Auth
Deno.test("platform Send again: a payment stop that begins during the step sends no email", async () => {
  let reads = 0;
  const { deps, calls } = fake({ paymentStopEnforced: async () => { reads += 1; return reads > 1; } }, { role: "staff", status: "sent" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r.status, r.body.code, calls.filter((c) => /^(invite|link|admin-finalize|fail):/.test(c))], [409, "PAUSED_FOR_PAYMENT", []]);
  assertEquals(calls.some((c) => c.startsWith("admin-resend:")), true);
});

// CodeAnt on #705: the step can wait on locks, so whether the person is an owner or Admin of the business is asked
// once more right before Auth; one who became one meanwhile gets no email
Deno.test("platform Send again: someone who became an owner or Admin during the step gets no email", async () => {
  let asks = 0;
  const { deps, calls } = fake({
    findUser: async () => ({ id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01T00:00:00Z" }),
    protectedMember: async () => { asks += 1; return asks > 1; },
  }, { role: "staff", status: "sent" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
  assertEquals([r.status, r.body.code, asks, calls.filter((c) => /^(invite|link|admin-finalize|fail):/.test(c))], [409, "MEMBER_ROLE_PROTECTED", 2, []]);
});

Deno.test("platform first send: the owner or Admin check is asked again right before Auth too", async () => {
  let asks = 0;
  const { deps, calls } = fake({
    findUser: async () => ({ id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01T00:00:00Z" }),
    protectedMember: async () => { asks += 1; return asks > 1; },
  }, { role: "staff" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.body.code, calls.filter((c) => /^(invite|link|admin-finalize|fail):/.test(c))], ["MEMBER_ROLE_PROTECTED", []]);
});

// CodeAnt on #705, D-187: before the admin Send again's step nothing is written, so a lookup that fails there leaves
// the invitation as it is (no "failed" recorded); the step decides, under the switch's lock
Deno.test("platform Send again: a lookup that fails before the step changes nothing (no failure recorded)", async () => {
  for (const over of [{ findUser: async () => { throw new Error("auth down"); } },
    { isActiveMember: async () => { throw new Error("db down"); } },
    { protectedMember: async () => { throw new Error("db down"); } }]) {
    const { deps, calls } = fake({ findUser: async () => ({ id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01T00:00:00Z" }), ...over }, { role: "staff", status: "sent" });
    const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" });
    assertEquals([r.status, r.body.code, calls.filter((c) => /^(fail|admin-resend|invite|link|admin-finalize):/.test(c))], [503, "LOOKUP_FAILED", []]);
  }
});

// CodeAnt on #705: on the admin path the switch is the last thing read before Auth (after the payment stop and the
// owner or Admin rechecks), and a first send counts its email limits only after every check that can still refuse
Deno.test("platform Send again: the switch is read last, after the payment stop and owner or Admin rechecks", async () => {
  const seen: string[] = [];
  const { deps } = fake({
    findUser: async () => ({ id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01T00:00:00Z" }),
    adminResendStep: async () => { seen.push("step"); return "ok"; },
    paymentStopEnforced: async () => { seen.push("stop"); return false; },
    protectedMember: async () => { seen.push("protected"); return false; },
    emailsLive: async () => { seen.push("live"); return true; },
    sendSignInLink: async () => { seen.push("email"); },
  }, { role: "staff", status: "sent" });
  assertEquals((await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true, resend: true, reason: "The owner asked us again" })).status, 200);
  assertEquals(seen.slice(seen.indexOf("step")), ["step", "stop", "protected", "live", "email"]);
});

Deno.test("platform first send: a payment stop that begins during the lookups counts no email limit", async () => {
  let reads = 0; const counted: string[] = [];
  const { deps } = fake({ paymentStopEnforced: async () => { reads += 1; return reads > 1; },
    adminSendStep: async (_i, _a, l) => { counted.push(...l.map((x) => x[0])); return "ok"; } }, { role: "staff" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.body.code, counted], ["PAUSED_FOR_PAYMENT", []]);
});

// CodeAnt on #705: on an admin first send the payment stop, the owner or Admin check and the switch are the last
// reads before Auth, after the email limits; a stop or a role that changes while the limits are counted sends nothing
Deno.test("platform first send: a payment stop that begins while the limits are counted sends no email", async () => {
  let on = false;
  const { deps, calls } = fake({ adminSendStep: async () => { on = true; return "ok"; }, paymentStopEnforced: async () => on }, { role: "staff" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.body.code, calls.filter((c) => /^(invite|link|admin-finalize):/.test(c))], ["PAUSED_FOR_PAYMENT", []]);
});

Deno.test("platform first send: someone who becomes an owner or Admin while the limits are counted gets no email", async () => {
  let on = false;
  const { deps, calls } = fake({
    findUser: async () => ({ id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01T00:00:00Z" }),
    adminSendStep: async () => { on = true; return "ok"; }, protectedMember: async () => on,
  }, { role: "staff" });
  const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([r.body.code, calls.filter((c) => /^(invite|link|admin-finalize):/.test(c))], ["MEMBER_ROLE_PROTECTED", []]);
});

Deno.test("platform first send: limits, then the payment stop, the owner or Admin check and the switch, then the email", async () => {
  const seen: string[] = [];
  const { deps } = fake({
    findUser: async () => ({ id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01T00:00:00Z" }),
    adminSendStep: async () => { seen.push("limit"); return "ok"; },
    paymentStopEnforced: async (_b, record) => { seen.push(record === false ? "stop" : "note"); return false; },
    protectedMember: async () => { seen.push("protected"); return false; },
    emailGate: async () => { seen.push("gate"); return { live: true }; },
    sendSignInLink: async () => { seen.push("email"); },
  }, { role: "staff" });
  assertEquals((await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true })).status, 200);
  const tail = seen.slice(seen.lastIndexOf("limit"));
  assertEquals(tail, ["limit", "stop", "protected", "gate", "email"]);
});

// CodeAnt on #705: the admin first send counts its email limits in one server step (zella_admin_staff_invite_send_step),
// all or nothing, with the payment stop read again inside it; never one counter at a time
Deno.test("platform first send: the email limits are counted in one server step, never one by one", async () => {
  const counted: string[] = [];
  const { deps, calls } = fake({ rateLimit: async (k) => { counted.push(k); return true; } }, { role: "staff" });
  assertEquals((await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true })).status, 200);
  assertEquals([counted, calls.filter((c) => c.startsWith("admin-send:"))], [[], ["admin-send:u-zella-admin:3"]]);
});

Deno.test("platform first send: the step's refusals are said and nothing is emailed", async () => {
  for (const [code, status] of [["PAUSED_FOR_PAYMENT", 409], ["PAYMENT_STOP_UNKNOWN", 503], ["TOO_MANY_EMAILS", 429], ["CLOSED", 409]] as const) {
    const { deps, calls } = fake({ adminSendStep: async () => code }, { role: "staff" });
    const r = await sendInvitation(deps, PLATFORM, "i1", { asPlatformAdmin: true });
    assertEquals([r.status, r.body.code, calls.filter((c) => /^(invite|link|admin-finalize):/.test(c))], [status, code, []], code);
  }
  // a business cancelled since the invitation was saved (specialist on #705): said in the same words as before the step
  const closed = fake({ adminSendStep: async () => "BUSINESS_CLOSED" }, { role: "staff" });
  const rc = await sendInvitation(closed.deps, PLATFORM, "i1", { asPlatformAdmin: true });
  assertEquals([rc.status, rc.body.code, rc.body.error, closed.calls.filter((c) => /^(invite|link|admin-finalize):/.test(c))],
    [409, "BUSINESS_CLOSED", "This workspace is closed.", []]);
  const off = fake({ adminSendStep: async () => "INVITE_EMAILS_OFF" }, { role: "staff" });
  assertEquals(await sendInvitation(off.deps, PLATFORM, "i1", { asPlatformAdmin: true }), { status: 200, body: { sent: false, emailsOff: true } });
});

// CodeAnt nitpick on #705 (logic.ts:128): the finalizer checks the inviter's permission again after the email went out.
// Revoked meanwhile, it refuses and the invitation stays unbound (nobody can accept it): that refusal stays (a revoked
// inviter never completes an invitation), but the invitation is recorded as failed, so it shows as not usable and
// someone allowed can use Send again, and the answer says the email went out
Deno.test("a permission revoked after the email: the invitation is recorded failed and the answer says the email went out", async () => {
  for (const [who, mode, over] of [
    [PLATFORM, { asPlatformAdmin: true }, { finalizeAsPlatformAdmin: async () => "NOT_ALLOWED" }],
    [OWNER, {}, { finalize: async () => "NOT_ALLOWED" }],
  ] as const) {
    const { deps, calls } = fake(over as Partial<Deps>, { role: "manager" });
    const r = await sendInvitation(deps, who, "i1", mode);
    assertEquals([r.status, r.body.code], [403, "NOT_ALLOWED"], who);
    assertEquals(calls.filter((c) => c.startsWith("invite:")).length, 1, "the email went out");
    assertEquals(calls.filter((c) => c.startsWith("fail:")), ["fail:finalize refused: NOT_ALLOWED"], who);
    assertEquals(r.body.error, "The email went out, but your permission changed meanwhile, so the invitation wasn't finished and can't be accepted. It's marked failed: someone allowed to invite can use Send again.");
  }
});

Deno.test("any other finalize refusal after the email is recorded failed too; CLOSED and NOT_FOUND record nothing", async () => {
  for (const code of ["CLOSED", "NOT_FOUND"]) {
    const { deps, calls } = fake({ finalize: async () => code });
    await sendInvitation(deps, OWNER, "i1");
    assertEquals(calls.filter((c) => c.startsWith("fail:")), [], code);
  }
  for (const code of ["EXPIRED", "BUSINESS_CLOSED", "EMAIL_MISMATCH", "ALREADY_MEMBER", "WEIRD"]) {
    const { deps, calls } = fake({ finalize: async () => code });
    await sendInvitation(deps, OWNER, "i1");
    assertEquals(calls.filter((c) => c.startsWith("fail:")), [`fail:finalize refused: ${code}`], code);
  }
});
