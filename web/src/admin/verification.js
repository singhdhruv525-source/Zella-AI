// The Verification desk's words and rules that need no server (owner approved the mock-up, 1 Dec 2026, screen 2).
// The decision rules themselves are the database's (zella_admin_document_decide); these only explain them.
// Pure: web/tests/verificationDesk.test.mjs.
import { stageLabel } from "../ownerFormat.js";
import { isCount } from "./loadStatus.js";

const KIND = {
  business_registration: "Business registration",
  owner_identity: "Owner's photo ID",
  tax_registration: "Tax registration",
  professional_license: "Professional license",
};
export const kindLabel = (k) => KIND[k] ?? String(k ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());

// the checklist the database requires before Verify (all three true), in the order the reviewer reads the document
export const CHECKS = Object.freeze([
  { key: "name_matches", label: "The name matches the business" },
  { key: "current", label: "The document is current" },
  { key: "readable", label: "It's readable and complete" },
]);
export const checksComplete = (c) => CHECKS.every(({ key }) => c?.[key] === true);

// how long it has waited, in words
export function ageWords(seconds) {
  if (typeof seconds !== "number" || !Number.isFinite(seconds) || seconds < 0) return "";
  const n = (v, one) => `${v} ${one}${v === 1 ? "" : "s"}`;
  if (seconds < 3600) return n(Math.max(1, Math.round(seconds / 60)), "minute");
  if (seconds < 86400) return n(Math.round(seconds / 3600), "hour");
  return n(Math.floor(seconds / 86400), "day");
}

// images can show inline (the app's security policy allows images from storage, not frames); other files open alone
export const previewKind = (mime) => (String(mime ?? "").startsWith("image/") ? "image" : "link");

const REFUSAL = {
  STALE: "Someone else decided this document while you were looking. Nothing was changed. The list shows their decision.",
  REPLACED: "The owner uploaded a newer copy. Nothing was changed. Review the newest copy in the list.",
  NO_CHANGE: "This document already has that decision. Nothing was changed.",
  CHECKS_INCOMPLETE: "Tick all three checks before verifying. Nothing was changed.",
  REASON_REQUIRED: "Write a reason of 10 to 500 characters. The owner sees it. Nothing was changed.",
  NOT_ALLOWED: "Your role can't decide documents. Nothing was changed.",
  MFA_REQUIRED: "Sign in again with two step sign in, then try again. Nothing was changed.",
  NOT_FOUND: "This document no longer exists. Nothing was changed.",
  INVALID_INPUT: "That decision couldn't be read. Nothing was changed. Try again.",
  SECOND_PERSON_REQUIRED: "You uploaded this document, so another Zella Voice admin must review it. Nothing was changed.",
  SECOND_REVIEWER_REQUIRED: "You gave this document its first approval. A different Zella Voice admin must give the second. Nothing was changed.",
  REVIEWER_REQUIRED: "The decision couldn't be tied to you. Sign in again, then try again. Nothing was changed.",
};
// What a decision did, from the server's answer (UX-2, NN-11): a regulated industry's first approval leaves the
// document waiting for a second admin (sql/zella_document_second_person.sql), so it is never called verified.
export function decidedWords(decision, answer, doc) {
  const what = `${kindLabel(doc?.kind)} for ${doc?.business_name}`;
  if (answer?.awaiting_second_review) return `First approval recorded: ${what}. A different Zella Voice admin must verify it too.`;
  return `${decision === "verify" ? "Verified" : "Rejected"}: ${what}.`;
}
// The answer to a decision was lost (no connection, or the server failed before it answered): the decision may or may
// not have been saved, so the words claim neither (NN-11). A refusal has a code or a 4xx status and changed nothing.
export const outcomeUnknown = (e) => !e?.code && !(typeof e?.status === "number" && e.status < 500);
const UNKNOWN = "We couldn't confirm the decision. It may or may not have been saved. Check the document's status in the list before deciding again.";
// the server's code in words; anything else keeps the server's own words (already plain)
export const decideError = (e) => REFUSAL[e?.code] ?? (outcomeUnknown(e) ? UNKNOWN : e?.message || "That didn't work. Nothing was changed. Try again.");

// A refusal that means the open document is out of date (decided by someone else, replaced by a newer copy, deleted):
// the screen reloads the list and closes the dialog, so a retry never sends the same stale expectedStatus again.
export const listOutdated = (e) => ["STALE", "REPLACED", "NOT_FOUND"].includes(e?.code);

// What the list shows (UX-1): a first load that failed is an error, never an empty list; a refresh that failed keeps
// the last list with a warning.
export function deskState({ answer, error, loading }) {
  const rows = Array.isArray(answer?.rows) ? answer.rows : null;
  if (!rows) return error && !loading ? "error" : "loading";
  if (error) return "stale";
  return rows.length ? "ready" : "empty";
}

// Whether an answer is for the business the screen asked about (a link from a business's page: ?business=<id>), or for
// every business when none was asked. An answer for another scope is never shown as this one (UX-1). No answer yet, or
// an older server's fallback ({ available: false }), is left to the screen's other states.
export const sameBusiness = (answer, business) =>
  !answer || answer.available === false || (answer.businessId ?? null) === (business || null);

// ---- The page as the kit's Orders page (owner approved mock-up, 13 Dec 2026: /dev/mockups/verification-kit) ----
// Shared by the desk (documents_page) and the older screen (documents_queue). Pure: web/tests/verificationKit.test.mjs.

// The line under the page title.
export const PAGE_SUMMARY = "Check each business's registration and the owner's photo ID before they go live.";
// The tabs, in the mock-up's order, with the status each one reads (Missing documents reads its own list).
export const DOCUMENT_TABS = Object.freeze([["pending_review", "Waiting"], ["rejected", "Rejected"], ["verified", "Verified"], ["all", "All"], ["missing", "Missing documents"]]);
// The kinds a document can be, for the Filters menu.
export const KIND_OPTIONS = Object.freeze(Object.entries(KIND));

const words = (v) => String(v).replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());
const STATUS_BADGE = { pending_review: ["warning", "Waiting for review"], verified: ["success", "Verified"], rejected: ["danger", "Rejected"] };
// A document's status as a badge: tone and word (UX-14). An unknown status keeps its own word, never a blank.
export const statusBadge = (s) => STATUS_BADGE[s] ?? ["neutral", s ? words(s) : "Unknown"];
// What the row's button says: Review for a document waiting for a decision, View for one already decided.
export const reviewLabel = (s) => (s === "pending_review" ? "Review" : "View");

// A business's stage in one word, as the Businesses list says it; a draft's next step stays on that list.
export function stageWord(status) {
  if (!status) return "";
  const label = stageLabel(status);
  return label.startsWith("Draft") ? "Draft" : label;
}

// A count from the answer, or null when there is no trustworthy one (not loaded, missing, not a whole number from 0).
const countIn = (totals, key) => {
  const v = totals?.[key];
  return isCount(v) && v >= 0 && Number.isInteger(v) ? v : null;
};

// The older server's documents_queue counts waiting, verified and rejected only: All is their sum (every status it
// counted), and Missing documents isn't counted at all. One count that isn't a number gives no sum, never a partial one.
export function queueTotals(totals) {
  if (!totals || typeof totals !== "object") return {};
  const values = Object.values(totals);
  if (!values.length) return {};
  return { ...totals, all: values.every((v) => isCount(v)) ? values.reduce((a, b) => a + b, 0) : null };
}

// The card of four numbers. value is null when the count couldn't be read: the card says Not available, never 0 (UX-1).
export function statCells({ totals, oldestPendingAt = null, now = Date.now() }) {
  const waiting = countIn(totals, "pending_review");
  const since = Date.parse(oldestPendingAt ?? "");
  const oldest = waiting > 0 && Number.isFinite(since) ? ageWords(Math.max(0, (now - since) / 1000)) : "";
  return [
    { key: "pending_review", label: "Waiting for review", value: waiting, note: waiting === null ? "" : waiting === 0 ? "Nothing waiting" : oldest ? `Oldest waiting ${oldest}` : "Documents to check" },
    { key: "rejected", label: "Rejected", value: countIn(totals, "rejected"), note: "Waiting for a new upload" },
    { key: "verified", label: "Verified", value: countIn(totals, "verified"), note: "Documents accepted" },
    { key: "missing", label: "Missing documents", value: countIn(totals, "missing"), note: "Businesses still to upload" },
  ];
}

// "340 KB", "1.2 MB"; "" when the size isn't known (never "NaN KB").
export function fileSize(bytes) {
  if (!isCount(bytes) || bytes < 0) return "";
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024)).toLocaleString("en-US")} KB`;
  return `${(Math.round(bytes / (1024 * 1024) * 10) / 10).toLocaleString("en-US")} MB`;
}
// "id-front.jpg, 1.2 MB": the file name and size the list shows (never the file itself or a link, PRV-3).
export const fileLine = (doc) => [doc?.file_name, fileSize(doc?.size_bytes)].filter(Boolean).join(", ");
// How long a document has waited, in seconds: the desk's answer says (age_seconds); the older screen's doesn't, so it is
// read from the upload time. null when neither can be read; never negative.
export function docAge(doc, now = Date.now()) {
  if (isCount(doc?.age_seconds)) return Math.max(0, doc.age_seconds);
  const at = Date.parse(doc?.created_at ?? "");
  return Number.isFinite(at) ? Math.max(0, Math.round((now - at) / 1000)) : null;
}
// "2 days waiting"; "" when the age isn't known.
export function waitedWords(seconds) {
  const w = ageWords(seconds);
  return w ? `${w} waiting` : "";
}

// Search and the kind filter work on the rows already loaded: neither read searches on the server.
const has = (parts, query) => {
  const q = String(query ?? "").trim().toLowerCase();
  return !q || parts.filter(Boolean).join(" ").toLowerCase().includes(q);
};
export const matchesDocument = (doc, { query = "", kind = "" } = {}) =>
  (!kind || doc?.kind === kind) && has([doc?.business_name, kindLabel(doc?.kind), doc?.file_name], query);
export const matchesMissing = (row, { query = "", kind = "" } = {}) => {
  const missing = Array.isArray(row?.missing) ? row.missing : [];
  return (!kind || missing.includes(kind)) && has([row?.name, ...missing.map(kindLabel)], query);
};

// The line under the table. from: the first row's place in the whole list (1 based). total: the exact count for the tab,
// or null when the server gave none (then only what is shown is counted). A search or filter counts the page it searched.
export function listFooter({ status, total, from = 1, pageRows, shown, filtering }) {
  const n = (v) => v.toLocaleString("en-US");
  if (filtering) return `${n(shown)} of ${n(pageRows)} on this page ${shown === 1 ? "matches" : "match"}`;
  const order = status === "pending_review" ? "oldest first" : "newest first";
  if (isCount(total) && total > pageRows) return `Showing ${n(from)} to ${n(from + pageRows - 1)} of ${n(total)}, ${order}`;
  const count = isCount(total) ? total : pageRows;
  const what = { pending_review: "waiting", rejected: "rejected", verified: "verified" }[status] ?? (count === 1 ? "document" : "documents");
  return `${n(count)} ${what}, ${order}`;
}
// Missing documents lists every business at once (documents_missing), newest business first.
export function missingFooter({ count, shown, filtering }) {
  const n = (v) => v.toLocaleString("en-US");
  if (filtering) return `${n(shown)} of ${n(count)} ${shown === 1 ? "matches" : "match"}`;
  return count === 1 ? "1 business still to upload" : `${n(count)} businesses still to upload, newest first`;
}

// What an empty list says: what will appear here and how (UX-11). A search with no match says that instead.
const EMPTY = {
  pending_review: { title: "Nothing is waiting for review", detail: "Documents owners upload in setup appear here, oldest first." },
  rejected: { title: "No rejected documents", detail: "Documents you reject appear here until the owner uploads a new copy." },
  verified: { title: "No verified documents yet", detail: "Documents you verify appear here." },
  all: { title: "No documents yet", detail: "Documents owners upload in setup appear here." },
};
export function emptyWords(status, filtering) {
  if (filtering) return { title: "No documents on this page match", detail: "Try another search or document kind, or clear them." };
  return EMPTY[status] ?? EMPTY.all;
}
