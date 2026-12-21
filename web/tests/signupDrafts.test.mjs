// Signup drafts (D-348; sql/zella_signup_drafts.sql; ARCHITECTURE §10.21.16): the Drafts tab and "Continue this
// signup" words and rules (web/src/admin/signups/drafts.js), the business's "Filled in by Zella Voice" rows
// (signup/signupModel.js markRows), and the wiring read from the source (kit components, the server calls, the locked
// steps, the version sent with every save, no phone number in the list). node --test web/tests/signupDrafts.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  DRAFT_EMPTY, DRAFT_FILTERS, GROUPS, REMOVE_REASONS, STEP_LABELS, activityWords, changedElsewhere, chatChip, draftChips, draftFilterOf,
  draftRefusal, editKind, groupOf, stepLabel, stepState, stepWords,
} from "../src/admin/signups/drafts.js";
import { markRows, signupError } from "../src/signup/signupModel.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const sql = readFileSync(new URL("../../sql/zella_signup_drafts.sql", import.meta.url), "utf8");

test("the Signups page has three tabs, and the address keeps the tab", () => {
  assert.deepEqual(GROUPS.map((g) => g.label), ["Waiting for review", "Drafts", "Decided"]);
  assert.equal(groupOf("drafts"), "drafts");
  assert.equal(groupOf("changes"), "review");
  assert.equal(groupOf("declined"), "decided");
  assert.equal(groupOf(null), "review");
});

test("the drafts filters are the server's", () => {
  assert.deepEqual(DRAFT_FILTERS.map((f) => f.key), ["all", "chat", "not_paid", "held"]);
  for (const f of DRAFT_FILTERS) assert.match(sql, new RegExp(`'${f.key}'`));
  assert.equal(draftFilterOf("nope"), "all");
  for (const f of DRAFT_FILTERS) assert.equal(DRAFT_EMPTY[f.key].length, 2);
});

test("the step reached in words", () => {
  assert.equal(stepWords({ n: 4, of: 9 }), "Step 4 of 9, Teach Ava");
  assert.equal(stepWords({ n: 9 }), "Step 9 of 9, Setup");
  assert.equal(stepWords({ n: 12 }), "");
  assert.equal(stepWords(null), "");
});

test("the chat on a draft in words: waiting first, with the wait", () => {
  assert.deepEqual(chatChip({ status: "waiting", waiting_minutes: 6 }), { tone: "danger", label: "Waiting for a person, 6 min" });
  assert.deepEqual(chatChip({ status: "team", with: "Priya S." }), { tone: "info", label: "In chat with Priya S." });
  assert.equal(chatChip({ status: "assistant" }).label, "In chat with the assistant");
  assert.equal(chatChip(null), null);
});

test("a draft's chips: the hold, not paid, a reminder, the team's steps", () => {
  const z = "America/Chicago";
  const held = draftChips({ hold: { state: "held", deadline: "2026-12-27T18:00:00Z" } }, z).map((c) => c.label);
  assert.deepEqual(held, ["Card held", "Hold ends Dec 27"]);
  assert.equal(draftChips({ hold: { state: "ending", deadline: "2026-12-23T18:00:00Z" } }, z)[1].tone, "warning");
  assert.deepEqual(draftChips({ not_paid: true, reminder_sent_at: "2026-12-20T10:00:00Z", team_steps: 2 }, z).map((c) => c.label),
    ["Not paid", "Reminder sent", "2 steps by Zella Voice"]);
  assert.deepEqual(draftChips({ team_steps: 1 }, z).map((c) => c.label), ["1 step by Zella Voice"]);
  assert.deepEqual(draftChips({}, z), []);
});

test("each step: who did it, and which form opens (the business-only steps none)", () => {
  assert.deepEqual(stepState({ by: "zella_voice" }), { tone: "info", label: "Filled in by Zella Voice" });
  assert.deepEqual(stepState({ by: "business" }), { tone: "success", label: "Done by the business" });
  assert.equal(stepState({ key: "test_call" }).label, "Recommended");
  assert.equal(stepState({ key: "id" }).label, "Not started");
  for (const k of ["consent", "review", "payment", "id", "test_call"]) assert.equal(editKind({ key: k, business_only: true }), null, k);
  assert.equal(editKind({ key: "teach.hours" }), "teach");
  assert.equal(editKind({ key: "teach.top_questions" }), "teach");
  for (const k of ["business", "voice", "plan", "phone", "notifications"]) assert.equal(editKind({ key: k }), k);
  // every step the server lists has words
  for (const k of ["account", "consent", "business", "teach.top_questions", "voice", "plan", "review", "payment", "teach.services", "teach.hours",
    "teach.service_area", "teach.questions", "teach.emergencies", "teach.transfers", "teach.never_say", "id", "phone", "notifications", "test_call"]) {
    assert.ok(STEP_LABELS[k], k);
    assert.match(sql, new RegExp(`'${k.replace(".", "\\.")}'`), k);
  }
  assert.equal(stepLabel("nope"), "A step");
});

test("removing a draft: the server's three reasons only", () => {
  assert.deepEqual(REMOVE_REASONS.map((r) => r.code), ["business_asked", "duplicate", "spam"]);
  assert.match(sql, /p_reason not in \('spam', 'duplicate', 'business_asked'\)/);
});

test("the activity log in words", () => {
  assert.equal(activityWords({ action: "signup_draft.saved", step: "teach.hours" }), `Filled in ${STEP_LABELS["teach.hours"]}`);
  assert.equal(activityWords({ action: "signup.business" }), "Saved the business details");
  assert.equal(activityWords({ action: "signup.hold_release_queued" }), "Card hold changed");
  assert.equal(activityWords({ action: "something.new" }), "Changed the signup");
});

test("refusals in words, never a code; the business's own rules keep their words", () => {
  assert.match(draftRefusal({ message: "CHANGED_BY_BUSINESS" }), /The business changed this signup since you opened it\. Reload/);
  assert.match(draftRefusal({ message: "CHANGED_BY_TEAM" }), /Someone on the team changed/);
  assert.ok(changedElsewhere({ message: "CHANGED_BY_TEAM" }));
  assert.ok(!changedElsewhere({ message: "BUSINESS_ONLY" }));
  assert.match(draftRefusal({ message: "BUSINESS_ONLY" }), /Only the business can do this step/);
  assert.match(draftRefusal({ message: "DRAFT_PAID" }), /Decline it from its review instead/);
  assert.equal(draftRefusal({ message: "NAME_REQUIRED" }), signupError({ message: "NAME_REQUIRED" }));
  for (const c of ["CHANGED_BY_BUSINESS", "CHANGED_BY_TEAM", "BUSINESS_ONLY", "SENT_RECENTLY", "NO_BUSINESS_YET", "DRAFT_PAID", "REASON_REQUIRED", "VERSION_REQUIRED"]) {
    assert.match(sql, new RegExp(c), c);
    assert.doesNotMatch(draftRefusal({ message: c }), /[A-Z]{3,}_[A-Z]/, c);
  }
  assert.equal(draftRefusal({ message: "weird" }), "That didn't work. Nothing was saved. Try again.");
});

test("the business's side: the team's steps in its words, with the page each opens on", () => {
  const rows = markRows({ phone: {}, business: {}, "teach.hours": {}, "teach.top_questions": {} });
  assert.deepEqual(rows.map((r) => r.key), ["business", "teach.top_questions", "teach.hours", "phone"]);
  assert.deepEqual(rows.map((r) => r.page), ["business", "teach", "setup", "setup"]);
  assert.equal(rows[2].label, "Teach Ava: When you're open");
  assert.deepEqual(markRows(null), []);
  assert.match(signupError({ message: "CONFIRM_ZELLA_VOICE_STEPS" }), /Check them at the top of this page, then press Submit again/);
});

test("the wiring: kit components, the server calls, the version with every save, no phone number in the list", () => {
  const list = src("admin/signups/SignupDrafts.jsx"), page = src("admin/signups/DraftContinue.jsx"), api = src("admin/signups/draftsApi.js");
  const signups = src("admin/signups/SignupsPage.jsx"), frame = src("signup/SignupFrame.jsx"), app = src("signup/SignupApp.jsx");
  for (const f of [list, page]) {
    assert.match(f, /from "@\/components\/ui\//);
    assert.doesNotMatch(f, /#[0-9a-fA-F]{3,6}\b/);   // tokens only
  }
  assert.match(list, /Not named yet/);
  assert.doesNotMatch(list, /\.phone\b/);
  assert.match(api, /zella_admin_signup_draft_save", \{ p_id: id, p_step: step, p_data: data, p_version: version \}/);
  assert.match(page, /saveDraftStep\(id, kind, data, draft\.version\)/);
  assert.match(page, /removeDraft\(id, reason, draft\.version\)/);
  assert.match(page, /Only the business can do this/);
  assert.match(page, /<ChatThread id=\{draft\.chat\.id\} \/>/);
  assert.match(signups, /startsWith\("draft-"\)/);
  assert.match(frame, /<TeamFilledNote page=\{step\} \/>/g);
  assert.match(app, /<TeamMarksProvider enabled=\{marksOn\} go=\{go\}>/);
  // the list function never selects a phone column; the draft's phone is masked
  const listFn = sql.slice(sql.indexOf("create or replace function public.zella_admin_signup_draft_row"), sql.indexOf("-- 5. the Drafts list"));
  assert.doesNotMatch(listFn, /phone/);
  assert.match(sql, /'phone_masked', case when length/);
});
