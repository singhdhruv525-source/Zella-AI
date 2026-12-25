// Support ticket words, shared by the Support page (SupportTickets.jsx) and a business's Support tab
// (business/SupportTab.jsx), so a ticket reads the same in both places.
import { EMPTY } from "./lib/format.js";

export const STATUSES = [["open", "Open"], ["in_progress", "In progress"], ["resolved", "Resolved"], ["closed", "Closed"]];
export const PRIORITIES = [["low", "Low"], ["normal", "Normal"], ["high", "High"], ["urgent", "Urgent"]];
export const STATUS_TONE = { open: "warning", in_progress: "info", resolved: "success", closed: "neutral" };
export const PRIORITY_TONE = { low: "neutral", normal: "neutral", high: "warning", urgent: "danger" };
export const label = (pairs, key) => pairs.find(([k]) => k === key)?.[1] ?? key;
// Categories are a fixed list (owner, 20 Dec 2026): the stable key is stored (the database checks it,
// sql/zella_support_ticket_categories.sql, and so does the edge function) and these words are shown.
export const CATEGORIES = [["calls", "Calls"], ["texts_email", "Texts and email"], ["calendar", "Calendar and bookings"], ["billing", "Billing"],
  ["setup", "Setup"], ["account", "Account and access"], ["other", "Other"]];
// a listed key shows its words; an older ticket's free typed category shows as typed, with a capital, never as a key
export const categoryText = (c) => {
  const listed = CATEGORIES.find(([k]) => k === c);
  if (listed) return listed[1];
  const t = String(c ?? "").replace(/_/g, " ").trim();
  return t ? t.charAt(0).toUpperCase() + t.slice(1) : "";
};
// What a business asked for from its Settings (metadata.kind, sql/zella_business_request_category.sql): the four the
// form offers, and the two sent from the plan pages. The category says what the ticket is about, this what was asked.
export const REQUEST_KINDS = [["support", "Question or help"], ["issue", "Something isn't working"], ["feature", "Feature request"], ["feedback", "Feedback"]];
const ALL_KINDS = [...REQUEST_KINDS, ["plan_change", "Plan change request"], ["cancellation", "Cancellation request"]];
const kindText = (t) => ALL_KINDS.find(([k]) => k === (t.kind ?? t.metadata?.kind))?.[1] ?? "";
// for the business: what they asked for; a ticket without a kind (opened by staff) shows its category
export const requestType = (t) => kindText(t) || categoryText(t.category) || EMPTY;
// for the support team: the kind, and the category too unless it only says Other
export const ticketTopic = (t) => [kindText(t), kindText(t) && t.category === "other" ? "" : categoryText(t.category)].filter(Boolean).join(". ");

// A ticket's subject is the business's own words: the server sends it only to an admin with Support access (business_detail's
// ticketSubjectsShown). Without it a ticket is named by its category, and its list says why (CodeAnt on #1021), in the one
// sentence every screen uses for it (copy/ticketWords.js TICKET_WORDS_NEED_SUPPORT)
export const ticketTitle = (t, words) => (words ? t?.subject || "No subject" : categoryText(t?.category) || "Support ticket");
