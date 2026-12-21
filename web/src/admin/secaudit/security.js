// Security and abuse in the UI Kit (owner approved mock-up, 20 Dec 2026): the tabs, the platform defaults' cards and
// what one card's Save sends. Pure: web/tests/securityAuditKit.test.mjs.

// The platform defaults, one card each; each card saves only its own values (owner, 20 Dec 2026)
export const POLICY = [
  ["Detection", "When a sender is flagged.", [
    ["repeat_call_limit", "Calls from one number before flagging", "calls"],
    ["repeat_window_minutes", "Within", "minutes"],
    ["sms_flood_limit", "Texts from one number per hour before flagging", "texts"],
    ["email_flood_limit", "Emails from one sender per hour before flagging", "emails"],
    ["booking_daily_limit", "Online bookings per contact per day", "bookings"],
  ]],
  ["Risk scores", "How a score turns into a risk level, and how long an automatic restriction lasts.", [
    ["medium_score", "Medium risk from score", "points"],
    ["high_score", "High risk from score", "points"],
    ["auto_restrict_hours", "Automatic restriction lasts", "hours"],
  ]],
  ["Alerts and keeping", "When Zella Voice admins are told, and how long incidents are kept.", [
    ["calls_per_hour_alert", "Alert admins when a business gets this many calls in an hour", "calls"],
    ["incidents_per_day_alert", "Alert admins when one sender reaches this many contacts in a day", "contacts"],
    ["notify_cooldown_per_hour", "Most high risk emails to a business per hour", "emails"],
    ["retention_days", "Keep incidents for", "days"],
  ]],
];
// One card's save: its own fields, merged over the saved policy, so another card's unsaved edits are never sent
export function cardPolicy(saved, fields, form) {
  const out = {};
  for (const [, , cardFields] of POLICY) for (const [k] of cardFields) if (saved?.[k] !== undefined && saved?.[k] !== null && saved?.[k] !== "") out[k] = Number(saved[k]);
  for (const [k] of fields) if (form[k] !== undefined && form[k] !== null && form[k] !== "") out[k] = Number(form[k]);
  return out;
}
// After a reload (another card saved, or Refresh): a field edited here and not saved keeps its edit; an untouched one
// takes the new saved value, so one card's save never discards another card's unsaved edits
export function rebaseForm(before, after, fields, form) {
  const out = {};
  for (const [k] of fields) {
    const untouched = String(form[k] ?? "") === String(before?.[k] ?? "");
    out[k] = untouched ? after?.[k] ?? "" : form[k];
  }
  return out;
}

// Four tabs (owner, 20 Dec 2026). Old tab names open the tab that holds them now.
export const TABS = [["overview", "Overview"], ["incidents", "Incidents"], ["coverage", "Protection by business"], ["rules", "Rules"]];
const MOVED_TABS = { policy: "rules", automation: "rules" };
export function tabFrom(hash) {
  const key = String(hash ?? "").replace(/^#/, "");
  const moved = MOVED_TABS[key] ?? key;
  return TABS.some(([k]) => k === moved) ? moved : "overview";
}

// What Block everywhere says when the server answers (spam_admin_incident_block; owner, 20 Dec 2026)
export function blockedText(r) {
  return r?.existing ? "This sender was already blocked for every business. Nothing was changed."
    : "Blocked for every business. The rule is on the Rules tab, where it can be removed.";
}
