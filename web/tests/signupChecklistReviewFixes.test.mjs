// CodeAnt round on #925 (21 Dec 2026): the phone save keeps carrier and forwarding edits, Submit and "Make the
// changes" read the status again before moving on, Continue after paying never swallows a failed read, the hidden file
// inputs stay out of the tab order, and focus moves into an opened panel and comes back after it saves.
// node --test web/tests/signupChecklistReviewFixes.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { phoneChanged } from "../src/signup/signupModel.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const body = (s, start, len = 900) => s.slice(s.indexOf(start), s.indexOf(start) + len);

test("keep my number: a carrier or forwarding change saves without retyping the number", () => {
  const saved = { choice: "keep", number_masked: "•••0142", carrier: "att", forward_when: "always" };
  assert.equal(phoneChanged(saved, { pick: "keep", number: "", carrier: "verizon", when: "always" }), true);
  assert.equal(phoneChanged(saved, { pick: "keep", number: "", carrier: "att", when: "no_answer" }), true);
  assert.equal(phoneChanged(saved, { pick: "keep", number: "", carrier: "att", when: "always" }), false);
  const phone = src("signup/SignupChecklist.jsx");
  // a blank number with a saved one sends keep_number with the new carrier and forwarding choice
  assert.match(phone, /keep_number: true, carrier, forward_when: when/);
  // the number is only required when there is no saved one or it was typed
  assert.match(phone, /kept && !number \? null/);
});

test("Submit reads the status again before Waiting, and stays with the error if that read fails", () => {
  const s = src("signup/SignupChecklist.jsx");
  assert.match(s, /export function SignupChecklist\(\{ status, refresh, go, session \}\)/);
  const submit = body(s, "async function submit()");
  assert.match(submit, /await submitSignup\(\);\s*await refresh\(\);\s*go\("waiting"\)/);
  // an already submitted signup also reads the status first
  assert.match(submit, /ALREADY_SUBMITTED[\s\S]*await refresh\(\)/);
});

test("Waiting: changes asked reads the status again before opening the checklist", () => {
  const s = src("signup/SignupWaiting.jsx");
  assert.match(s, /export function SignupWaiting\(\{ refresh, go \}\)/);
  assert.match(s, /const openChecklist = async/);
  assert.match(body(s, "const openChecklist = async", 400), /await refresh\(\)[\s\S]*go\("setup"/);
  assert.doesNotMatch(s, /onClick=\{\(\) => go\("setup"\)\}/, "Make the changes goes through openChecklist");
  assert.doesNotMatch(s, /if \(state === "checklist"\) go\("setup"/, "the automatic move reads the status first too");
});

test("Paid: Continue never swallows a failed status read", () => {
  const s = src("signup/SignupPay.jsx");
  assert.doesNotMatch(s, /await refresh\(\)\.catch\(\(\) => null\); go\("setup"\)/);
  assert.match(s, /const continueToSetup = async/);
  const c = body(s, "const continueToSetup = async", 500);
  assert.match(c, /try \{ await refresh\(\); go\("setup"\); \}/);
  assert.match(c, /catch \(e\) \{ setContinueError\(signupError\(e\)\)/);
});

test("the hidden file inputs are out of the tab order", () => {
  const s = src("signup/SignupChecklist.jsx");
  const inputs = s.match(/<input ref=\{(camera|input)\} type="file"[^>]*>/g) ?? [];
  assert.equal(inputs.length, 2);
  for (const i of inputs) { assert.match(i, /tabIndex=\{-1\}/); assert.match(i, /aria-hidden="true"/); }
});

test("focus moves into an opened panel and comes back to its row after a save", () => {
  const s = src("signup/SignupChecklist.jsx");
  // the panel's heading takes focus when it opens
  assert.match(s, /<h2 tabIndex=\{-1\} data-panel-heading/);
  assert.match(s, /focusPanel\(/);
  // after a save the focus goes back to that row's button, or to the progress line when the row has no button
  assert.match(s, /returnFocus\(/);
  assert.match(s, /id=\{`ck-toggle-\$\{key\}`\}/);
  assert.match(s, /id="ck-progress" tabIndex=\{-1\}/);
});
