// The Calls item is one page with tabs (owner approved 22 Dec 2026; D-353, ARCHITECTURE 18.4b). Which tabs a person has,
// their addresses (the ones the pages always had, so every saved link still works) and what the list asks the server.
// Pure: tests/callsHub.test.mjs.
import { callFromLink } from "../emergencyEmailState.js";
import { rangeBounds } from "../home/homeReads.js";

export const TABS = [
  { id: "all", page: "calls", label: "All" },
  { id: "missed", page: "calls", label: "Missed", noun: "waiting for a follow up" },
  { id: "attention", page: "attention", label: "Needs attention", noun: "waiting" },
  { id: "callbacks", page: "callbacks", label: "Callbacks", noun: "late" },
  { id: "transcripts", page: "transcripts", label: "Transcripts" },
];
export const CALL_PAGES = ["calls", "attention", "callbacks", "transcripts"];
export const LIST_TABS = ["all", "missed", "transcripts"];

// can: (page) => is it in this person's menu (module, plan and role; the database decides again)
export const tabsFor = (can, counts) => TABS.filter((t) => can(t.page)).map((t) => ({ ...t, count: counts[t.id] ?? 0 }));

const byId = (id) => TABS.find((t) => t.id === id) ?? TABS[0];
export const tabHref = (base, id) => `${base}/${byId(id).page}${id === "missed" ? "?show=missed" : ""}`;
export const callHref = (base, id, call) => `${tabHref(base, id)}${id === "missed" ? "&" : "?"}call=${call}`;

// On a phone the Calls page stays in the background while another page is open: it reads the address only while it is its own.
const here = (path, page, base) => path.replace(/\/+$/, "") === `${base}/${page}`;
export const callIn = (path, page, search, base) => (here(path, page, base) ? callFromLink(search) : null);
export const tabIn = (path, page, search, base) => (page !== "calls" ? page : here(path, page, base) && new URLSearchParams(search).get("show") === "missed" ? "missed" : "all");

// The Filters menu. Missed calls have their own tab, so that choice is only on Transcripts.
export const FILTERS = [["all", "All calls"], ["answered", "Answered"], ["missed", "Missed"], ["ai", "Handled by the AI receptionist"], ["human", "Needs a person"], ["recorded", "With a recording"]];
export const filtersOn = (tab) => (tab === "transcripts" ? FILTERS : FILTERS.filter(([key]) => key !== "missed"));
export const filterOf = (tab, filter) => (tab === "missed" ? "missed" : filtersOn(tab).some(([key]) => key === filter) ? filter : "all");

// basic: zella_calls_search_page isn't on the server yet, so the list is zella_calls_page's, without search and days.
export function listArgs({ businessId, tab, filter, search, range, tz, basic }) {
  const args = { p_business_id: businessId, p_filter: filterOf(tab, filter), p_transcripts_only: tab === "transcripts" };
  if (basic) return args;
  const days = range ? rangeBounds(range, tz) : null;
  return { ...args, p_search: search.trim() || null, p_from: days?.start.toISOString() ?? null, p_to: days?.end.toISOString() ?? null };
}
export const missingFunction = (error) => error?.code === "PGRST202" || error?.code === "42883";
