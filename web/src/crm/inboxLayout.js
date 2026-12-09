// The Inbox, industry by industry (CRM redesign batch 1; docs/superpowers/specs/2026-12-09-crm-batch1-design.md, Inbox).
// It only orders and words what the Inbox already has: the seven filters the server pages by (zella_inbox_page's
// p_filter), the unread count it returns, New callback (zella_staff_create_callback through the callback form) and the
// Inbox group's other pages (Callbacks, To approve, Sending failed) with their own roles. Tested in
// web/tests/inboxLayout.test.mjs over 28 industries and 5 roles.
import { termSentence } from "../businessWorkspace.js";
import { todayFamily } from "./todayLayout.js";

export const INBOX_FILTER_KEYS = ["all", "unread", "calls", "sms", "email", "missed", "human"];
const LABEL = { all: "All", unread: "Unread", calls: "Calls", sms: "Texts", email: "Email", missed: "Missed calls", human: "Needs a person" };

// After All and Unread, the channel each family hears from first.
const ORDER = {
  field: ["missed", "human", "calls", "sms", "email"],        // a missed call is a lost job
  health: ["human", "calls", "sms", "missed", "email"],       // a caller waiting for the front desk comes first
  hospitality: ["sms", "calls", "missed", "human", "email"],  // reservations are confirmed and changed by text
  beauty: ["sms", "calls", "missed", "human", "email"],       // clients text to book and to move
  learning: ["calls", "sms", "email", "missed", "human"],
  advisory: ["email", "calls", "missed", "human", "sms"],     // clients write; documents and questions come by email
  auto: ["calls", "missed", "sms", "human", "email"],
  commerce: ["email", "sms", "calls", "missed", "human"],     // order and return questions come by email and text
  general: ["calls", "sms", "email", "missed", "human"],
};

const LEAD_ROLES = ["owner", "admin", "manager"];
const WORK_ROLES = ["owner", "admin", "manager", "staff"];

export function inboxLayout({ industry, role, term, unread = 0 }) {
  const family = todayFamily(industry);
  const s = termSentence(term);
  const n = Number(unread) || 0;
  const keys = ["all", "unread", ...ORDER[family]];
  return {
    family,
    title: "Inbox",
    line: n ? `${n} ${n === 1 ? "conversation" : "conversations"} unread` : `Every call, text and email from your ${s("customers")}`,
    filters: keys.map((k) => [k, LABEL[k]]),
    // only Unread has a count from the server; the others show none rather than a made up one
    counts: Object.fromEntries(keys.map((k) => [k, k === "unread" ? n : null])),
    unknown: `Unknown ${s("customer")}`,
    sender: term("customer"),   // who wrote a message in the thread: Patient, Guest, Client
    empty: {
      all: { title: "Nothing here yet", body: `Calls, texts and emails from your ${s("customers")} appear here as soon as your phone line and messaging are live.` },
      filtered: { title: "Nothing here", body: "No conversations match this filter." },
    },
    actions: role && role !== "viewer" ? [{ key: "callback", label: "New callback", icon: "phone_callback", primary: true }] : [],
    links: [
      { page: "callbacks", label: "Callbacks", icon: "phone_callback" },
      WORK_ROLES.includes(role) && { page: "drafts", label: "To approve", icon: "rule" },
      LEAD_ROLES.includes(role) && { page: "failed", label: "Sending failed", icon: "error" },
    ].filter(Boolean),
  };
}
