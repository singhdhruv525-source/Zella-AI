// Business and owner verification on one business's page (owner decision 3 Dec 2026: it opens from a button at the top
// right of the header, in the admin's side panel). The two documents a business sends and one status for the button,
// only from what business_detail sent; the decisions themselves are the database's (zella_admin_document_decide).
// Pure: web/tests/businessPageTabs.test.mjs.

export const VERIFICATION_DOCS = Object.freeze([
  ["business_registration", "Business registration"],
  ["owner_identity", "Owner's photo ID"],
]);

// { available, word, tone, rows: [{ kind, title, ok, detail }] }. The word always says the state (UX-14); the tone only
// supports it. Order of what matters: a rejection, then one waiting, then all verified, then what's missing.
export function verificationOf(data) {
  if (data?.documentsAvailable === false) return { available: false, word: "Not set up", tone: "neutral", rows: [] };
  const docs = Array.isArray(data?.documents) ? data.documents : [];
  const rows = VERIFICATION_DOCS.map(([kind, title]) => {
    const doc = docs.find((d) => d.kind === kind);
    const status = !doc ? "missing" : doc.status === "verified" ? "verified" : doc.status === "rejected" ? "rejected" : "waiting";
    const detail = status === "missing" ? "Not uploaded" : status === "verified" ? "Verified"
      : status === "rejected" ? `Rejected: ${doc.review_note ?? "no reason given"}` : "Waiting for review";
    return { kind, title, ok: status === "verified", detail, status };
  });
  const has = (s) => rows.some((r) => r.status === s);
  const verified = rows.filter((r) => r.status === "verified").length;
  const [word, tone] = has("rejected") ? ["Rejected", "danger"]
    : has("waiting") ? ["Waiting for review", "warning"]
    : verified === rows.length ? ["Verified", "success"]
    : verified ? [`${verified} of ${rows.length} verified`, "warning"]
    : ["Not uploaded", "neutral"];
  return { available: true, word, tone, rows: rows.map(({ status: _s, ...r }) => r) };
}
