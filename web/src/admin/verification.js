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
  STALE: "Someone else decided this document while you were looking. It's been reloaded with their decision.",
  REPLACED: "The owner uploaded a newer copy. It's been reloaded so you review the newest one.",
  NO_CHANGE: "This document already has that decision. Nothing was changed.",
  CHECKS_INCOMPLETE: "Tick all three checks before verifying. Nothing was changed.",
  REASON_REQUIRED: "Write a reason of 10 to 500 characters. The owner sees it. Nothing was changed.",
  NOT_ALLOWED: "Your role can't decide documents. Nothing was changed.",
  MFA_REQUIRED: "Sign in again with two step sign in, then try again. Nothing was changed.",
  NOT_FOUND: "This document no longer exists. The list has been reloaded.",
  INVALID_INPUT: "That decision couldn't be read. Nothing was changed. Try again.",
};
// the server's code in words; anything else keeps the server's own words (already plain)
export const decideError = (e) => REFUSAL[e?.code] ?? (e?.message || "That didn't work. Nothing was changed. Try again.");
