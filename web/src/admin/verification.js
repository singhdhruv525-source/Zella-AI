// The Verification desk's words and rules that need no server (owner approved the mock-up, 1 Dec 2026, screen 2).
// The decision rules themselves are the database's (zella_admin_document_decide); these only explain them.
// Pure: web/tests/verificationDesk.test.mjs.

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
// grey under a day, amber up to 3 days, red after (the word is always beside it)
export const ageTone = (seconds) => (seconds < 86400 ? "neutral" : seconds <= 3 * 86400 ? "warning" : "danger");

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
