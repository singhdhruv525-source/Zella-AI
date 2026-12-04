// deno test web/supabase/functions/staff-invite/logic_test.ts   (fakes only: no Supabase, no email)
import { assertEquals } from "jsr:@std/assert@1";
import { type AuthUser, type Deps, type Invitation, sendInvitation } from "./logic.ts";

const OWNER = "u-owner", ADMIN = "u-admin";
function fake(over: Partial<Deps> = {}, inv: Partial<Invitation> = {}) {
  const calls: string[] = [];
  const released: string[] = [];   // the send claim's releases, kept apart from the email calls
  const invitation: Invitation = { id: "i1", business_id: "b1", email: "Person@Example.com", owner_name: "Pat", role: "staff", status: "pending", expires_at: null, ...inv };
  const deps: Deps = {
    mfaSatisfied: async () => true,
    getInvitation: async () => invitation,
    callerRole: async (_b, u) => (u === OWNER ? "owner" : u === ADMIN ? "admin" : null),
    businessOpen: async () => true,
    findUser: async () => null,
    isActiveMember: async () => false,
    inviteNewUser: async (email) => { calls.push(`invite:${email}`); return { id: "u-new", email }; },
    sendSignInLink: async (email) => { calls.push(`link:${email}`); },
    finalize: async (_i, actor, user, existing) => { calls.push(`finalize:${actor}:${user}:${existing}`); return "sent"; },
    fail: async (_i, e) => { calls.push(`fail:${e}`); return "failed"; },
    rateLimit: async () => true,
    emailGate: async () => ({ live: true, claim: "claim-1" }),   // the invitation email switch on, with the send claim
    releaseSend: async (_i, claim) => { released.push(`release:${claim}`); return true; },
    now: () => new Date("2026-11-04T12:00:00Z"),
    ...over,
  };
  return { deps, calls, released };
}

Deno.test("new person: invitation email, then atomic finalize", async () => {
  const { deps, calls } = fake();
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r, { status: 200, body: { sent: true, existingAccount: false } });
  assertEquals(calls, ["invite:person@example.com", "finalize:u-owner:u-new:false"]);
});

Deno.test("existing account (even one that signed in before) gets an email sign-in link, never a silent bind", async () => {
  const user: AuthUser = { id: "u-old", email: "person@example.com", email_confirmed_at: "2026-01-01", last_sign_in_at: "2026-11-01" };
  const { deps, calls } = fake({ findUser: async () => user });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.body, { sent: true, existingAccount: true });
  assertEquals(calls, ["link:person@example.com", "finalize:u-owner:u-old:true"]);
});

Deno.test("account that was only ever invited gets the invitation email again", async () => {
  const user: AuthUser = { id: "u-inv", email: "person@example.com", email_confirmed_at: null, last_sign_in_at: null };
  const { deps, calls } = fake({ findUser: async () => user, inviteNewUser: async (e) => { calls.push(`invite:${e}`); return user; } });
  await sendInvitation(deps, OWNER, "i1");
  assertEquals(calls, ["invite:person@example.com", "finalize:u-owner:u-inv:false"]);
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
  assertEquals(calls, ["fail:SMTP down"]);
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

Deno.test("the answer says whether the email went out, apart from whether the invitation was updated", async () => {
  // after the email: emailSent true, whether finalize throws or refuses
  const thrown = await sendInvitation(fake({ finalize: async () => { throw new Error("timeout"); } }).deps, OWNER, "i1");
  assertEquals([thrown.status, thrown.body.emailSent, thrown.body.existingAccount], [500, true, false]);
  const closed = await sendInvitation(fake({ finalize: async () => "CLOSED" }).deps, OWNER, "i1");
  assertEquals([closed.status, closed.body.code, closed.body.emailSent], [409, "CLOSED", true]);
  // before or during the email: no emailSent
  const down = await sendInvitation(fake({ inviteNewUser: async () => { throw new Error("SMTP down"); } }).deps, OWNER, "i1");
  assertEquals([down.status, down.body.emailSent], [502, undefined]);
  const refused = await sendInvitation(fake({ mfaSatisfied: async () => false }).deps, OWNER, "i1");
  assertEquals(refused.body.emailSent, undefined);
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
  assertEquals(calls, ["fail:query failed"]);
});

Deno.test("a session that has not finished two-step sign-in is refused before anything else", async () => {
  const { deps, calls } = fake({ mfaSatisfied: async () => false });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r, { status: 403, body: { error: "Finish two step sign in first, then try again.", code: "MFA_REQUIRED" } });
  assertEquals(calls, []);
});

Deno.test("an error checking two-step sign-in refuses (fails closed)", async () => {
  const { deps, calls } = fake({ mfaSatisfied: async () => { throw new Error("rpc down"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r.status, 403);
  assertEquals(calls, []);
});

Deno.test("invitation emails are capped: a minute between sends, and a counter that can't be checked refuses", async () => {
  const seen: string[] = [];
  const { deps, calls } = fake({ rateLimit: async (key) => { seen.push(key); return !key.includes(":invitation:i1:60"); } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals([r.status, r.body.code, calls], [429, "TOO_MANY_INVITES", []]);   // nothing sent, nothing changed
  assertEquals(seen, ["invite-email:invitation:i1:60"]);
  const busy = fake({ rateLimit: async (key) => !key.includes(":business:") });
  assertEquals((await sendInvitation(busy.deps, OWNER, "i1")).status, 429);
  const down = fake({ rateLimit: async () => { throw new Error("db down"); } });
  const d = await sendInvitation(down.deps, OWNER, "i1");
  assertEquals([d.status, down.calls], [429, []]);
});

Deno.test("a refused second send of a delivered invitation keeps it sent", async () => {
  const { deps, calls } = fake({ rateLimit: async () => false }, { status: "sent" });
  assertEquals([(await sendInvitation(deps, OWNER, "i1")).status, calls], [429, []]);
});

// A Zella Voice admin inviting for a business from the admin (owner-provision-business member_invite): the caller isn't a
// member, so the membership check is the database's instead (zella_admin_staff_invite_finalize, businesses.manage).
Deno.test("platform admin mode: no membership needed here, the database's finalize decides", async () => {
  const { deps, calls } = fake({ callerRole: async () => { throw new Error("membership must not be asked"); } });
  const r = await sendInvitation(deps, "u-platform", "i1", "platform_admin");
  assertEquals(r, { status: 200, body: { sent: true, existingAccount: false } });
  assertEquals(calls, ["invite:person@example.com", "finalize:u-platform:u-new:false"]);
});

Deno.test("platform admin mode keeps every other check: two step sign in, owner invitations, closed, expired, limits", async () => {
  const cases: [Partial<Deps>, Partial<Invitation>, number][] = [
    [{ mfaSatisfied: async () => false }, {}, 403],
    [{}, { role: "owner" }, 403],
    [{}, { status: "accepted" }, 409],
    [{}, { expires_at: "2026-11-01T00:00:00Z" }, 409],
    [{ businessOpen: async () => false }, {}, 409],
    [{ rateLimit: async () => false }, {}, 429],
  ];
  for (const [over, inv, status] of cases) {
    const { deps, calls } = fake(over, inv);
    const r = await sendInvitation(deps, "u-platform", "i1", "platform_admin");
    assertEquals(r.status, status, JSON.stringify(inv));
    assertEquals(calls, []);
  }
});

Deno.test("member mode is unchanged: a platform admin who isn't a member is refused", async () => {
  const { deps, calls } = fake();
  const r = await sendInvitation(deps, "u-platform", "i1");
  assertEquals(r.status, 403);
  assertEquals(calls, []);
});

// The invitation email live switch (sql/zella_invite_emails_switch.sql; NN-3, ARC-8): the database is asked before Auth.
Deno.test("switch off: no Auth call, no rate limit used, the invitation untouched, answered sent false switch_off", async () => {
  for (const mode of ["member", "platform_admin"] as const) {
    for (const existing of [false, true]) {
      let limits = 0;
      const asked: string[] = [];
      const { deps, calls } = fake({
        emailGate: async (id, actor) => { asked.push(`${id}:${actor}`); return { live: false }; },
        rateLimit: async () => { limits++; return true; },
        ...(existing ? { findUser: async () => ({ id: "u-old", email: "person@example.com", email_confirmed_at: "x", last_sign_in_at: "x" }) } : {}),
      });
      const caller = mode === "member" ? OWNER : "u-platform";
      const r = await sendInvitation(deps, caller, "i1", mode);
      assertEquals(r, { status: 200, body: { sent: false, reason: "switch_off" } }, `${mode} ${existing}`);
      assertEquals([calls, limits, asked], [[], 0, [`i1:${caller}`]], `${mode} ${existing}`);
    }
  }
});

Deno.test("switch on: the database is asked, then the email goes through Auth as before", async () => {
  const asked: string[] = [];
  const { deps, calls } = fake({ emailGate: async (id, actor) => { asked.push(`${id}:${actor}`); return { live: true, claim: "claim-1" }; } });
  const r = await sendInvitation(deps, OWNER, "i1");
  assertEquals(r, { status: 200, body: { sent: true, existingAccount: false } });
  assertEquals([asked, calls], [["i1:u-owner"], ["invite:person@example.com", "finalize:u-owner:u-new:false"]]);
});

Deno.test("a switch that can't be read sends nothing (fails closed)", async () => {
  const missing = fake({ emailGate: async () => { throw Object.assign(new Error("not installed"), { code: "NOT_INSTALLED" }); } });
  const m = await sendInvitation(missing.deps, OWNER, "i1");
  assertEquals([m.status, m.body.code, missing.calls], [503, "NOT_INSTALLED", []]);
  const down = fake({ emailGate: async () => { throw new Error("db down"); } });
  const d = await sendInvitation(down.deps, OWNER, "i1");
  assertEquals([d.status, d.body.code, down.calls], [503, "EMAIL_SWITCH_UNAVAILABLE", []]);
});

Deno.test("the switch is asked only for a request that passed every check (no dry run for a refused one)", async () => {
  for (const [over, inv] of [[{ mfaSatisfied: async () => false }, {}], [{}, { status: "accepted" }], [{ businessOpen: async () => false }, {}]] as [Partial<Deps>, Partial<Invitation>][]) {
    let asked = 0;
    const { deps } = fake({ ...over, emailGate: async () => { asked++; return { live: false }; } }, inv);
    const r = await sendInvitation(deps, OWNER, "i1");
    assertEquals([r.status >= 400, asked], [true, 0], JSON.stringify(inv));
  }
});

// Owner decision of 3 Dec 2026 (PR #169 review): "sent" is recorded only after a real send. The finalizer runs only after
// the email call returned, and a finalizer that answers SWITCH_OFF (the switch went off during the send) is said as
// "the email went out but the invitation couldn't be updated", never as sent.
Deno.test("the invitation is marked sent only after the email call returned, and SWITCH_OFF is never reported as sent", async () => {
  const order: string[] = [];
  const f = fake({ inviteNewUser: async () => { order.push("email"); return { id: "u-new", email: "new@example.com" } as never; },
    finalize: async () => { order.push("finalize"); return "sent"; } });
  const ok = await sendInvitation(f.deps, OWNER, "i1", "platform_admin");
  assertEquals([ok.status, ok.body.sent, order], [200, true, ["email", "finalize"]]);
  const fails: string[] = [];
  const failing = fake({ inviteNewUser: async () => { throw new Error("auth down"); }, finalize: async () => { fails.push("finalize"); return "sent"; } });
  const bad = await sendInvitation(failing.deps, OWNER, "i1", "platform_admin");
  assertEquals([bad.status >= 400, fails], [true, []]);
  const off = fake({ finalize: async () => "SWITCH_OFF" });
  const r = await sendInvitation(off.deps, OWNER, "i1", "platform_admin");
  assertEquals([r.status, r.body.code, r.body.emailSent], [409, "SWITCH_OFF", true]);
});

// Owner decision of 4 Dec 2026 (PR #169 review): the gate's send claim. A send of an invitation already in flight finds
// it busy and sends nothing; the sender always ends its own claim, whatever happened.
Deno.test("a send already in flight is refused as busy, with no email; the sender always releases its own claim", async () => {
  const busy = fake({ emailGate: async () => ({ live: true, busy: true }) });
  const b = await sendInvitation(busy.deps, OWNER, "i1");
  assertEquals([b.status, b.body.code, busy.calls], [409, "SEND_IN_PROGRESS", []]);
  assertEquals(busy.released, []);   // no claim of its own to release
  const ok = fake();
  await sendInvitation(ok.deps, OWNER, "i1");
  assertEquals(ok.released, ["release:claim-1"]);
  const limited = fake({ rateLimit: async () => false });
  const l = await sendInvitation(limited.deps, OWNER, "i1");
  assertEquals([l.status, limited.calls, limited.released], [429, [], ["release:claim-1"]]);
  const failing = fake({ inviteNewUser: async () => { throw new Error("auth down"); } });
  await sendInvitation(failing.deps, OWNER, "i1");
  assertEquals(failing.released, ["release:claim-1"]);
  const lost = fake({ releaseSend: async () => { throw new Error("db down"); } });
  const r = await sendInvitation(lost.deps, OWNER, "i1");
  assertEquals(r.status, 200);   // a release that fails is left to lapse (2 minutes); the send's answer stands
});
