// Support ticket words, shared by the Support page (SupportTickets.jsx) and a business's Support tab
// (business/SupportTab.jsx), so a ticket reads the same in both places.
export const STATUSES = [["open", "Open"], ["in_progress", "In progress"], ["resolved", "Resolved"], ["closed", "Closed"]];
export const PRIORITIES = [["low", "Low"], ["normal", "Normal"], ["high", "High"], ["urgent", "Urgent"]];
export const STATUS_TONE = { open: "warning", in_progress: "info", resolved: "success", closed: "neutral" };
export const PRIORITY_TONE = { low: "neutral", normal: "neutral", high: "warning", urgent: "danger" };
export const label = (pairs, key) => pairs.find(([k]) => k === key)?.[1] ?? key;
// categories are stored as typed ("technical", "billing"); show them with a capital ("Technical", "Billing")
export const categoryText = (c) => {
  const t = String(c ?? "").replace(/_/g, " ").trim();
  return t ? t.charAt(0).toUpperCase() + t.slice(1) : "";
};
