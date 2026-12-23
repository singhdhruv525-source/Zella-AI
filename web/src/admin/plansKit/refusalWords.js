// The Plans and offers page's refusals in words (io.js re-exports them as refusal).
const REFUSALS = {
  OWNER_ONLY: "Only a Zella Voice owner can do this.",
  NOT_ALLOWED: "Your role can't do this.",
  RULE_FIXED: "Every offer needs approval. This rule can't be changed.",
  RULE_UNAVAILABLE: "This rule needs something Zella Voice doesn't have yet.",
  BAD_CONFIG: "Use whole numbers for the settings.",
  SECOND_PERSON_NEEDED: "Another owner has to approve it: nobody approves their own offer.",
  NOTE_REQUIRED: "Write a note saying why.",
  BAD_TRANSITION: "This offer changed meanwhile. Refresh and check.",
  CODE_TAKEN: "That code is already used by another offer.",
  MFA_REQUIRED: "Sign in again with your second step first.",
};
// a refusal in words. Nothing was changed is said only when nothing was: after a step that already saved (a draft saved,
// then sending it for approval refused) the caller passes { changed: true } (CodeAnt on #865)
export function refusalWords(e, { changed = false } = {}) {
  const tail = changed ? "" : " Nothing was changed.";
  const raw = `${e?.code ?? ""} ${e?.message ?? ""}`;
  const key = Object.keys(REFUSALS).find((k) => raw.includes(k));
  if (key) return `${REFUSALS[key]}${tail}`;
  const msg = String(e?.message ?? "").trim();
  return msg ? `${msg.replace(/\.$/, "")}.${tail}` : "That didn't go through. Check your connection and try again.";
}
