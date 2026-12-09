// The Inbox, industry by industry (CRM redesign batch 1; docs/superpowers/specs/2026-12-09-crm-batch1-design.md, Inbox).
// It only orders and words what the Inbox already has: the filters the server pages by (zella_inbox_page's p_filter)
// that hold only conversations, the unread count it returns, New callback (zella_staff_create_callback through the callback form) and the
// Inbox group's other pages (Callbacks, To approve, Sending failed) with their own roles. Tested in
// web/tests/inboxLayout.test.mjs over 28 industries and 5 roles.
import { termSentence } from "../businessWorkspace.js";
import { todayFamily } from "./todayLayout.js";

// Owner, 9 Dec 2026 (D-274): calls have their own page, so the Inbox is texts and email (written channels) only. All and
// Needs a person are the server's conversation-only filters messages and messages_human (sql/zella_inbox_messages_filters.sql,
// owner: "Yes, add both"; built, not applied: until it is, those two tabs say the Inbox couldn't load). Unread, Texts and
// Email held only conversations already. The server's all, calls, missed and human (which hold calls) are not used.
export const INBOX_FILTER_KEYS = ["messages", "unread", "messages_human", "sms", "email"];
const LABEL = { messages: "All", unread: "Unread", messages_human: "Needs a person", sms: "Texts", email: "Email" };

// After All, each family's order.
const ORDER = {
  field: ["unread", "messages_human", "sms", "email"],
  health: ["messages_human", "unread", "sms", "email"],   // a patient waiting for the front desk comes first
  advisory: ["unread", "email", "sms", "messages_human"],  // clients write: documents and questions by email
  commerce: ["unread", "email", "sms", "messages_human"],  // order and return questions by email
};
const DEFAULT_ORDER = ["unread", "sms", "email", "messages_human"];   // customers text to confirm, move and ask

const LEAD_ROLES = ["owner", "admin", "manager"];
const WORK_ROLES = ["owner", "admin", "manager", "staff"];

export function inboxLayout({ industry, role, term, unread = 0 }) {
  const family = todayFamily(industry);
  const s = termSentence(term);
  const n = Number(unread) || 0;
  const keys = ["messages", ...(ORDER[family] ?? DEFAULT_ORDER)];
  return {
    family,
    title: "Inbox",
    line: n ? `${n} ${n === 1 ? "conversation" : "conversations"} unread` : `Every text and email from your ${s("customers")}`,
    filters: keys.map((k) => [k, LABEL[k]]),
    initial: "messages",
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
