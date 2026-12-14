// The wording callers hear when recording is on, English and, beside it, Spanish, for the Recording policy panel
// (owner, 14 Dec 2026, "Yes spanish as well"; owner-provision-business retention.ts, sql/zella_recording_per_plan.sql).
// A business records only when there is wording for every language its AI receptionist speaks.

// the database has the Spanish setting (sql/zella_recording_per_plan.sql applied)
export const hasSpanish = (p) => typeof p?.disclosure_es === "string";

const quoted = (t) => (t ? `"${t}"` : "");

export function disclosureFacts(p) {
  if (!hasSpanish(p)) return [["What callers hear when recording is on", quoted(p.disclosure) || "Not set yet. Legal provides the wording."]];
  return [
    ["What English callers hear when recording is on", quoted(p.disclosure) || "Not set yet. Legal provides the wording."],
    ["What Spanish callers hear when recording is on",
      quoted(p.disclosure_es) || "Not set yet. A business whose AI receptionist speaks Spanish doesn't record until legal provides it."],
  ];
}

export function legalDialog(p, legal) {
  return legal ? { legal: true, disclosure: p.disclosure ?? "", ...(hasSpanish(p) ? { disclosureEs: p.disclosure_es } : {}) } : { legal: false };
}

// approval sends what was typed; a withdrawal keeps both saved wordings
export function legalPayload(dialog, p, reason) {
  const disclosure = dialog.legal ? dialog.disclosure : p.disclosure;
  const payload = { approved: dialog.legal, disclosure };
  if (hasSpanish(p)) payload.disclosureEs = dialog.legal ? (dialog.disclosureEs ?? "") : p.disclosure_es;
  return { ...payload, reason, confirm: "APPROVED" };
}
