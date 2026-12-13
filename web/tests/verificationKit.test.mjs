// The Verification page as the kit's Orders page (owner approved mock-up, 13 Dec 2026: /dev/mockups/verification-kit):
// the title, one card of four numbers, a card with the segmented tabs, search, Filters and Refresh, then the table with a
// Review button on each row. The reads, the review flow and its gates are unchanged (documents_page, document_decide;
// the older documents_queue and document_review screen as the fallback).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  DOCUMENT_TABS, KIND_OPTIONS, docAge, emptyWords, fileLine, fileSize, listFooter, matchesDocument, matchesMissing, missingFooter, queueTotals,
  reviewLabel, stageWord, statCells, statusBadge, waitedWords,
} from "../src/admin/verification.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const NOW = Date.parse("2026-12-13T12:00:00Z");

test("the four numbers: real counts, and a count that couldn't be read is null (shown as Not available), never 0 (UX-1)", () => {
  const cells = statCells({ totals: { pending_review: 3, rejected: 1, verified: 12, all: 16, missing: 9 }, oldestPendingAt: "2026-12-11T10:00:00Z", now: NOW });
  assert.deepEqual(cells.map((c) => [c.key, c.label, c.value]), [
    ["pending_review", "Waiting for review", 3], ["rejected", "Rejected", 1], ["verified", "Verified", 12], ["missing", "Missing documents", 9],
  ]);
  assert.equal(cells[0].note, "Oldest waiting 2 days");
  assert.equal(cells[1].note, "Waiting for a new upload");
  assert.equal(cells[2].note, "Documents accepted");
  assert.equal(cells[3].note, "Businesses still to upload");
  // nothing loaded, or a count missing from the answer: null, so the card says Not available instead of 0
  for (const totals of [undefined, null, {}, { pending_review: "3", rejected: -1, verified: Number.NaN }]) {
    const none = statCells({ totals, oldestPendingAt: null, now: NOW });
    assert.deepEqual(none.map((c) => c.value), [null, null, null, null], JSON.stringify(totals));
    assert.equal(none[0].note, "", "no claim about waiting documents without a count");
  }
  // a real 0 is shown as 0, and says nothing is waiting
  const zero = statCells({ totals: { pending_review: 0, rejected: 0, verified: 0, missing: 0 }, now: NOW });
  assert.deepEqual(zero.map((c) => c.value), [0, 0, 0, 0]);
  assert.equal(zero[0].note, "Nothing waiting");
  // waiting documents without a readable oldest time never invent one
  assert.equal(statCells({ totals: { pending_review: 2 }, oldestPendingAt: "not a time", now: NOW })[0].note, "Documents to check");
});

test("the older server (documents_queue) counts three statuses: All is their sum, Missing documents isn't counted", () => {
  assert.deepEqual(queueTotals({ pending_review: 3, verified: 12, rejected: 1 }), { pending_review: 3, verified: 12, rejected: 1, all: 16 });
  assert.equal(queueTotals({ pending_review: 3, verified: 12, rejected: 1 }).missing, undefined);
  assert.deepEqual(queueTotals(undefined), {});
  assert.deepEqual(queueTotals({}), {});
  // one count that isn't a number: no sum, never a partial one
  assert.equal(queueTotals({ pending_review: 3, verified: null, rejected: 1 }).all, null);
});

test("the tabs in the mock-up's order, each with its server key", () => {
  assert.deepEqual(DOCUMENT_TABS.map(([k, l]) => `${k}:${l}`), ["pending_review:Waiting", "rejected:Rejected", "verified:Verified", "all:All", "missing:Missing documents"]);
});

test("a document's line: kind, file name and size in KB or MB; a missing size is left out, never NaN", () => {
  assert.equal(fileSize(340 * 1024), "340 KB");
  assert.equal(fileSize(200), "1 KB");
  assert.equal(fileSize(1.2 * 1024 * 1024), "1.2 MB");
  assert.equal(fileSize(2 * 1024 * 1024), "2 MB");
  for (const v of [null, undefined, "12", -1, Number.NaN]) assert.equal(fileSize(v), "", String(v));
  assert.equal(fileLine({ file_name: "id-front.jpg", size_bytes: 1.2 * 1024 * 1024 }), "id-front.jpg, 1.2 MB");
  assert.equal(fileLine({ file_name: "registration.pdf", size_bytes: null }), "registration.pdf");
  assert.equal(fileLine({}), "");
});

test("status, stage and wait in words (UX-14: status always has a word)", () => {
  assert.deepEqual(statusBadge("pending_review"), ["warning", "Waiting for review"]);
  assert.deepEqual(statusBadge("verified"), ["success", "Verified"]);
  assert.deepEqual(statusBadge("rejected"), ["danger", "Rejected"]);
  assert.deepEqual(statusBadge("on_hold"), ["neutral", "On hold"]);
  assert.deepEqual(statusBadge(null), ["neutral", "Unknown"]);
  assert.equal(stageWord("active"), "Live");
  assert.equal(stageWord("business_info"), "Draft", "a draft's next step stays on the Businesses list");
  assert.equal(stageWord("testing"), "Setup complete");
  assert.equal(stageWord(null), "", "a deleted business has no stage");
  assert.equal(waitedWords(2 * 86400 + 5), "2 days waiting");
  assert.equal(waitedWords(3 * 3600), "3 hours waiting");
  assert.equal(waitedWords(null), "");
  // the desk's answer says how long each document has waited; the older screen's doesn't, so it is read from the upload time
  assert.equal(docAge({ age_seconds: 120, created_at: "2026-12-01T00:00:00Z" }, NOW), 120);
  assert.equal(docAge({ created_at: "2026-12-11T12:00:00Z" }, NOW), 2 * 86400);
  assert.equal(docAge({ created_at: "not a time" }, NOW), null);
  assert.equal(docAge({ created_at: "2026-12-14T12:00:00Z" }, NOW), 0, "a clock ahead of this one is never a negative wait");
  assert.equal(reviewLabel("pending_review"), "Review");
  assert.equal(reviewLabel("verified"), "View");
  assert.equal(reviewLabel("rejected"), "View");
});

test("search and the document kind filter only what is loaded, and the footer says so", () => {
  const doc = { business_name: "Example Law Office", kind: "owner_identity", file_name: "id-front.jpg" };
  assert.equal(matchesDocument(doc, { query: "", kind: "" }), true);
  assert.equal(matchesDocument(doc, { query: "  law ", kind: "" }), true);
  assert.equal(matchesDocument(doc, { query: "photo id", kind: "" }), true, "the kind in words");
  assert.equal(matchesDocument(doc, { query: "FRONT", kind: "" }), true, "the file name");
  assert.equal(matchesDocument(doc, { query: "dental", kind: "" }), false);
  assert.equal(matchesDocument(doc, { query: "", kind: "owner_identity" }), true);
  assert.equal(matchesDocument(doc, { query: "", kind: "business_registration" }), false);
  const missing = { name: "Example Smile Dental", missing: ["owner_identity"] };
  assert.equal(matchesMissing(missing, { query: "smile", kind: "" }), true);
  assert.equal(matchesMissing(missing, { query: "photo", kind: "" }), true);
  assert.equal(matchesMissing(missing, { query: "", kind: "owner_identity" }), true);
  assert.equal(matchesMissing(missing, { query: "", kind: "business_registration" }), false);
  assert.equal(matchesMissing({ name: "No list" }, { query: "", kind: "owner_identity" }), false);
  assert.deepEqual(KIND_OPTIONS.map(([k]) => k), ["business_registration", "owner_identity", "tax_registration", "professional_license"]);

  assert.equal(listFooter({ status: "pending_review", total: 3, from: 1, pageRows: 3, shown: 3, filtering: false }), "3 waiting, oldest first");
  assert.equal(listFooter({ status: "rejected", total: 1, from: 1, pageRows: 1, shown: 1, filtering: false }), "1 rejected, newest first");
  assert.equal(listFooter({ status: "verified", total: 12, from: 1, pageRows: 12, shown: 12, filtering: false }), "12 verified, newest first");
  assert.equal(listFooter({ status: "all", total: 1, from: 1, pageRows: 1, shown: 1, filtering: false }), "1 document, newest first");
  assert.equal(listFooter({ status: "all", total: 1600, from: 26, pageRows: 25, shown: 25, filtering: false }), "Showing 26 to 50 of 1,600, newest first");
  // no exact total (the older server): what is shown, never a guess
  assert.equal(listFooter({ status: "all", total: null, from: 1, pageRows: 16, shown: 16, filtering: false }), "16 documents, newest first");
  assert.equal(listFooter({ status: "all", total: 1600, from: 1, pageRows: 25, shown: 2, filtering: true }), "2 of 25 on this page match");
  assert.equal(listFooter({ status: "all", total: 1600, from: 1, pageRows: 25, shown: 1, filtering: true }), "1 of 25 on this page matches");
  assert.equal(missingFooter({ count: 9, shown: 9, filtering: false }), "9 businesses still to upload, newest first");
  assert.equal(missingFooter({ count: 1, shown: 1, filtering: false }), "1 business still to upload");
  assert.equal(missingFooter({ count: 9, shown: 2, filtering: true }), "2 of 9 match");
});

test("each empty list says what will appear and how; a search with no match is not an empty list", () => {
  assert.deepEqual(emptyWords("pending_review", false), { title: "Nothing is waiting for review", detail: "Documents owners upload in setup appear here, oldest first." });
  assert.equal(emptyWords("rejected", false).title, "No rejected documents");
  assert.equal(emptyWords("verified", false).title, "No verified documents yet");
  assert.equal(emptyWords("all", false).title, "No documents yet");
  assert.equal(emptyWords("all", true).title, "No documents on this page match");
});

test("the kit parts: one card of numbers, the segmented tabs with counts, search, Filters, Refresh, the table", () => {
  const k = src("admin/VerificationKit.jsx");
  for (const part of ['from "@/components/ui/card"', 'from "@/components/ui/table"', 'from "@/components/ui/input"', 'from "@/components/ui/popover"',
    'from "@/components/zv/StatusBadge.jsx"', 'from "@/components/ui/skeleton"']) assert.ok(k.includes(part), part);
  // a count that didn't load says so in words, small (WRITING.md), never 0; skeletons while the first answer is on its way
  assert.match(k, /value === null \? <span data-stat-missing className="tw:text-sm tw:font-normal tw:text-muted-foreground">Not available<\/span>/);
  assert.match(k, /loading \? <Skeleton/);
  // the tabs: a tablist with roving focus, arrow keys, Home and End, each tab's count only when it is a real count
  assert.match(k, /role="tablist"/);
  assert.match(k, /const next = tabKeyTarget\(e\.key, i, tabs\.length, "horizontal"\);/);
  assert.match(k, /tabIndex=\{on \? 0 : -1\}/);
  assert.match(k, /\{isCount\(totals\?\.\[key\]\) && <span data-tab-count/);
  assert.match(k, /aria-controls=\{panelId\}/);
  // search says what it searches (no server search exists for this list)
  assert.match(k, /aria-label=\{searchLabel\}/);
  // 44px on touch for the tabs (UX-19); the Refresh button says it is loading
  assert.match(k, /tw:pointer-coarse:min-h-\[var\(--zella-tap-min\)\]/);
  assert.match(k, /aria-label=\{loading \? "Loading" : "Refresh"\}/);
});

test("on a phone the upload date folds under the business, the status too on All, and nothing scrolls sideways (UX-21)", () => {
  const k = src("admin/VerificationKit.jsx");
  assert.match(k, /<TableHead[^>]*className="tw:hidden tw:w-\[150px\] tw:md:table-cell"[^>]*>/, "Uploaded from 768px");
  assert.match(k, /<TableHead className="tw:hidden tw:w-\[180px\] tw:sm:table-cell">Status<\/TableHead>/, "Status from 640px");
  assert.match(k, /<span className="tw:md:hidden">, uploaded \{formatDate\(d\.created_at\)\}<\/span>/);
  assert.match(k, /\{fold && <div className="tw:mt-1 tw:sm:hidden"><StatusBadge tone=\{tone\}>\{word\}<\/StatusBadge><\/div>\}/);
  // fixed columns, and long words (file names) wrap instead of widening the table
  assert.match(k, /<Table className="tw:table-fixed/);
  assert.match(k, /tw:\[overflow-wrap:anywhere\]/);
});

test("the desk keeps its reads, its review flow and every gate; only the layout is the kit's", () => {
  const d = src("admin/VerificationDesk.jsx");
  // the Review button opens the same document pop-up (DocumentPanel), and focus goes back to it on Back (I4)
  assert.match(d, /renderAction=\{\(r\) => \(\s*<Button type="button" variant="outline" size="sm" ref=\{\(el\) => \(el \? rowRefs\.current\.set\(r\.id, el\) : rowRefs\.current\.delete\(r\.id\)\)\}/);
  assert.match(d, /onClick=\{\(\) => choose\(r\.id\)\}/);
  // the gates in the pop-up are unchanged: three ticks before Verify, a reason of 10 characters before Reject, one save at a time
  assert.match(d, /disabled=\{busy \|\| !checksComplete\(checks\)\}/);
  assert.match(d, /if \(inFlight\.current\) return;   \/\/ a second click while the first is saving does nothing/);
  assert.match(d, /const short = reason\.trim\(\)\.length < 10;/);
  assert.match(d, /dirty=\{Boolean\(reason\.trim\(\)\)\}/, "a typed reason isn't lost by Escape (UX-5)");
  // search and the kind filter work on the rows loaded; the chosen document is found among all of them
  assert.match(d, /const visible = rows\.filter\(\(r\) => matchesDocument\(r, \{ query, kind \}\)\);/);
  assert.match(d, /const shown = rows\.find\(\(r\) => r\.id === chosenId\) \?\? null;/);
  // the states: loading, error (never empty), empty, and search with no match
  assert.match(d, /state === "loading" \? <StateView state="loading"/);
  assert.match(d, /state === "error" \? <StateView state="error" title="Documents didn't load"/);
  assert.match(d, /<ListMessage icon="inbox" \{\.\.\.emptyWords\(status, filtering\)\}/);
  // a refresh that failed keeps the rows, with a warning that says so (UX-1)
  assert.match(d, /state === "stale" && \(\s*<Notice tone="warning" icon="history" role="alert"/);
  // no colour of its own: the kit tokens only
  assert.doesNotMatch(d, /#[0-9a-fA-F]{3,8}\b/);
});

test("the older screen keeps documents_queue, document_view and document_review, laid out with the same kit parts", () => {
  const q = src("VerificationQueue.jsx");
  assert.match(q, /from "\.\/admin\/VerificationKit\.jsx"/);
  assert.match(q, /callOwnerFunction\("documents_queue", business \? \{ status: queueStatus, businessId: business \} : \{ status: queueStatus \}\)/);
  assert.match(q, /callOwnerFunction\("document_view", \{ documentId: doc\.id \}\)/);
  assert.match(q, /const totals = scopeUnsupported \? \{\} : queueTotals\(data\?\.totals\);/);
  assert.match(q, /state === "loading" \? <StateView state="loading"/);
  assert.match(q, /state === "error" \? <StateView state="error" title="Documents didn't load"/);
  // one primary action per screen (UX-7): the row's buttons are outline
  assert.doesNotMatch(q, /owner-primary-button|bd-danger-button/);
});

test("Missing documents: its own list, Request documents audited and once a day, every state distinct", () => {
  const m = src("MissingDocuments.jsx");
  assert.match(m, /callOwnerFunction\("documents_missing"\)/);
  assert.match(m, /callOwnerFunction\("document_request", \{ businessId: b\.id \}\)/);
  assert.match(m, /if \(inFlight\.current\) return;/);
  assert.match(m, /!data \? \(error \? <StateView state="error" title="Missing documents didn't load"/);
  assert.match(m, /data\.available === false \? <ListMessage icon="cloud_off"/);
  // on a phone the last request folds under the business; Last requested shows from 768px
  assert.match(m, /<div className="tw:mt-1 tw:text-sm tw:text-muted-foreground tw:md:hidden">\{b\.last_requested_at \? `Last asked \$\{when\(b\.last_requested_at\)\}` : "Not asked yet"\}<\/div>/);
  // the badge wraps inside its narrow column instead of running over the next one
  assert.match(m, /<StatusBadge tone="danger" className="tw:max-w-full tw:whitespace-normal">Live without documents<\/StatusBadge>/);
  assert.match(m, /<TableHead className="tw:hidden tw:w-\[200px\] tw:md:table-cell">Last requested<\/TableHead>/);
  // a wait is said in full words, never "5 h" (WRITING.md)
  assert.doesNotMatch(m, /\$\{wait\} h\b/);
  assert.match(m, /`You can ask again in \$\{wait\} \$\{wait === 1 \? "hour" : "hours"\}\.`/);
});
