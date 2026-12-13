// The Verification desk (owner approved the mock-up, 1 Dec 2026, screen 2): the queue beside the document, a checklist
// before Verify, a reason before Reject, decisions through the guarded document_decide (sql/zella_admin_documents.sql).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ageWords, CHECKS, checksComplete, decidedWords, decideError, kindLabel, previewKind } from "../src/admin/verification.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("how long a document has waited, in words (the kit table shows it as plain text, owner approved mock-up 13 Dec 2026)", () => {
  assert.equal(ageWords(40 * 60), "40 minutes");
  assert.equal(ageWords(3 * 3600), "3 hours");
  assert.equal(ageWords(86400), "1 day");
  assert.equal(ageWords(5 * 86400), "5 days");
  assert.equal(ageWords(null), "");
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

test("the desk: documents_page, no older screen to fall back to, decisions with the status the admin saw", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /callOwnerFunction\("documents_page", /);
  // every server has documents_page since 9 Dec 2026 (applied): the earlier screen is gone, and a server without it is
  // said in words, never as an empty list
  assert.doesNotMatch(d, /VerificationQueue/);
  assert.match(d, /const OUTDATED = "The Verification desk needs the latest Zella Voice update\. Nothing was changed\.";/);
  assert.match(d, /setError\(isUnknownAction\(e\) \? OUTDATED : friendlyError\(e\)\);/);
  // an edge function whose database lacks zella_admin_documents_page answers { available: false }: the same words, never
  // a loading skeleton that never ends
  assert.match(d, /if \(a\?\.available === false\) \{ setAnswer\(null\); setError\(OUTDATED\); return; \}/);
  assert.match(d, /callOwnerFunction\("document_decide", \{ documentId: doc\.id, decision, expectedStatus: doc\.status/);
  assert.match(d, /disabled=\{busy \|\| !checksComplete\(checks\)\}/);
  // reject asks for a reason in a dialog (the pop-up system's danger dialog); the reason must be 10 to 500 characters
  assert.match(d, /<Popup size="dialog" tint="danger" icon="gpp_bad" title="Reject this document"/);
  assert.match(d, /reason\.trim\(\)\.length < 10/);
  // nothing is opened until the admin chooses a document (opening one asks for a link that is recorded)
  assert.match(d, /const shown = rows\.find\(\(r\) => r\.id === chosenId\) \?\? null;/);
  assert.match(src("OwnerDashboard.jsx"), /<VerificationDesk /);
});

test("a document that can't be shown says so in its own words, with Try again (not a save error)", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /The document can&apos;t be shown right now\. Nothing was changed\./);
  assert.doesNotMatch(d, /The document can't be shown: \{view\.error\}/);
  assert.match(d, /onClick=\{showAgain\}>Try again<\/button>/);
});

// review fix pass (screen 2): I1 to I7, M1 to M5
import { deskState, outcomeUnknown } from "../src/admin/verification.js";
import { tabKeyTarget } from "../src/business/tabs.js";

test("I1: a failed first load is an error, never 'Nothing is waiting'; an older server's Unknown action is an error too", () => {
  assert.equal(deskState({ answer: null, error: "x", loading: false }), "error");
  assert.equal(deskState({ answer: null, error: "", loading: true }), "loading");
  assert.equal(deskState({ answer: { rows: [] }, error: "", loading: false }), "empty");
  assert.equal(deskState({ answer: { rows: [{ id: 1 }] }, error: "x", loading: false }), "stale");
  assert.equal(deskState({ answer: { rows: [{ id: 1 }] }, error: "", loading: false }), "ready");
  const d = src("admin/VerificationDesk.jsx");
  assert.doesNotMatch(d, /setAnswer\(\{ available: false \}\)/);
});

test("M1: rows from the previous list can't be opened while the next one loads", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /const current = answer\?\.status === undefined \|\| answer\.status === asked;/);
  assert.match(d, /const rows = current && Array\.isArray\(answer\?\.rows\) \? answer\.rows : \[\];/);
});

test("I2: the list tabs move with the arrow keys, Home and End", () => {
  // the kit tabs (admin/VerificationKit.jsx, DocumentTabs) move with tabKeyTarget; the desk passes its tab choice to them
  assert.match(src("admin/VerificationDesk.jsx"), /<DocumentTabs status=\{status\} totals=\{answer\?\.totals\} onPick=\{pick\} idBase="verif" \/>/);
  assert.match(src("admin/VerificationKit.jsx"), /onKeyDown=\{\(e\) => \{\s*const next = tabKeyTarget\(e\.key, i, tabs\.length, "horizontal"\);/);
  assert.equal(tabKeyTarget("ArrowRight", 4, 5, "horizontal"), 0);
  assert.equal(tabKeyTarget("ArrowLeft", 0, 5, "horizontal"), 4);
  assert.equal(tabKeyTarget("Home", 3, 5, "horizontal"), 0);
  assert.equal(tabKeyTarget("End", 1, 5, "horizontal"), 4);
});

test("I3: the panel isn't sticky; the decision bar stays in view", () => {
  const css = src("admin/spaces/spaces.css");
  assert.match(css, /\.sp-docpanel \{[^}]*position: relative;[^}]*\}/);
  assert.match(css, /\.sp-doc-decide \{[^}]*position: sticky;[^}]*bottom: 0;/);
});

test("I4: focus moves to the document on open, back to its row on Back, to the notice after a decision", () => {
  const d = src("admin/VerificationDesk.jsx");
  // the document opens in a side panel (the pop-up system): focus moves into it and Back or Escape closes it
  assert.match(d, /<Popup size="narrow" tint="cust" icon="description"[^\n]*onClose=\{onBack\}/);
  assert.match(src("ui/Popup.jsx"), /useDialogFocus\(request, busy/);
  assert.match(d, /rowRefs\.current\.get\(id\)\?\.focus\(\)/);
  assert.match(d, /noticeRef\.current\?\.focus\(\)/);
});

test("I5: a decision whose answer was lost says so, and never claims either outcome", () => {
  assert.equal(outcomeUnknown({ status: 400, message: "x" }), false);
  assert.equal(outcomeUnknown({ code: "STALE" }), false);
  assert.equal(outcomeUnknown(new TypeError("Failed to fetch")), true);
  assert.equal(outcomeUnknown({ status: 502 }), true);
  assert.match(decideError(new TypeError("Failed to fetch")), /couldn't confirm/);
  assert.doesNotMatch(decideError(new TypeError("Failed to fetch")), /Nothing was changed/);
});

test("I6: a file that isn't an image asks for its one minute link only when the admin opens it", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /if \(kind !== "image"\) return undefined;/);
  assert.match(d, /window\.open\("", "_blank"\)/);
});

test("I7: a rejected document can ask the owner for a new copy, as Missing documents does", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /callOwnerFunction\("document_request", \{ businessId: doc\.business_id \}\)/);
  assert.match(d, /documentRequestNotice\(r\)/);
  assert.match(d, /"Ask for a new copy"/);
});

test("M2, M3, M5: Refresh reaches Missing documents; no claimed reload; a broken image says it can't be shown", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /<MissingDocuments key=\{refreshKey\}/);
  assert.match(d, /onError=\{\(\) => setView\(\{ url: "", error: "failed", loading: false \}\)\}/);
  for (const code of ["STALE", "REPLACED", "NOT_FOUND"]) assert.doesNotMatch(decideError({ code }), /been reloaded|has been reloaded/, code);
});

test("a decision says what the server recorded: a first approval is never shown as verified (NN-11, owner decision B3)", () => {
  const doc = { kind: "owner_identity", business_name: "Smile Dental" };
  assert.equal(decidedWords("verify", { status: "verified" }, doc), "Verified: Owner's photo ID for Smile Dental.");
  assert.equal(decidedWords("reject", { status: "rejected" }, doc), "Rejected: Owner's photo ID for Smile Dental.");
  assert.equal(decidedWords("verify", { status: "pending_review", awaiting_second_review: true }, doc),
    "First approval recorded: Owner's photo ID for Smile Dental. A different Zella Voice admin must verify it too.");
  assert.match(decideError({ code: "SECOND_PERSON_REQUIRED" }), /another Zella Voice admin must review it\. Nothing was changed\./);
  assert.match(decideError({ code: "SECOND_REVIEWER_REQUIRED" }), /different Zella Voice admin.*Nothing was changed\./);
  assert.match(src("admin/VerificationDesk.jsx"), /decidedWords\(decision, answer, doc\)/);
});

test("both Verification pages show the checklist as the fill bar and three ticks, and the reject reason needs 10 characters", () => {
  for (const f of ["admin/VerificationDesk.jsx"]) {
    const d = src(f);
    assert.match(d, /<Fill label="Before you verify"/, f);
    assert.match(d, /\{CHECKS\.map\(\(c\) => \(\s*<CheckRow key=\{c\.key\} checked=\{checks\[c\.key\] === true\}/, f);
    assert.match(d, /reason\.trim\(\)\.length < 10/, f);
  }
  // the server's rule says the same (verification.js REFUSAL.REASON_REQUIRED)
  assert.match(decideError({ code: "REASON_REQUIRED" }), /10 to 500 characters/);
});

// review fix pass (pull request 166): the business filter from a business's page, and reloads after a filter change
import { sameBusiness } from "../src/admin/verification.js";

test("a link with ?business=<id> shows that business only, with Show all; an answer for another scope is never shown", () => {
  const b = "b1000000-0000-0000-0000-000000000001";
  assert.equal(sameBusiness({ businessId: b, rows: [] }, b), true);
  assert.equal(sameBusiness({ businessId: null, rows: [] }, null), true);
  assert.equal(sameBusiness({ rows: [] }, null), true);
  // the filter was asked for and the answer is for every business (or another one): not this business's list
  assert.equal(sameBusiness({ businessId: null, rows: [] }, b), false);
  assert.equal(sameBusiness({ rows: [] }, b), false);
  assert.equal(sameBusiness({ businessId: "b2000000-0000-0000-0000-000000000002", rows: [] }, b), false);
  // an answer for one business is not the full list
  assert.equal(sameBusiness({ businessId: b, rows: [] }, null), false);
  // no answer yet, or an older server's fallback, is left to the screen's other states
  assert.equal(sameBusiness(null, b), true);
  assert.equal(sameBusiness({ available: false }, b), true);
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /new URLSearchParams\(window\.location\.search\)\.get\("business"\)/);
  assert.match(d, /callOwnerFunction\("documents_page", \{ status: status === "missing" \? "pending_review" : status, page, size: SIZE, \.\.\.\(business \? \{ businessId: business \} : \{\}\) \}\)/);
  assert.match(d, /const answer = sameBusiness\(reply, business\) \? reply : null;/);
  assert.match(d, /onClick=\{showAll\}>Show all<\/Button>/);
});

test("a decision that ends after the admin changed the list reloads the list now chosen, not the one it started on", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /useEffect\(\(\) => \{ loadRef\.current = load; \}, \[load\]\);/);
  assert.match(d, /const decided = async \(message\) => \{ say\(message\); setChosenId\(null\); await loadRef\.current\(\); \};/);
  assert.match(d, /const unsure = async \(message\) => \{ tell\(message\); await loadRef\.current\(\); \};/);
});

// review 6167018733: a refusal that means the open document is out of date (another admin decided it, a newer copy
// replaced it, it was deleted) reloads the list and closes the dialog, in the older Verification queue too, so a retry
// never sends the same stale expectedStatus again. A refusal the admin can correct keeps the dialog and its reason.
import { listOutdated } from "../src/admin/verification.js";
test("STALE, REPLACED and NOT_FOUND reload the list and close the dialog in both review screens", () => {
  for (const code of ["STALE", "REPLACED", "NOT_FOUND"]) assert.equal(listOutdated({ code }), true, code);
  for (const code of ["NO_CHANGE", "CHECKS_INCOMPLETE", "REASON_REQUIRED", "NOT_ALLOWED", "MFA_REQUIRED", "INVALID_INPUT", undefined]) assert.equal(listOutdated({ code }), false, String(code));
  assert.equal(listOutdated(null), false);
  assert.match(src("admin/VerificationDesk.jsx"), /if \(listOutdated\(e\)\) await onDecided\(words\);/);
});

// review 6176095590: while the document's pop-up stays open (Ask for a new copy, a decision whose answer was lost), what
// happened is shown inside it and focus stays in it; the page's notice is for a decision that closed it
test("feedback for an open document stays inside its pop-up; the page notice shows once it is closed", () => {
  const d = src("admin/VerificationDesk.jsx");
  assert.match(d, /const tell = \(message\) => setNotice\(message\);/, "no focus move while the pop-up is open");
  assert.match(d, /const say = \(message\) => \{ focusNotice\.current = true; setNotice\(message\); \};/);
  assert.match(d, /onDecided=\{decided\} onUnsure=\{unsure\} onNotice=\{tell\} notice=\{notice\} \/>/);
  assert.match(d, /\{notice && !shown && <Notice icon="info" tabIndex=\{-1\} ref=\{noticeRef\}>\{notice\}<\/Notice>\}/);
  // the kit notice is a status that can take focus (components/zv/Notice.jsx passes role, tabIndex and ref through)
  assert.match(src("components/zv/Notice.jsx"), /<div role="status" \{\.\.\.rest\}/);
  assert.match(d, /function DocumentPanel\(\{ doc, onBack, onOpenBusiness, onDecided, onUnsure, onNotice, notice \}\)/);
  assert.match(d, /\{notice && <div tabIndex=\{-1\} ref=\{noticeBox\}><Alert tone="n" role="status">\{notice\}<\/Alert><\/div>\}/);
  // the button that asked waits while saving and loses focus; focus goes to the notice inside the pop-up, never the page
  assert.match(d, /useEffect\(\(\) => \{ if \(notice\) noticeBox\.current\?\.focus\(\); \}, \[notice\]\);/);
});

test("CodeAnt on #807: the tab panel is a tab stop, so an empty list's words can be reached by keyboard (WAI-ARIA tabs)", () => {
  assert.match(src("admin/VerificationDesk.jsx"), /<div id="verif-panel" role="tabpanel" tabIndex=\{0\} aria-labelledby=/);
});

test("Notice keeps a caller's className next to its own classes", () => {
  const n = src("components/zv/Notice.jsx");
  assert.match(n, /export function Notice\(\{ tone = "info", icon, title, children, action, className, \.\.\.rest \}\)/);
  assert.match(n, /NOTICE_TONES\[tone\], className\)\}>/);
});
