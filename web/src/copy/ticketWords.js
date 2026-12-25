// What a support ticket says is the business's own words, and the server sends it only to an admin with Support access (support.manage). Without it the
// server leaves the subject out of a business's ticket list (business_detail's ticketSubjectsShown, #1021), leaves the words out of the audit record it
// sends and marks the entry (ticket_words_hidden), and the database keeps an alert that may hold them from the bell (owner-provision-business/
// ticket_words.ts, sql/zella_ticket_subjects.sql). Each screen then says so in a sentence, never with an empty state that reads as "nothing here"
// (audit of 25 Dec 2026). The one place for that sentence: a business's Support tab, its Activity list, the Audit logs entry and the bell all read it here.
export const TICKET_WORDS_NEED_SUPPORT = "You need Support access to see what a ticket says.";
// what the server puts where the words were (the same text as ticket_words.ts TICKET_WORDS_HIDDEN; web/tests/ticketWords.test.mjs keeps them the same)
export const TICKET_WORDS_HIDDEN = "Not shown. Needs Support access.";

// The permission that lets an admin read what a ticket says (the same as ticket_words.ts TICKET_WORDS_PERMISSION; web/tests/ticketWords.test.mjs keeps them the same)
export const TICKET_WORDS_PERMISSION = "support.manage";

// A business's ticket list: are the subjects on the page? The server says so (business_detail's ticketSubjectsShown). A server from before that answer, or one
// rolled back to it, sends no answer and may send every subject: then only this admin's own Support access counts, so nobody without it reads them. Anything
// that is not true, false or absent is a no, and so is a permission check that fails (CodeAnt on #1025; "not false" used to read as shown).
export function ticketSubjectsMayShow(answer, can) {
  if (answer === true) return true;
  if (answer !== undefined && answer !== null) return false;
  try { return typeof can === "function" && can(TICKET_WORDS_PERMISSION) === true; } catch { return false; }
}

// the server left words out of this audit entry
export const ticketWordsHidden = (log) => log?.ticket_words_hidden === true;

// One entry's lines for a list (a business's Activity): its own lines (sectionKit.js activityLines), without the ones that only repeat the server's stand
// in, then the sentence. An entry with nothing left out keeps its lines exactly as they are.
export function auditLinesFor(log, own) {
  const lines = Array.isArray(own) ? own : [];
  return ticketWordsHidden(log) ? [...lines.filter((l) => !String(l).includes(TICKET_WORDS_HIDDEN)), TICKET_WORDS_NEED_SUPPORT] : lines;
}

// The bell: how many open alerts the database keeps from this admin (zella_admin_alerts_left_out). Nothing to say for none, or for no number.
export function alertsLeftOutText(n) {
  if (!Number.isInteger(n) || n < 1) return "";
  return n === 1 ? "1 open alert about a support ticket is not listed here." : `${n.toLocaleString("en-US")} open alerts about support tickets are not listed here.`;
}

// The audit export: in how many of the file's entries the server left a ticket's words out
export function exportLeftOutText(n) {
  if (!Number.isInteger(n) || n < 1) return "";
  return `What a ticket says is left out of ${n === 1 ? "1 entry" : `${n.toLocaleString("en-US")} entries`}.`;
}
