// Messaging, one page in the UI Kit (owner, 20 Dec 2026: five tabs; sender settings on the Providers page; a customer's
// email address masked by the database; a sender change needs a reason). The tabs, their addresses and the old ones,
// the words for a message's state, a template's name in words, and the sender check. The database decides everything
// (NN-6); these only put its answers in words. Pure: web/tests/messagingKit.test.mjs.

export const TABS = Object.freeze([
  ["overview", "Overview"], ["delivery", "Delivery"], ["templates", "Templates"], ["business-emails", "Emails to businesses"], ["consent", "Consent"],
]);
const KEYS = new Set(TABS.map(([k]) => k));

// The tab for /messaging/<sub>, and where an old address goes: Texts and Emails are Delivery with that filter, Consent
// & opt outs is Consent, Senders & providers is the Providers page (the services that send: Telnyx and Resend).
export function routeFor(sub) {
  if (!sub) return { tab: "overview" };
  if (KEYS.has(sub)) return { tab: sub };
  if (sub === "sms") return { tab: "delivery", channel: "sms", redirect: "/messaging/delivery" };
  if (sub === "email") return { tab: "delivery", channel: "email", redirect: "/messaging/delivery" };
  if (sub === "compliance") return { tab: "consent", redirect: "/messaging/consent" };
  if (sub === "providers") return { tab: "overview", redirect: "/providers/telnyx", away: true };
  return { tab: "overview", redirect: "/messaging" };
}
export const tabPath = (tab) => (tab === "overview" ? "/messaging" : `/messaging/${tab}`);

export const CHANNELS = Object.freeze([["all", "All"], ["sms", "Texts"], ["email", "Emails"]]);
// Delivery reads one list per channel (zella_admin_messages); All reads both and shows them newest first.
export const channelsFor = (choice) => (choice === "sms" ? ["sms"] : choice === "email" ? ["email"] : ["sms", "email"]);
export function mergeNewest(lists) {
  const rows = lists.flatMap(({ channel, rows: r }) => (r ?? []).map((row) => ({ ...row, channel })));
  return rows.sort((a, b) => String(b.created_at).localeCompare(String(a.created_at)) || String(a.id).localeCompare(String(b.id)));
}

export const STATUSES = Object.freeze(["queued", "sent", "delivered", "failed", "received", "dry_run", "blocked"]);
const STATUS = {
  queued: ["Waiting", "neutral"], sent: ["Sent", "info"], delivered: ["Delivered", "success"], failed: ["Failed", "danger"],
  received: ["Received", "info"], dry_run: ["Test mode, not sent", "neutral"], blocked: ["Blocked", "warning"],
};
// "Sent", never "Delivered", without a receipt (REQ-MSG-12): only the server's delivered says Delivered
export function statusWords(s) {
  const [word, tone] = STATUS[s] ?? [String(s ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase()) || "Not known", "neutral"];
  return { word, tone };
}

const KIND = { reminder: "Appointment reminder", follow_up: "Follow up", staff_alert: "Staff alert", owner_email: "Email to the owner", inbound: "From a customer", other: "Other" };
export const kindWords = (k) => KIND[k] ?? "Other";

// missed_call_follow_up -> "Missed call follow up": a template's name in words, never its key
export function templateName(key) {
  const t = String(key ?? "").replace(/[_.]+/g, " ").trim();
  return t ? t[0].toUpperCase() + t.slice(1) : "Template";
}

// the sender change: a reason of 10 to 500 characters and a value the database takes (it checks both again)
export function senderCheck(key, value, reason) {
  const v = String(value ?? "").trim();
  const n = [...String(reason ?? "").trim()].length;
  if (key === "sms_from_number" && v && !/^\+[1-9]\d{7,14}$/.test(v.replace(/[\s()-]/g, ""))) return "Enter the number with its country code, like +15551234567.";
  if (key === "email_from_address" && v && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) return "Enter a valid email address.";
  if (n < 10) return "Write a reason of at least 10 characters.";
  if (n > 500) return "Keep the reason to 500 characters.";
  return "";
}
export const SENDER_FOR = Object.freeze({ telnyx: "sms_from_number", resend: "email_from_address" });

// a reason typed for Send again or Show the message: at least 3 characters, as the database asks (zella_admin_reason)
export function reasonError(text) {
  const n = [...String(text ?? "").trim()].length;
  if (n < 3) return "Give a short reason. It goes in the activity log.";
  if (n > 300) return "Keep the reason to 300 characters.";
  return "";
}
