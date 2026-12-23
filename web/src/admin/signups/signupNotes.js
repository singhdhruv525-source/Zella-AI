// Staff notes on a signup: the words and rules that need no server (sql/zella_signup_drafts.sql, owner 21 Dec 2026).
// The server is the authority: 1 to 2000 characters, card numbers masked (D-347), keys refused, never the business's.
export const NOTE_LIMIT = 2000;

export function noteProblem(text) {
  const t = String(text ?? "").trim();
  if (!t) return "Write a note first.";
  if (t.length > NOTE_LIMIT) return `Keep it to ${NOTE_LIMIT} characters.`;
  return null;
}

const WORDS = {
  NO_KEYS: "That looks like a payment or app key. Keys never go in notes, so it wasn't saved.",
  NOT_ALLOWED: "Only Zella Voice owners and support staff can add notes.",
  RATE_LIMITED: "Too many notes at once. Try again in a minute.",
  INVALID_INPUT: "A note needs 1 to 2000 characters.",
  NOT_FOUND: "This signup is no longer here. Try again from the Signups list.",
};
export const noteRefusal = (e) => WORDS[e?.code] ?? "The note couldn't be saved. Try again.";
