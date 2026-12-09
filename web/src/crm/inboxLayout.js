// The Inbox, industry by industry (CRM redesign batch 1; docs/superpowers/specs/2026-12-09-crm-batch1-design.md, Inbox).
// It only orders and words what the Inbox already has: the filters the server pages by (zella_inbox_page's p_filter)
// that hold only conversations, the unread count it returns, New callback (zella_staff_create_callback through the callback form) and the
// Inbox group's other pages (Callbacks, To approve, Sending failed) with their own roles. Tested in
// web/tests/inboxLayout.test.mjs over 28 industries and 5 roles.
import { termSentence } from "../businessWorkspace.js";
import { todayFamily } from "./todayLayout.js";

// Owner, 9 Dec 2026 (D-274): calls have their own page, so the Inbox is texts and email (written channels) only. Of the
// server's filters, Unread, Texts and Email hold only conversations; its All and Needs a person also hold calls, so they
// are left out until the server can filter conversations alone (a small function change, reported to the owner).
export const INBOX_FILTER_KEYS = ["unread", "sms", "email"];
const LABEL = { unread: "Unread", sms: "Texts", email: "Email" };

// After Unread, the channel each family hears from first.
const WRITES_FIRST = new Set(["advisory", "commerce"]);   // clients and shoppers write: documents, orders and returns by email

const LEAD_ROLES = ["owner", "admin", "manager"];
const WORK_ROLES = ["owner", "admin", "manager", "staff"];

export function inboxLayout({ industry, role, term, unread = 0 }) {
  const family = todayFamily(industry);
  const s = termSentence(term);
  const n = Number(unread) || 0;
  const keys = ["unread", ...(WRITES_FIRST.has(family) ? ["email", "sms"] : ["sms", "email"])];
  return {
    family,
    title: "Inbox",
    line: n ? `${n} ${n === 1 ? "conversation" : "conversations"} unread` : `Every text and email from your ${s("customers")}`,
    filters: keys.map((k) => [k, LABEL[k]]),
    // only Unread has a count from the server; the others show none rather than a made up one
    counts: Object.fromEntries(keys.map((k) => [k, k === "unread" ? n : null])),
    unknown: `Unknown ${s("customer")}`,
    sender: term("customer"),   // who wrote a message in the thread: Patient, Guest, Client
    empty: {
      all: { title: "Nothing here yet", body: `Texts and emails from your ${s("customers")} appear here as soon as messaging is live.` },
      filtered: { title: "Nothing here", body: "No conversations match this filter." },
    },
    actions: role && role !== "viewer" ? [{ key: "callback", label: "New callback", icon: "phone_callback", primary: true }] : [],
    links: [
      { page: "calls", label: "Calls", icon: "call" },
      { page: "callbacks", label: "Callbacks", icon: "phone_callback" },
      WORK_ROLES.includes(role) && { page: "drafts", label: "To approve", icon: "rule" },
      LEAD_ROLES.includes(role) && { page: "failed", label: "Sending failed", icon: "error" },
    ].filter(Boolean),
  };
}
