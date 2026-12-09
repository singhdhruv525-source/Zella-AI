// Calls, its own page again (owner, 9 Dec 2026, D-274; CRM redesign batch 1; the batch-1 design doc, "Calls"). It only
// orders and words what the Calls page already has: the six filters the server pages by (zella_calls_page's p_filter),
// the count of missed calls still waiting for a follow up it returns (missed_open), the call's own pane (recording,
// transcript, summary, call back, schedule a callback, create a lead, mark followed up), New callback, and links to the
// Inbox group. Tested in web/tests/callsLayout.test.mjs over 28 industries and 5 roles.
import { termSentence } from "../businessWorkspace.js";
import { todayFamily } from "./todayLayout.js";

export const CALL_FILTER_KEYS = ["all", "missed", "human", "ai", "answered", "recorded"];
const LABEL = { all: "All", missed: "Missed", human: "Needs a person", ai: "AI answered", answered: "Answered", recorded: "Recordings" };

// The tab each family looks at first. Field service opens on Missed: a missed call is a lost job.
const ORDER = {
  field: ["missed", "all", "human", "ai", "answered", "recorded"],
  health: ["all", "human", "missed", "ai", "answered", "recorded"],   // a caller waiting for the front desk comes first
};
const DEFAULT = ["all", "missed", "human", "ai", "answered", "recorded"];

// focus: a filter asked for from elsewhere (Today's Missed calls figure opens "missed"); anything else is ignored.
export function callsLayout({ industry, role, term, missedOpen = 0, focus }) {
  const family = todayFamily(industry);
  const s = termSentence(term);
  const keys = ORDER[family] ?? DEFAULT;
  const n = Number(missedOpen) || 0;
  return {
    family,
    title: "Calls",
    line: n ? `${n} missed ${n === 1 ? "call" : "calls"} still waiting for a follow up`
      : `Every call from your ${s("customers")}, what came of it, and who is following up`,
    filters: keys.map((k) => [k, LABEL[k]]),
    initial: CALL_FILTER_KEYS.includes(focus) ? focus : keys[0],
    empty: {
      all: { title: "No calls yet", body: "Calls appear here once your phone line is live." },
      filtered: { title: "No calls match", body: "Try another filter." },
    },
    actions: role && role !== "viewer" ? [{ key: "callback", label: "New callback", icon: "phone_callback", primary: true }] : [],
    links: [
      { page: "inbox", label: "Inbox", icon: "inbox" },
      { page: "callbacks", label: "Callbacks", icon: "phone_callback" },
    ],
  };
}
