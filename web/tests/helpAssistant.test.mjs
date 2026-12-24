// The admin dashboard's Help assistant page (D-346): its words and rules, without a browser.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { RECEPTIONIST } from "../src/receptionistName.js";
import {
  EMPTY, addChip, articleChip, articleProblem, canArchive, canPublish, canRestore, codeOf, countChips, editorDirty, editorForm, editorHeading,
  errorWords, removeChip, settingsChanges, settingsForm, settingsProblem, slugFrom, testProblem, testResult, topicFilters, topicWords, versionBy,
  versionWords, whenWords, TRY_AGAIN,
} from "../src/admin/helpAssistant/helpAssistant.js";

test("article status chips", () => {
  assert.deepEqual(articleChip({ status: "published" }), { tone: "success", text: "Published" });
  assert.deepEqual(articleChip({ status: "published", has_draft: true }), { tone: "warning", text: "Published, draft waiting" });
  assert.deepEqual(articleChip({ status: "draft" }), { tone: "neutral", text: "Draft" });
  assert.deepEqual(articleChip({ status: "archived", has_draft: true }), { tone: "neutral", text: "Archived" });
  assert.equal(articleChip(null).text, EMPTY);
});

test("count chips leave out what is zero", () => {
  assert.deepEqual(countChips({ published: 14, draft: 2, archived: 1 }).map((c) => c.text), ["14 published", "2 drafts waiting", "1 archived"]);
  assert.deepEqual(countChips({ published: 3, draft: 1, archived: 0 }).map((c) => c.text), ["3 published", "1 draft waiting"]);
  assert.deepEqual(countChips(null), []);
});

test("topic filters: all first, then the known order, each with its count", () => {
  const rows = [{ topic: "plans" }, { topic: "ava" }, { topic: "ava" }, { topic: "custom_topic" }];
  assert.deepEqual(topicFilters(rows), [["", "All topics", 4], ["ava", RECEPTIONIST, 2], ["plans", "Plans", 1], ["custom_topic", "Custom topic", 1]]);
  assert.equal(topicWords("crm"), "CRM");
  assert.equal(topicWords(null), EMPTY);
});

test("times are US style, today or the date", () => {
  const now = new Date("2026-12-21T20:00:00Z");
  assert.match(whenWords("2026-12-21T21:10:00Z", now, "America/New_York"), /^Today, 4:10\sPM$/);
  assert.match(whenWords("2026-12-20T16:40:00Z", now, "America/New_York"), /^Dec 20, 11:40\sAM$/);
  assert.equal(whenWords(null, now, "America/New_York"), EMPTY);
  assert.equal(whenWords("not a date", now, "America/New_York"), EMPTY);
});

test("versions: words, who, and which can be restored", () => {
  assert.equal(versionWords({ action: "published", version: 3 }), "Published, version 3");
  assert.equal(versionWords({ action: "seeded", version: 1 }), "First version");
  assert.equal(versionWords({ action: "draft_saved" }), "Draft saved");
  assert.equal(versionBy({ action: "seeded", by: null }), "From the help library");
  assert.equal(versionBy({ action: "published", by: "Priya S." }), "Priya S.");
  assert.equal(canRestore({ id: "v", action: "published" }), true);
  assert.equal(canRestore({ id: "v", action: "seeded" }), true);
  assert.equal(canRestore({ id: "v", action: "draft_saved" }), false);
  assert.equal(canRestore({ action: "published" }), false);
});

test("the server's refusals in words, and Try again otherwise", () => {
  assert.equal(codeOf({ message: "OWNER_ONLY" }), "OWNER_ONLY");
  assert.equal(codeOf({ code: "BAD_SETTING: model" }), "BAD_SETTING");
  assert.equal(errorWords({ message: "OWNER_ONLY" }), "Only a Zella Voice owner can do this.");
  assert.equal(errorWords({ message: "NOT_ALLOWED" }), "You don't have access to this.");
  assert.equal(errorWords({ code: "rate_limited" }), "That's a lot of tests in a short time. Wait a few minutes and try again.");
  assert.equal(errorWords({ message: "something odd" }), TRY_AGAIN);
  assert.equal(errorWords(null), TRY_AGAIN);
});

test("a new article's address from its title", () => {
  assert.equal(slugFrom("Holiday hours: what callers hear"), "holiday-hours-what-callers-hear");
  assert.equal(slugFrom("  Plans & add ons  "), "plans-add-ons");
  assert.equal(slugFrom("!!"), null);
  assert.equal(slugFrom("x".repeat(80)).length, 60);
});

test("an article form is checked before it is sent", () => {
  const ok = { title: "Holiday hours", body: `${RECEPTIONIST} says the business's holiday hours.`, topic: "ava", audience: "everyone" };
  assert.equal(articleProblem(ok, true), null);
  assert.equal(articleProblem({ ...ok, title: " " }, true), "Write a title.");
  assert.equal(articleProblem({ ...ok, body: "" }, true), "Write the words the assistant reads.");
  assert.equal(articleProblem({ ...ok, topic: "" }, true), "Pick a topic.");
  assert.equal(articleProblem({ ...ok, audience: "staff" }, true), "Pick who sees it.");
  assert.equal(articleProblem({ ...ok, body: "Pay with 4242 4242 4242 4242" }, true), "Take out the long number or key: the library is public.");
  assert.equal(articleProblem({ ...ok, body: "key sk_live_abc" }, true), "Take out the long number or key: the library is public.");
  assert.equal(articleProblem({ ...ok, title: "!!" }, true), "Use letters or numbers in the title.");
  assert.equal(articleProblem({ ...ok, title: "!!" }, false), null);
});

test("the editor shows the draft when there is one, and knows when it changed", () => {
  const a = { id: "a", status: "published", version: 3, has_draft: true, title: "Texts", body: "Old", draft_title: "Texts and email", draft_body: "New", topic: "ava", audience: "everyone" };
  assert.deepEqual(editorForm(a), { topic: "ava", audience: "everyone", title: "Texts and email", body: "New", sourceNote: "" });
  assert.equal(editorDirty(a, editorForm(a)), false);
  assert.equal(editorDirty(a, { ...editorForm(a), body: "Newer" }), true);
  const h = editorHeading(a);
  assert.deepEqual(h.chips.map((c) => c.text), ["Published, version 3", "Draft"]);
  assert.match(h.note, /not used by the assistant until a Zella Voice owner publishes it/);
  assert.equal(editorHeading(null).title, "New article");
  assert.equal(editorHeading({ status: "archived", title: "Old" }).chips[0].text, "Archived");
});

test("publish and archive: only for an owner, and only when there is something to do", () => {
  assert.equal(canPublish({ status: "published", has_draft: true }, true), true);
  assert.equal(canPublish({ status: "published", has_draft: false }, true), false);
  assert.equal(canPublish({ status: "draft" }, false), false);
  assert.equal(canArchive({ status: "published" }, true), true);
  assert.equal(canArchive({ status: "archived" }, true), false);
  assert.equal(canArchive({ status: "published" }, false), false);
});

test("settings: defaults for what was never saved, and only changes are sent", () => {
  const saved = { greeting: null, chips: [], wait_text: null, abuse_threshold: 3, max_misses: 2, critical_rules: { billing: false }, model: null };
  const f = settingsForm(saved);
  assert.equal(f.greeting, "Hi, I'm the Zella Voice assistant. Ask me anything about Zella Voice.");
  assert.equal(f.wait_text, "Usually 5 to 10 minutes.");
  assert.deepEqual(f.chips, [], "a saved empty list stays empty (the chat shows none); never saved shows the defaults (#931)");
  assert.equal(settingsForm({ ...saved, chips: null }).chips.length, 4);
  assert.deepEqual(f.critical_rules, { billing: false, upset: true, service: true, repeated_error: true });
  assert.deepEqual(settingsChanges(saved, f), {});
  assert.deepEqual(settingsChanges(saved, { ...f, abuse_threshold: "4", critical_rules: { ...f.critical_rules, billing: true } }),
    { abuse_threshold: 4, critical_rules: { billing: true, upset: true, service: true, repeated_error: true } });
  assert.deepEqual(settingsChanges(saved, { ...f, model: "model-a" }), { model: "model-a" });
  assert.deepEqual(settingsChanges({ ...saved, model: "model-a" }, settingsForm({ ...saved, model: "model-a" })), {});
});

test("settings are checked before they are sent", () => {
  const f = settingsForm({});
  assert.equal(settingsProblem(f), null);
  assert.equal(settingsProblem({ ...f, greeting: "" }), "Write a greeting of up to 300 characters.");
  assert.equal(settingsProblem({ ...f, wait_text: "x".repeat(121) }), "Write the wait in up to 120 characters.");
  assert.equal(settingsProblem({ ...f, abuse_threshold: 11 }), "Abusive messages before the pause: a whole number from 1 to 10.");
  assert.equal(settingsProblem({ ...f, max_misses: 1.5 }), "Answers it couldn't give: a whole number from 1 to 5.");
});

test("quick questions: up to 6, no repeats, at most 60 characters", () => {
  let r = addChip(["A"], " B ");
  assert.deepEqual(r, { list: ["A", "B"], problem: null });
  assert.equal(addChip(["A"], "a").problem, "That question is already there.");
  assert.equal(addChip(["1", "2", "3", "4", "5", "6"], "7").problem, "Up to 6 quick questions.");
  assert.equal(addChip([], "x".repeat(61)).problem, "Keep a quick question to 60 characters.");
  assert.equal(addChip([], " ").problem, "Write the question first.");
  assert.deepEqual(removeChip(["A", "B"], "A"), ["B"]);
});

test("test results in words", () => {
  const reply = testResult({ outcome: { kind: "reply", text: "Coming later.", actions: [{ kind: "open_plans" }, { kind: "go_step", step: "teach" }] }, called: true });
  assert.deepEqual([reply.chip, reply.text, reply.buttons], ["Answered", "Coming later.", ["Compare the plans", `Go to Teach ${RECEPTIONIST}`]]);
  const rule = testResult({ outcome: { kind: "handover", reason: "critical_billing" }, called: false });
  assert.deepEqual([rule.chip, rule.tone, rule.note], ["Critical: billing", "danger", "The rules sent this to the team before any AI call."]);
  assert.equal(testResult({ outcome: { kind: "failed", why: "not_configured" } }).chip, "Not set up yet");
  assert.equal(testResult({ outcome: { kind: "failed", why: "provider_529" } }).note, "The AI service didn't answer. Try again.");
  assert.equal(testResult({ outcome: { kind: "threat" } }).chip, "Critical: threat");
  assert.equal(testResult({ outcome: { kind: "unsure", text: "" } }).chip, "Not sure");
  assert.equal(testResult(null), null);
  assert.equal(testProblem(" "), "Write a question.");
  assert.equal(testProblem("x".repeat(501)), "Keep the question to 500 characters.");
  assert.equal(testProblem(`What does ${RECEPTIONIST} do?`), null);
});

test("the page: no model names, 44px targets for its controls", () => {
  const src = readFileSync(new URL("../src/admin/helpAssistant/HelpAssistantPage.jsx", import.meta.url), "utf8")
    + readFileSync(new URL("../src/admin/helpAssistant/helpAssistant.js", import.meta.url), "utf8");
  assert.ok(!/claude|sonnet|opus|haiku|gpt-|gemini/i.test(src), "no model names");
  const page = readFileSync(new URL("../src/admin/helpAssistant/HelpAssistantPage.jsx", import.meta.url), "utf8");
  // each button's opening tag (its attributes come first, within a few lines) carries the 44px class
  for (const m of page.matchAll(/<(Button|button)\b/g)) {
    const tag = page.slice(m.index, m.index + 320);
    assert.match(tag, /className=\{?`?\$?\{?TAP/, `a target without the 44px class: ${tag.slice(0, 80)}`);
  }
  // the switches sit in a 44px wrapper, with the row as their label
  assert.match(page, /<span className=\{`\$\{TAP\} tw:inline-flex tw:min-w-\[var\(--zella-tap-min\)\][^`]*`\}><Switch id=\{id\}/);
});

test("the page is in the admin dashboard, for support.manage", () => {
  const dash = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
  assert.match(dash, /label: "Help assistant", icon: "smart_toy", path: "\/help-assistant", group: "Operations", perm: "support.manage"/);
});
