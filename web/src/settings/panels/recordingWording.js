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

// whether calls read this policy (zella_recording_policies live_call_path; true once sql/zella_recording_per_plan.sql is
// applied, where the assistant and the opening follow it)
export function phoneAssistantLine(p) {
  return p?.live_call_path
    ? "Calls follow this policy. A call is recorded, and its transcript kept, only with legal approval, a plan that includes call recording, the business's own choice, and approved wording for every language its AI receptionist speaks. A caller who asks not to be recorded has nothing of that call kept by Zella Voice; the copy at the voice provider is deleted once provider deletion is switched on."
    : "Doesn't read this policy yet. Connecting it to live calls is a separate change that needs its own approval; until then Vapi's own settings decide.";
}

// Why a business's recording can't be switched on now, or "" when it can: legal approval first, then deletion at the
// voice provider must be on (owner, 15 Dec 2026, D-304; provider_deletion_on from recording_policy_get, null when it
// couldn't be read). The database refuses either way.
export function recordingOnBlock(p) {
  if (!p?.legal_approved) return "Recording can't be switched on until legal approval is recorded.";
  if (p.provider_deletion_on === null) return "Whether deletion at the voice provider is on couldn't be checked, so recording can't be turned on now. Reload to try again.";
  if (p.provider_deletion_on !== true) return "Recording can be turned on once deletion at the voice provider is switched on.";
  return "";
}
