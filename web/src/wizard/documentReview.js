// A document decision from the setup wizard's owner step, in the shape the server requires (document_review): the
// status the admin saw (refused as STALE when it moved on), the Verification desk's three checks (all true to verify,
// else CHECKS_INCOMPLETE) and, to reject, a reason of 10 to 500 characters (else REASON_REQUIRED). The server decides;
// this only keeps the button off until the request could pass. Pure; tested in web/tests/ownerDocumentReview.test.mjs.
import { CHECKS, checksComplete } from "../admin/verification.js";

export const reasonReady = (note) => {
  const n = String(note ?? "").trim().length;
  return n >= 10 && n <= 500;
};

// doc: the document as shown; status: "verified" | "rejected"; checks: { name_matches, current, readable }.
// Returns the request body, or null when it would be refused.
export function reviewRequest(doc, status, checks, note) {
  if (status === "verified" && !checksComplete(checks)) return null;
  if (status === "rejected" && !reasonReady(note)) return null;
  return {
    documentId: doc.id, status, expectedStatus: doc.status,
    checks: Object.fromEntries(CHECKS.map(({ key }) => [key, checks?.[key] === true])),
    note: status === "rejected" ? String(note).trim() : "",
  };
}
