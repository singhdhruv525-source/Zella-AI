// The Calls page (owner approved 23 Dec 2026; D-367, ARCHITECTURE 18.4b): one row of choices on top, the list, and the open call beside
// it. Which choices a person has, their addresses (every address the pages ever had still works) and what the list asks the server.
// Pure: tests/callsHub.test.mjs.
import { rangeBounds } from "../home/homeReads.js";

// page: the menu page whose gate (module, plan, role) decides whether the choice is there. To do opens for whoever has any of its pages.
export const VIEWS = [
  { id: "todo", pages: ["attention", "callbacks"], label: "To do", noun: "waiting" },
  { id: "all", pages: ["calls"], label: "All calls" },
  { id: "missed", pages: ["calls"], label: "Missed" },
  { id: "spam", pages: ["calls", "spam"], every: true, label: "Spam", noun: "to check" },
];
export const CALL_PAGES = ["calls", "attention", "callbacks", "transcripts"];

// can: (page) => is it in this person's menu (module, plan and role; the database decides again)
export const viewsFor = (can, counts) => VIEWS.filter((v) => (v.every ? v.pages.every(can) : v.pages.some(can))).map((v) => ({ ...v, count: counts[v.id] ?? 0 }));

// Without the Calls page (a plan that hasn't it) To do keeps the address it had.
export const viewHref = (base, id, can) => (id !== "todo" ? `${base}/calls?show=${id}` : `${base}/${can("calls") ? "calls" : can("attention") ? "attention" : "callbacks"}`);

// Something open stays in the address of the list it was opened from: ?call=<id>, or ?callback=<id> for one no call belongs to.
export const itemHref = (path, search, { call, callback }) => {
  const q = new URLSearchParams();
  const show = new URLSearchParams(search).get("show");
  if (show) q.set("show", show);
  q.set(call ? "call" : "callback", call ?? callback);
  return `${path}?${q}`;
};
export const listHref = (path, search) => { const show = new URLSearchParams(search).get("show"); return show ? `${path}?show=${show}` : path; };

// A plain id only; anything else in the address is ignored.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// On a phone the Calls page stays in the background while another page is open: it reads the address only while it is its own.
const here = (path, page, base) => path.replace(/\/+$/, "") === `${base}/${page}`;
export function openIn(path, page, search, base) {
  if (!here(path, page, base)) return null;
  const q = new URLSearchParams(search), call = q.get("call"), callback = q.get("callback");
  return UUID.test(call ?? "") ? { call: call.toLowerCase() } : UUID.test(callback ?? "") ? { callback: callback.toLowerCase() } : null;
}
export function viewIn(path, page, search, base) {
  if (page === "transcripts") return "all";
  if (page !== "calls" || !here(path, page, base)) return "todo";
  const show = new URLSearchParams(search).get("show");
  return VIEWS.some((v) => v.id === show) ? show : "todo";
}

// The Filters menu of All calls. Missed calls have their own choice; With a transcript is a switch beside these. needs: it is on the server
// only with sql/zella_calls_search_page.sql.
export const FILTERS = [["all", "All calls"], ["answered", "Answered"], ["ai", "Handled by the AI receptionist"], ["human", "Needs a person"], ["recorded", "With a recording"], ["outgoing", "Outgoing", "search"]];
export const filtersOn = (basic) => FILTERS.filter(([, , needs]) => !(basic && needs));
export const filterOf = (view, filter, basic) => (view === "missed" ? "missed" : filtersOn(basic).some(([key]) => key === filter) ? filter : "all");

// basic: zella_calls_search_page isn't on the server yet, so the list is zella_calls_page's, without search, days and Outgoing.
export function listArgs({ businessId, view, filter, transcripts, search, range, tz, basic }) {
  const args = { p_business_id: businessId, p_filter: filterOf(view, filter, basic), p_transcripts_only: view === "all" && Boolean(transcripts) };
  if (basic) return args;
  const days = range ? rangeBounds(range, tz) : null;
  return { ...args, p_search: search.trim() || null, p_from: days?.start.toISOString() ?? null, p_to: days?.end.toISOString() ?? null };
}
export const missingFunction = (error) => error?.code === "PGRST202" || error?.code === "42883";
