// The Verification desk (owner approved the mock-up, 1 Dec 2026, screen 2): the queue beside the document, a checklist
// before Verify, a reason before Reject, decisions through the guarded document_decide (sql/zella_admin_documents.sql).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ageTone, ageWords, CHECKS, checksComplete, decideError, kindLabel, previewKind } from "../src/admin/verification.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("how long a document has waited, in words, and its tone (grey under a day, amber to 3 days, red after)", () => {
  assert.equal(ageWords(40 * 60), "40 minutes");
  assert.equal(ageWords(3 * 3600), "3 hours");
  assert.equal(ageWords(86400), "1 day");
  assert.equal(ageWords(5 * 86400), "5 days");
  assert.equal(ageWords(null), "");
  assert.equal(ageTone(3 * 3600), "neutral");
  assert.equal(ageTone(2 * 86400), "warning");
  assert.equal(ageTone(4 * 86400), "danger");
});

test("the checklist: the three keys the database requires, all ticked before Verify", () => {
  assert.deepEqual(CHECKS.map((c) => c.key), ["name_matches", "current", "readable"]);
  assert.equal(checksComplete({ name_matches: true, current: true, readable: true }), true);
  assert.equal(checksComplete({ name_matches: true, current: true }), false);
  assert.equal(checksComplete({ name_matches: true, current: true, readable: "yes" }), false);
});

test("each refusal in plain words that say what happened and what to do", () => {
  for (const code of ["STALE", "REPLACED", "NO_CHANGE", "CHECKS_INCOMPLETE", "REASON_REQUIRED", "NOT_ALLOWED", "MFA_REQUIRED", "NOT_FOUND"]) {
    const w = decideError({ code, message: "raw" });
    assert.ok(w && !/[A-Z_]{5,}/.test(w), code);
  }
  assert.match(decideError({ code: "STALE" }), /decided this document/);
  assert.equal(decideError({ code: "SOMETHING_NEW", message: "Nothing was changed." }), "Nothing was changed.");
});

test("kinds in words; images show inline, other files open in a new tab (the security policy allows images only)", () => {
  assert.equal(kindLabel("owner_identity"), "Owner's photo ID");
  assert.equal(kindLabel("odd_kind"), "Odd kind");
  assert.equal(previewKind("image/png"), "image");
  assert.equal(previewKind("application/pdf"), "link");
});

test("the desk: documents_page, the old screen as the fallback, decisions with the status the admin saw", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /callOwnerFunction\("documents_page", /);
  assert.match(d, /if \(answer && answer\.available === false\) return <VerificationQueue/);
  assert.match(d, /callOwnerFunction\("document_decide", \{ documentId: doc\.id, decision, expectedStatus: doc\.status/);
  assert.match(d, /disabled=\{busy \|\| !checksComplete\(checks\)\}/);
  // reject asks for a reason in a dialog; the reason must be 10 to 500 characters
  assert.match(d, /role="dialog"/);
  assert.match(d, /reason\.trim\(\)\.length < 10/);
  // nothing is opened until the admin chooses a document (opening one asks for a link that is recorded)
  assert.match(d, /const shown = rows\.find\(\(r\) => r\.id === chosenId\) \?\? null;/);
  assert.match(src("OwnerDashboard.jsx"), /<VerificationDesk /);
});

test("a document that can't be shown says so in its own words, with Try again (not a save error)", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /The document can't be shown right now\. Nothing was changed\./);
  assert.doesNotMatch(d, /The document can't be shown: \{view\.error\}/);
  assert.match(d, /onClick=\{showAgain\}>Try again<\/button>/);
});
