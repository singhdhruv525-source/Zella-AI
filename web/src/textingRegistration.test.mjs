import { test } from "node:test";
import assert from "node:assert/strict";
import { canSendAgain, customerState, customerTextsFact, registrationLoadProblem, registrationView, requestOpenMessage, sendAgainError, sentAgainMessage, REGISTRATION_INTRO, SEND_AGAIN_CONFIRM } from "./textingRegistration.js";

// M10 "Fix the registration" (D-93): the business sees what the carriers said and taps "Send it again"; the Zella Voice
// team resubmits by hand. Never say it was resubmitted or approved unless Zella Voice recorded it.
test("owners and admins may ask; nobody else is offered the button", () => {
  assert.equal(canSendAgain("owner"), true);
  assert.equal(canSendAgain("admin"), true);
  for (const r of ["manager", "staff", "viewer", "", null, undefined]) assert.equal(canSendAgain(r), false);
});
test("every state has words; no row means not started", () => {
  assert.equal(registrationView(null).label, "Not started");
  assert.equal(registrationView({ status: "not_started" }).label, "Not started");
  assert.equal(registrationView({ status: "submitted", submitted_at: "2026-12-01T10:00:00Z" }).label, "Waiting for the carriers");
  assert.equal(registrationView({ status: "approved", approved_at: "2026-12-02T10:00:00Z" }).label, "Approved");
  assert.equal(registrationView({ status: "weird" }).label, "Unknown");
});
test("needs a change: the carriers' words, and whether a request is already with Zella Voice", () => {
  const open = registrationView({ status: "rejected", rejected_at: "2026-12-03T10:00:00Z", rejection_reason: "Add opt out wording", fix_requested_at: "2026-12-04T10:00:00Z", fix_requested_for: "2026-12-03T10:00:00Z", rejection_seq: 1, fix_requested_seq: 1 });
  assert.deepEqual([open.label, open.carriersSaid, open.requestOpen], ["Needs a change", "Add opt out wording", true]);
  const older = registrationView({ status: "rejected", rejected_at: "2026-12-05T10:00:00Z", rejection_reason: "Still missing", fix_requested_at: "2026-12-04T10:00:00Z", fix_requested_for: "2026-12-03T10:00:00Z" });
  assert.equal(older.requestOpen, false);
  assert.equal(registrationView({ status: "rejected", rejected_at: "2026-12-05T10:00:00Z", rejection_reason: "x" }).requestOpen, false);
});
test("success words follow what the server changed; never 'resubmitted' (UX-2, NN-11)", () => {
  assert.equal(sentAgainMessage({ changed: true }), "Sent to Zella Voice. The team will resubmit it to the carriers. The result shows here.");
  assert.equal(sentAgainMessage({ changed: false }), "Zella Voice already has your request. Nothing changed.");
  for (const r of [sentAgainMessage({ changed: true }), sentAgainMessage({ changed: false })]) assert.doesNotMatch(r, /resubmitted|approved/i);
  assert.throws(() => sentAgainMessage(null));
});
test("refusals say what happened and that nothing changed (UX-10)", () => {
  assert.match(sendAgainError({ message: "NOT_ALLOWED" }), /owner or admin.*Nothing changed/);
  assert.match(sendAgainError({ message: "NOT_REJECTED" }), /doesn't need a change.*Nothing changed/);
  assert.match(sendAgainError({ message: "MFA_REQUIRED" }), /authenticator app.*Nothing changed/);
  assert.match(sendAgainError({ message: "Failed to fetch" }), /don't know whether your request reached/);
});
test("a failed load is never 'not started'", () => {
  assert.equal(registrationLoadProblem({ code: "42P01" }).kind, "not_applied");
  assert.equal(registrationLoadProblem({ code: "PGRST205" }).kind, "not_applied");
  assert.equal(registrationLoadProblem({ code: "42703", message: "column texting_registrations.fix_requested_at does not exist" }).kind, "not_applied");
  assert.equal(registrationLoadProblem({ message: "boom" }).kind, "error");
  assert.match(registrationLoadProblem({ message: "boom" }).text, /can't say where your texting registration is/);
});

// CodeAnt (PR #276): the database keeps microseconds; JavaScript dates keep milliseconds. The rejection a request names
// must be the very same instant, to the microsecond, so a newer rejection in the same millisecond is not answered.
test("a request answers its rejection only when the two are the same instant, to the microsecond", () => {
  const view = (forTs, rej) => registrationView({ status: "rejected", rejection_reason: "x", rejected_at: rej, fix_requested_at: "2026-12-05T10:00:01Z", fix_requested_for: forTs, rejection_seq: 1, fix_requested_seq: 1 }).requestOpen;
  assert.equal(view("2026-12-05T10:00:00.123400+00:00", "2026-12-05T10:00:00.123456+00:00"), false);
  assert.equal(view("2026-12-05T10:00:00.123456+00:00", "2026-12-05T10:00:00.123456+00:00"), true);
  assert.equal(view("2026-12-05T11:00:00.123456+01:00", "2026-12-05T10:00:00.123456+00:00"), true, "time zones are compared as instants");
  assert.equal(view(null, "2026-12-05T10:00:00Z"), false);
});

// CodeAnt (PR #276): an admin's rejection can carry a time older than the request it follows (its transaction started
// first); the request names the rejection it answers (fix_requested_for), so only that same rejection counts as answered.
test("a request is open only for the rejection it names, whatever the times", () => {
  const view = (row) => registrationView({ status: "rejected", rejection_reason: "x", rejection_seq: 1, fix_requested_seq: 1, ...row }).requestOpen;
  assert.equal(view({ rejected_at: "2026-12-05T10:00:00.123456+00:00", fix_requested_at: "2026-12-05T10:00:01Z", fix_requested_for: "2026-12-05T10:00:00.123456+00:00" }), true);
  assert.equal(view({ rejected_at: "2026-12-05T10:00:00.5+00:00", fix_requested_at: "2026-12-05T10:00:01Z", fix_requested_for: "2026-12-05T09:00:00Z" }), false,
    "a newer rejection, even with an older time than the request, is not answered");
  assert.equal(view({ rejected_at: "2026-12-05T10:00:00Z", fix_requested_at: null, fix_requested_for: null }), false);
});

// every member sees the open request, and it may have been another owner or admin who asked (CodeAnt P3 on #276): the
// words never say "You asked"
test("an open request names who may ask, never 'You'", () => {
  const m = requestOpenMessage("5 Dec 2026, 10:00");
  assert.equal(m, "An owner or admin asked Zella Voice to send it again on 5 Dec 2026, 10:00. The team will resubmit it to the carriers. The result shows here.");
  assert.doesNotMatch(m, /\bYou\b/);
});
test("the card shows the open request through requestOpenMessage", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("./settings/TextingRegistrationCard.jsx", import.meta.url), "utf8");
  assert.match(card, /requestOpenMessage\(when\(row\.fix_requested_at\)\)/);
  assert.doesNotMatch(card, /You asked/);
});

// CodeAnt on #276: until the carriers approve, customer texts are not sent at all (the sender gate skips them:
// sql/zella_texting_sender.sql, texting_registration_not_approved); nothing is redirected to the owner
test("the card says customer texts aren't sent before approval, never that they go to the owner instead", () => {
  for (const t of [REGISTRATION_INTRO, SEND_AGAIN_CONFIRM]) {
    assert.match(t, /texts to your customers aren't sent/i, t);
    assert.doesNotMatch(t, /only to you|go to you|sent to you|instead/i, t);
  }
});

// CodeAnt nitpick on #276: the steps are an ordered list and keep their visible numbers (a flex <li> loses its marker)
test("the card's numbered steps keep their numbers: no step item is a flex box", async () => {
  const { readFile } = await import("node:fs/promises");
  const css = await readFile(new URL("./settings/settings.css", import.meta.url), "utf8");
  const rules = [...css.matchAll(/\.zs-texting-steps li\s*\{([^}]*)\}/g)].map((m) => m[1]);
  assert.ok(rules.length > 0, "the step item rule exists");
  for (const r of rules) assert.doesNotMatch(r, /display:\s*(flex|grid|block)/, r);
});

// CodeAnt nitpick on #276: two rejections can carry the same time; the request names its rejection by number
// (rejection_seq), so a later rejection at the very same instant is not answered by an earlier request
test("a later rejection with the same time is not answered: the rejection's number decides", () => {
  const row = { status: "rejected", rejection_reason: "x", rejected_at: "2026-12-05T10:00:00Z", fix_requested_at: "2026-12-05T10:00:01Z", fix_requested_for: "2026-12-05T10:00:00Z" };
  assert.equal(registrationView({ ...row, rejection_seq: 2, fix_requested_seq: 1 }).requestOpen, false);
  assert.equal(registrationView({ ...row, rejection_seq: 2, fix_requested_seq: 2 }).requestOpen, true);
  assert.equal(registrationView({ ...row, rejection_seq: 2, fix_requested_seq: null }).requestOpen, false);
});

// CodeAnt on #276: a customer text goes only from the business's own active number AND an approved registration
// (sql/zella_texting_sender.sql zella_text_sender: no_own_number, texting_registration_not_approved). Otherwise it is
// skipped and the reason kept; nothing is redirected to the owner, and no notice to the owner is built yet (D-263).
// Every word the card shows about customer texts says exactly that.
const REDIRECT = /only to you|go(es)? to you|sent to you|instead|redirect|forward|to the owner|notif|we('ll| will) tell you/i;
test("approved without an active number: texts to customers are not sent, never 'allowed'", () => {
  const t = customerTextsFact("approved", false);
  assert.match(t, /aren't sent/i); assert.match(t, /no active Zella Voice number/i); assert.match(t, /skipped/i);
  assert.doesNotMatch(t, /allowed/i);
});
test("approved with an active number and texting switched on: sent from it; unknown number: never promised", () => {
  assert.equal(customerTextsFact("approved", true, true), "Sent from your own Zella Voice number, within your rules");
  const u = customerTextsFact("approved", null, true);
  assert.doesNotMatch(u, /^Sent from your own Zella Voice number, within/); assert.match(u, /only from your own active Zella Voice number/i);
});
// CodeAnt review of #276: the platform switch sms_live is off, so nothing is sent today. "Sent from your own Zella Voice
// number" is said only when the server says texting is switched on (texts_live) AND the business has an active number
// (NN-11); anything the card couldn't read is "couldn't check", never "no active number" (row security hides the
// numbers from a member who set up two step sign in and hasn't used it: zella_mfa_required)
const LIVE = [true, false, null], NUM = [true, false, null];
test("customer texts read as sent only when texting is switched on and the business has an active number", () => {
  for (const live of LIVE) for (const n of NUM) {
    const t = customerTextsFact("approved", n, live);
    if (live === true && n === true) assert.equal(t, "Sent from your own Zella Voice number, within your rules");
    else assert.doesNotMatch(t, /^Sent/i, `${n}/${live}: ${t}`);
  }
});
test("while texting is switched off (sms_live), an approved registration says texts aren't sent yet", () => {
  for (const n of [true, null]) {
    const t = customerTextsFact("approved", n, false);
    assert.match(t, /^Not sent yet: Zella Voice hasn't switched texting on\./, t); assert.match(t, /only from your own active Zella Voice number/i, t);
  }
  // no number is still the reason given when it is known, switch on or off
  for (const live of LIVE) assert.match(customerTextsFact("approved", false, live), /no active Zella Voice number/i);
});
test("an unread number or switch is 'couldn't check', never 'no active number' and never 'sent'", () => {
  for (const [n, live] of [[null, null], [null, true], [true, null]]) {
    const t = customerTextsFact("approved", n, live);
    assert.doesNotMatch(t, /no active Zella Voice number|^Sent/i, t); assert.match(t, /couldn't check/i, t);
  }
});
test("customerState reads only the server's yes or no; an error or anything else is unknown", () => {
  assert.deepEqual(customerState({ data: { has_active_number: true, texts_live: false }, error: null }), { hasNumber: true, live: false });
  assert.deepEqual(customerState({ data: { has_active_number: false, texts_live: true }, error: null }), { hasNumber: false, live: true });
  const unknown = { hasNumber: null, live: null };
  assert.deepEqual(customerState({ data: null, error: { code: "P0001", message: "MFA_REQUIRED" } }), unknown);
  assert.deepEqual(customerState({ data: { has_active_number: false, texts_live: false }, error: { message: "boom" } }), unknown);
  assert.deepEqual(customerState({ data: null, error: null }), unknown);
  assert.deepEqual(customerState({ data: [], error: null }), unknown);
  assert.deepEqual(customerState({ data: { has_active_number: "false", texts_live: 0 }, error: null }), unknown);
  assert.deepEqual(customerState(undefined), unknown);
});
test("the card asks the server, never reads business_phone_numbers through row security", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("./settings/TextingRegistrationCard.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(card, /business_phone_numbers"\)/);
  assert.match(card, /rpc\("zella_texting_customer_state", \{ p_business: businessId \}\)/);
  assert.match(card, /customerState\(/);
  assert.match(card, /customerTextsFact\(v\.status, row\.has_number \?\? null, row\.texts_live \?\? null\)/);
});
test("before approval: texts to customers are skipped with the reason kept, sent to no one", () => {
  for (const st of ["submitted", "rejected", "not_started"]) for (const n of [true, false, null]) for (const live of [true, false, null]) {
    const t = customerTextsFact(st, n, live);
    assert.match(t, /aren't sent/i, st); assert.match(t, /skipped/i, st); assert.match(t, /reason is kept/i, st);
  }
});
test("no text on the card implies customer texts go somewhere else", async () => {
  const { readFileSync } = await import("node:fs");
  const all = [REGISTRATION_INTRO, SEND_AGAIN_CONFIRM, ...["approved", "submitted", "rejected", "not_started"].flatMap((st) => [true, false, null].flatMap((n) => [true, false, null].map((live) => customerTextsFact(st, n, live))))];
  for (const t of all) { assert.doesNotMatch(t, REDIRECT, t); }
  assert.match(REGISTRATION_INTRO, /aren't sent to anyone/i); assert.match(SEND_AGAIN_CONFIRM, /aren't sent to anyone/i);
  for (const t of [REGISTRATION_INTRO, SEND_AGAIN_CONFIRM]) assert.match(t, /reason is kept/i, t);
  const card = readFileSync(new URL("./settings/TextingRegistrationCard.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(card, /Allowed, within your rules|"Not yet"/);
  assert.match(card, /customerTextsFact\(/);
});
