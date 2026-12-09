// deno test --no-lock web/supabase/functions/owner-provision-business/owner_invite_test.ts   (no network)
import { assertEquals } from "jsr:@std/assert@1";
import { finishPlan, setupProblems } from "./owner_invite.ts";

const inv = (id: string, status: string, role: string, created: string, extra = {}) =>
  ({ id, email: `${id}@x.test`, owner_name: id, status, role, created_at: created, ...extra });

Deno.test("finish plan for every invitation state", () => {
  const now = new Date("2026-11-04T12:00:00Z");
  assertEquals(finishPlan(null, now).kind, "missing");
  assertEquals(finishPlan(inv("x", "revoked", "owner", ""), now).kind, "revoked");
  assertEquals(finishPlan(inv("x", "accepted", "owner", ""), now).kind, "accepted");
  assertEquals(finishPlan(inv("x", "expired", "owner", ""), now).kind, "send");   // open: may be sent again
  assertEquals(finishPlan(inv("x", "sent", "owner", "", { expires_at: "2026-11-01T00:00:00Z" }), now).kind, "expired");
  assertEquals(finishPlan(inv("x", "sent", "owner", "", { expires_at: "2026-11-10T00:00:00Z" }), now).kind, "sent");
  assertEquals(finishPlan(inv("x", "pending", "owner", ""), now).kind, "send");
  assertEquals(finishPlan(inv("x", "failed", "owner", ""), now).kind, "send");
});

Deno.test("server-side required setup", () => {
  assertEquals(setupProblems({ name: "Glow", industryId: "i", openDays: 1, documentsReady: true, documentsMissing: [], planSaved: true, fallbackSaved: true }), []);
  assertEquals(setupProblems({ name: " ", industryId: null, openDays: 0, documentsReady: false, documentsMissing: ["photo_id"], planSaved: false, fallbackSaved: false }).length, 6);
});

// A fake world for finishSetupWith: one owner invitation, counts of emails and activations.
import { finishSetupWith, type FinishDeps } from "./owner_invite.ts";
function world(status: string, opts: { sendFails?: boolean; extra?: Partial<FinishDeps>; docs?: boolean; openDays?: number; expires?: string; plan?: boolean; fallback?: string | null; appUrl?: boolean; lastError?: string } = {}) {
  const st = { inv: { id: "i1", email: "owner@x.test", owner_name: "O", status, role: "owner", expires_at: opts.expires ?? null, auth_user_id: null as string | null,
    last_error: (opts.lastError ?? null) as string | null, updated_at: "2026-11-01T09:00:00.000Z" as string | null },
    emails: 0, activated: 0 };
  const deps: FinishDeps = {
    business: () => Promise.resolve({ name: "Glow", industry_id: "ind", cancelled_at: null }),
    ownerInvitation: () => Promise.resolve({ ...st.inv }),
    documents: () => Promise.resolve({ ready: opts.docs ?? true, missing: opts.docs === false ? ["photo_id"] : [] }),
    openDays: () => Promise.resolve(opts.openDays ?? 5),
    planSaved: () => Promise.resolve(opts.plan ?? true),
    fallbackNumber: () => Promise.resolve(opts.fallback === undefined ? "+15550103000" : opts.fallback),
    // the database's rule, asked again right before the email: the same saved number unless a test says otherwise
    fallbackAtSend: () => Promise.resolve(opts.fallback === undefined ? "+15550103000" : opts.fallback),
    appUrlSet: () => opts.appUrl ?? true,
    // as the real claim: status sent, last_error cleared, updated_at now
    claim: (_id) => { const ok = ["pending", "failed", "expired"].includes(st.inv.status); if (ok) { st.inv.status = "sent"; st.inv.last_error = null; st.inv.updated_at = "2026-11-04T12:00:00.000Z"; } return Promise.resolve(ok); },
    sendInvite: async () => { st.emails++; await new Promise((r) => setTimeout(r, 5)); return opts.sendFails ? { error: "smtp down" } : { userId: "u1" }; },
    release: (_id, _r) => { if (st.inv.status === "sent" && !st.inv.auth_user_id) st.inv.status = "failed"; return Promise.resolve(); },
    unclaim: (_id, back) => { if (st.inv.status === "sent" && !st.inv.auth_user_id) Object.assign(st.inv, back); return Promise.resolve(); },
    recordSent: (_id, uid) => { st.inv.auth_user_id = uid; return Promise.resolve(null); },
    activate: () => { st.activated++; return Promise.resolve(); },
    emailGate: () => Promise.resolve({ live: true }),
    now: () => new Date("2026-11-04T12:00:00Z"),
    ...opts.extra,
  };
  return { st, deps };
}
const rejects = async (p: Promise<unknown>) => { try { await p; return null; } catch (e) { return e as { status: number; message: string }; } };

Deno.test("finish: pending sends once and activates; already sent/accepted send nothing", async () => {
  const w = world("pending");
  assertEquals((await finishSetupWith(w.deps)).invitationStatus, "sent");
  assertEquals([w.st.emails, w.st.activated, w.st.inv.status], [1, 1, "sent"]);
  // a retry after success sends nothing more
  assertEquals((await finishSetupWith(w.deps)).invitationStatus, "sent");
  assertEquals(w.st.emails, 1);
  const a = world("accepted"); await finishSetupWith(a.deps); assertEquals([a.st.emails, a.st.activated], [0, 1]);
});

Deno.test("finish: two clicks at once send one email; the second is told it's already running", async () => {
  const w = world("pending");
  const [r1, r2] = await Promise.allSettled([finishSetupWith(w.deps), finishSetupWith(w.deps)]);
  assertEquals(w.st.emails, 1);
  assertEquals([r1.status, r2.status].sort(), ["fulfilled", "rejected"]);
});

Deno.test("finish: email failure is not reported as finished, nothing activated, Retry sends again", async () => {
  const w = world("pending", { sendFails: true });
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, r.invitationStatus, w.st.activated, w.st.inv.status], [false, "failed", 0, "failed"]);
  const ok = world("failed");
  assertEquals((await finishSetupWith(ok.deps)).completed, true);
});

Deno.test("finish: revoked, expired, missing invitation and missing required setup stop before any email", async () => {
  for (const [status, code, expires] of [["revoked", 409, null], ["sent", 409, "2026-11-01T00:00:00Z"]] as const) {
    const w = world(status, { expires: expires ?? undefined });
    assertEquals((await rejects(finishSetupWith(w.deps)))?.status, code, status);
    assertEquals([w.st.emails, w.st.activated], [0, 0]);
  }
  const none = world("pending", { extra: { ownerInvitation: () => Promise.resolve(null) } });
  assertEquals((await rejects(finishSetupWith(none.deps)))?.status, 400);
  for (const opts of [{ docs: false }, { openDays: 0 }, { plan: false }, { fallback: null }, { fallback: "5550103000" }, { fallback: "+0123456789" }]) {
    const w = world("pending", opts);
    const e = await rejects(finishSetupWith(w.deps));
    assertEquals([e?.status, w.st.emails, w.st.activated], [400, 0, 0]);
  }
});

Deno.test("finish: cancelled while the email was going out: not completed, nothing activated", async () => {
  const w = world("pending", { extra: { recordSent: () => Promise.resolve("closed" as const) } });
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, r.invitationStatus, w.st.activated], [false, "closed", 0]);
});

Deno.test("finish: thrown email error releases the claim", async () => {
  let released = "";
  const w = world("pending", { extra: { sendInvite: async () => { throw new Error("network down"); } } });
  const release = w.deps.release;
  w.deps.release = async (id, reason) => { released = reason; await release(id, reason); };
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, r.invitationStatus, w.st.inv.status, w.st.activated], [false, "failed", "failed", 0]);
  assertEquals(r.invitationError, "Try again in a moment.");
  assertEquals(released, r.invitationError);
});

import { APP_URL_MISSING, appUrlUsable } from "./owner_invite.ts";

Deno.test("BIZ-01: with no app address nothing is claimed, sent or activated, and the invitation is unchanged", async () => {
  for (const status of ["pending", "failed"]) {
    const w = world(status, { appUrl: false });
    const e = await rejects(finishSetupWith(w.deps));
    assertEquals([e?.status, e?.message], [503, APP_URL_MISSING]);
    assertEquals([w.st.emails, w.st.activated, w.st.inv.status], [0, 0, status]);
  }
  // nothing to send (already sent or accepted): finishing still works without the address
  const a = world("accepted", { appUrl: false });
  assertEquals((await finishSetupWith(a.deps)).completed, true);
});

Deno.test("BIZ-01: only a real public address counts", () => {
  assertEquals(appUrlUsable(undefined), null);
  assertEquals(appUrlUsable(""), null);
  assertEquals(appUrlUsable("   "), null);
  assertEquals(appUrlUsable("not a url"), null);
  assertEquals(appUrlUsable("http://app.example.com"), null);      // plain http only for localhost
  assertEquals(appUrlUsable("https://app.example.com/"), "https://app.example.com");
  assertEquals(appUrlUsable("http://localhost:5199"), "http://localhost:5199");
});

Deno.test("BIZ-02: an owner who already has an account is linked and told to sign in", async () => {
  const w = world("pending", { extra: { sendInvite: async () => { (w as { st: { emails: number } }).st.emails++; return { userId: "existing-user", existingAccount: true }; } } });
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, r.invitationStatus, (r as { existingAccount?: boolean }).existingAccount], [true, "sent", true]);
  assertEquals([w.st.emails, w.st.activated, w.st.inv.auth_user_id], [1, 1, "existing-user"]);
});

// BIZ-06: a suspended business can't be finished; a suspension that lands mid finish wins and is reported.
Deno.test("finish: a suspended business is refused before any claim or email", async () => {
  let claimed = 0;
  const w = world("pending", { extra: {
    business: () => Promise.resolve({ name: "Glow", industry_id: "ind", cancelled_at: null, suspended_at: "2026-11-04T10:00:00Z" }),
    claim: () => { claimed++; return Promise.resolve(true); },
  } });
  const e = await rejects(finishSetupWith(w.deps));
  assertEquals(e?.status, 409);
  assertEquals(e?.message.includes("suspended"), true);
  assertEquals([claimed, w.st.emails, w.st.activated, w.st.inv.status], [0, 0, 0, "pending"]);
});

Deno.test("finish: suspended while the invitation was going out leaves the workspace off, with a warning", async () => {
  const w = world("pending", { extra: { activate: () => Promise.resolve(false) } });
  const out = await finishSetupWith(w.deps);
  assertEquals(out.completed, false);
  assertEquals(out.invitationStatus, "sent");
  const warning = (out as { warning?: string }).warning ?? "";
  assertEquals(warning.includes("suspended"), true);
  const ok = await finishSetupWith(world("accepted").deps);
  assertEquals(ok.completed, true);
});

// #169 rebuild R6 (D-113, D-145): the owner's invitation asks the live switch auth_invite_emails_live first (NN-3, ARC-8).
// While it is off, Finish setup still finishes and turns the business on; the invitation stays saved as it was (never
// marked sent), the gate records the dry run, and the answer says it wasn't emailed.
import { EMAIL_SWITCH_UNKNOWN, askEmailGate } from "./owner_invite.ts";

Deno.test("D-145: emails off: finished and active, nothing claimed or sent, the invitation stays pending", async () => {
  const asked: string[] = [];
  let claimed = 0;
  const w = world("pending", { appUrl: false, extra: {
    emailGate: (id) => { asked.push(id); return Promise.resolve({ live: false }); },
    claim: () => { claimed++; return Promise.resolve(true); },
  } });
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, r.invitationStatus, (r as { emailsOff?: boolean }).emailsOff], [true, "pending", true]);
  assertEquals([asked, claimed, w.st.emails, w.st.activated, w.st.inv.status], [["i1"], 0, 0, 1, "pending"]);
  // a failed invitation stays failed, never shown as sent
  const f = world("failed", { extra: { emailGate: () => Promise.resolve({ live: false }) } });
  const rf = await finishSetupWith(f.deps);
  assertEquals([rf.completed, rf.invitationStatus, f.st.emails, f.st.inv.status], [true, "failed", 0, "failed"]);
});

Deno.test("D-145: a switch that can't be read sends nothing and changes nothing (fails closed)", async () => {
  for (const gate of [() => Promise.reject(new Error("function missing")), () => Promise.resolve({ live: "yes" }), () => Promise.resolve(null)]) {
    const w = world("pending", { extra: { emailGate: gate as FinishDeps["emailGate"] } });
    const e = await rejects(finishSetupWith(w.deps));
    assertEquals([e?.status, e?.message], [503, EMAIL_SWITCH_UNKNOWN]);
    assertEquals([w.st.emails, w.st.activated, w.st.inv.status], [0, 0, "pending"]);
  }
});

// D-145, and CodeAnt on #704: before the claim, and once more right before the email (the dispatch boundary)
Deno.test("D-145: emails on: the gate is asked before the claim and again before the email, which goes out as before", async () => {
  const order: string[] = [];
  const w = world("pending", { extra: {
    emailGate: () => { order.push("gate"); return Promise.resolve({ live: true }); },
    claim: () => { order.push("claim"); w.st.inv.status = "sent"; return Promise.resolve(true); },
    sendInvite: () => { order.push("email"); w.st.emails++; return Promise.resolve({ userId: "u1" }); },
  } });
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, r.invitationStatus, w.st.emails, order], [true, "sent", 1, ["gate", "claim", "gate", "email"]]);
});

Deno.test("D-145: nothing to send (sent or accepted): the switch isn't asked", async () => {
  for (const status of ["sent", "accepted"]) {
    let asked = 0;
    const w = world(status, { extra: { emailGate: () => { asked++; return Promise.resolve({ live: false }); } } });
    assertEquals([(await finishSetupWith(w.deps)).completed, asked], [true, 0]);
  }
});

Deno.test("askEmailGate: only a boolean live answer counts", async () => {
  assertEquals(await askEmailGate(() => Promise.resolve({ live: true })), "live");
  assertEquals(await askEmailGate(() => Promise.resolve({ live: false })), "off");
  for (const v of [null, {}, { live: "true" }, { live: 1 }, "live"]) assertEquals(await askEmailGate(() => Promise.resolve(v)), "unknown");
  assertEquals(await askEmailGate(() => Promise.reject(new Error("x"))), "unknown");
  assertEquals(await askEmailGate(() => { throw new Error("sync"); }), "unknown");
});

// UX writer S6 on #704: active voice, the same facts (BRD-2)
Deno.test("switch can't be checked: the words say nothing was emailed or changed", () => {
  assertEquals(EMAIL_SWITCH_UNKNOWN, "Zella Voice couldn't check whether invitation emails are on, so nothing was emailed or changed. Try again in a moment.");
});

// CodeAnt on #704 (P1): the switch once more right before the owner's email is handed to Auth (the dispatch boundary).
// Turned off after the first check: the claim is given back (the invitation as it was), nothing is emailed, and the
// finish goes on as with emails off; unreadable there: the claim is given back and nothing is sent (fails closed)
Deno.test("switched off between the first check and the email: claim given back, nothing sent, finished as emails off", async () => {
  let asks = 0;
  const w = world("pending", { extra: { emailGate: () => { asks++; return Promise.resolve({ live: asks === 1 }); } } });
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, r.invitationStatus, (r as { emailsOff?: boolean }).emailsOff], [true, "pending", true]);
  assertEquals([asks, w.st.emails, w.st.inv.status, w.st.activated], [2, 0, "pending", 1]);
  const f = world("failed", { extra: { emailGate: () => { asks++; return Promise.resolve({ live: asks % 2 === 1 }); } } });
  asks = 0;
  const rf = await finishSetupWith(f.deps);
  assertEquals([rf.invitationStatus, f.st.emails, f.st.inv.status], ["failed", 0, "failed"]);
});

Deno.test("the switch can't be read at the final check: claim given back, nothing sent", async () => {
  let asks = 0;
  const w = world("pending", { extra: { emailGate: () => { asks++; return asks === 1 ? Promise.resolve({ live: true }) : Promise.reject(new Error("down")); } } });
  let code = 0;
  try { await finishSetupWith(w.deps); } catch (e) { code = (e as { status?: number }).status ?? -1; }
  assertEquals([code, w.st.emails, w.st.inv.status, w.st.activated], [503, 0, "pending", 0]);
});

// CodeAnt on #704 (P2): giving the claim back restores the invitation as it was, its last error and updated_at too,
// so a failed invitation keeps its error details when this attempt changed nothing
Deno.test("switched off at the final check: a failed invitation keeps its status, last error and updated_at", async () => {
  let asks = 0;
  const w = world("failed", { lastError: "smtp down", extra: { emailGate: () => { asks++; return Promise.resolve({ live: asks === 1 }); } } });
  await finishSetupWith(w.deps);
  assertEquals([w.st.inv.status, w.st.inv.last_error, w.st.inv.updated_at, w.st.emails], ["failed", "smtp down", "2026-11-01T09:00:00.000Z", 0]);
});

// CodeAnt on #681 (903d3e47): the claim is committed before the email, which releases the fallback lock, so a Zella
// Voice number registered meanwhile (or a changed setup answer) can make the fallback number invalid. It is asked again,
// by the database's rule, right before the email: no longer valid, or unreadable, the claim is given back as it was,
// nothing is emailed and nothing is turned on.
import { FALLBACK_AT_SEND, FALLBACK_CHECK_FAILED } from "./owner_invite.ts";
Deno.test("D-228: finish: the fallback number is asked again after the claim, right before the email", async () => {
  const order: string[] = [];
  const w = world("pending", { extra: {
    emailGate: () => { order.push("gate"); return Promise.resolve({ live: true }); },
    claim: () => { order.push("claim"); w.st.inv.status = "sent"; return Promise.resolve(true); },
    fallbackAtSend: () => { order.push("fallback"); return Promise.resolve("+15550103000"); },
    sendInvite: () => { order.push("email"); w.st.emails++; return Promise.resolve({ userId: "u1" }); },
  } });
  const r = await finishSetupWith(w.deps);
  assertEquals([r.completed, w.st.emails, order], [true, 1, ["gate", "claim", "gate", "fallback", "email"]]);
});
Deno.test("D-228: finish: the fallback number turned invalid after the claim: claim given back, nothing emailed or turned on", async () => {
  const w = world("pending", { extra: { fallbackAtSend: () => Promise.resolve(null) } });
  const e = await rejects(finishSetupWith(w.deps));
  assertEquals([e?.status, e?.message], [409, FALLBACK_AT_SEND]);
  assertEquals([w.st.emails, w.st.activated, w.st.inv.status, w.st.inv.updated_at], [0, 0, "pending", "2026-11-01T09:00:00.000Z"]);
});
Deno.test("D-228: finish: the fallback number can't be read right before the email: claim given back, nothing emailed", async () => {
  const w = world("failed", { lastError: "smtp down", extra: { fallbackAtSend: () => Promise.reject(new Error("connection lost")) } });
  const e = await rejects(finishSetupWith(w.deps));
  assertEquals([e?.status, e?.message], [503, FALLBACK_CHECK_FAILED]);
  assertEquals([w.st.emails, w.st.activated, w.st.inv.status, w.st.inv.last_error], [0, 0, "failed", "smtp down"]);
});
