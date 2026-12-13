// The pure rules behind the business page's sections in the kit's layouts (owner-approved mock-ups
// web/src/dev/KitBusinessTabs*.jsx and KitBusinessSetupTabs.jsx): which state a section shows (before or after go
// live), what each section still needs from the server's go live checks, the Calls rows without any caller number, the
// tab counts, the connection cards and the pager's words. Every fact comes from what business_detail or a tab's own read
// already sent; nothing here decides a rule (NN-6), and a read that failed or wasn't sent is never shown as empty or 0
// (UX-1). Pure: web/tests/businessSectionKit.test.mjs.
import { humanize } from "../copy/labels.js";
import { formatCount, formatDateTime, formatDuration } from "../lib/format.js";

// After live: the server marked the business live (onboarding active), also while suspended or canceled. The Overview
// uses the same rule for its layout (OverviewTab.jsx), so every section follows the page.
export const wentLive = (b) => b?.onboarding_status === "active";

// The go live checks (journey.js checksOf rows, goLiveReadiness.js keys) each section is about.
export const SECTION_CHECKS = Object.freeze({
  receptionist: ["receptionist", "knowledge", "transfer", "hours"],
  phone: ["phone", "voice"],
  people: ["owner", "identity"],
  automations: ["automations"],
  configuration: ["capabilities", "records"],
  billing: ["payment"],
});

// What the section is for before live, said after its checks (never a promise the server didn't make).
const BEFORE_LIVE = {
  receptionist: "It answers calls only after this business goes live.",
  phone: "Calls reach the AI receptionist only after this business goes live.",
  people: "The owner gets an email to join and can then invite their team.",
  automations: "Nothing is sent before go live. Paused automations start when this business goes live.",
  configuration: "Modules and record types can be changed at any time.",
  billing: "Nothing is charged until the business goes live and payments are switched on.",
};

// The section's to do strip before live, from the server's checks only. checks: checksOf(data). Returns null when the
// server sent no checks for this section (they aren't shown to this admin, or an older server): the strip then says
// only what the section is for, never that something is done.
export function sectionTodo(checks, section) {
  const keys = SECTION_CHECKS[section] ?? [];
  const note = BEFORE_LIVE[section] ?? "";
  const rows = Array.isArray(checks?.rows) ? checks.rows.filter((r) => keys.includes(r.key)) : [];
  if (!rows.length) return { open: null, title: "", text: note, rows: [] };
  // a partial list (checksOf partial: only the readiness ladder answered) is said as shown, never as the whole
  const part = checks?.partial === true;
  const shown = part ? "shown " : "";
  const more = part ? " Some checks aren't shown here." : "";
  const open = rows.filter((r) => !r.ok);
  if (!open.length) {
    const title = rows.length === 1 ? `Its ${shown}go live check is done.` : `All ${rows.length} of its ${shown}go live checks are done.`;
    return { open: 0, title, text: `${note}${more}`.trim(), rows };
  }
  const titles = open.map((r) => r.title).join(", ");
  return {
    open: open.length,
    title: `${open.length} of ${rows.length} ${shown}go live ${rows.length === 1 ? "check" : "checks"} left:`,
    text: `${titles}. ${note}${more}`.trim(),
    rows,
  };
}

// ---------------------------------------------------------------- Calls
// The Calls tab's rows: when (with direction), what happened, status and length. The read (zella_admin_calls) also sends
// a masked caller and the business's number; neither is copied here, so no caller number, masked or not, reaches the
// screen (owner, 13 Dec 2026; PRV-7, BIZ-22).
const CALL_TONE = { completed: "success", answered: "success", missed: "danger", failed: "danger" };
export function callRows(rows) {
  return (Array.isArray(rows) ? rows : []).map((r, i) => {
    const at = r?.started_at ?? r?.created_at ?? null;
    return {
      id: String(r?.id ?? `${at}-${i}`),
      when: at ? formatDateTime(at) : "Not recorded",
      whenIso: at && !Number.isNaN(new Date(at).getTime()) ? new Date(at).toISOString() : null,
      direction: r?.direction ? humanize(r.direction) : "Direction not recorded",
      what: r?.outcome ? humanize(r.outcome) : "No outcome recorded",
      status: r?.status ? { word: humanize(r.status), tone: CALL_TONE[r.status] ?? "neutral" } : { word: "Not recorded", tone: "neutral" },
      length: formatDuration(r?.duration_seconds) || "Not recorded",
    };
  });
}

// A list read's state (useLoad): an answer without its list is a failed read, never "nothing here" (UX-1).
export function listState(read, key = "rows") {
  if (read?.loading && !read?.data) return "loading";
  if (read?.error || !Array.isArray(read?.data?.[key])) return "error";
  return read.data[key].length ? "ready" : "empty";
}

// The pager's words and buttons (the same rules as adminOps Pager): a list that shrank under a later page keeps
// Previous, so the earlier rows stay reachable. null: nothing to page.
export function pagerView(total, offset = 0, pageSize = 25) {
  const n = Number(total);
  if (!Number.isFinite(n) || n <= 0) return null;
  if (n <= pageSize && offset === 0) return { text: `${formatCount(n)} shown`, prev: false, next: false, paged: false };
  const last = Math.min(offset + pageSize, n);
  return {
    text: offset >= n ? `Nothing on this page, ${formatCount(n)} in all` : `Showing ${formatCount(offset + 1)} to ${formatCount(last)} of ${formatCount(n)}`,
    prev: offset > 0, next: last < n, paged: true,
  };
}

// ---------------------------------------------------------------- tab counts
// Counts beside a tab's name, only from what business_detail already sent (no extra reads): calls all time, members and
// open support tickets. Tickets come as the newest 10, so a full list gives no count (it could be more). A count
// that wasn't sent is left out, never shown as 0.
export const SHOWN_TICKETS = 10;
const OPEN_TICKET = new Set(["open", "in_progress"]);
export function tabCounts(data) {
  const out = {};
  if (typeof data?.callCount === "number" && Number.isFinite(data.callCount)) out.calls = data.callCount;
  if (Array.isArray(data?.members) && data.members.length) out.people = data.members.length;
  if (Array.isArray(data?.tickets) && data.tickets.length < SHOWN_TICKETS) {
    const open = data.tickets.filter((t) => OPEN_TICKET.has(t?.status)).length;
    if (open) out.support = open;
  }
  return out;
}
// the count's words for the tab's accessible name ("Calls, 128 in all")
const COUNT_WORDS = { calls: (n) => `${formatCount(n)} in all`, people: (n) => `${formatCount(n)} ${n === 1 ? "member" : "members"}`, support: (n) => `${formatCount(n)} open` };
export const countWords = (slug, n) => (COUNT_WORDS[slug] ?? ((x) => formatCount(x)))(n);

// ---------------------------------------------------------------- Phone & integrations
const SOURCE_WORDS = { website: "Website form", meta: "Facebook and Instagram", google: "Google" };
// The connection cards from business_detail's `connections` (sql/zella_connection_state.sql, the one definition of
// connected, answering and live). needed: required before go live; a missing optional one is Not connected, never a
// problem. Returns null when the server didn't send the state (an older server): the tab says so.
export function connectionCards(connections) {
  const c = connections?.available ? connections.state : null;
  if (!c) return null;
  const sources = (Array.isArray(c.lead_sources) ? c.lead_sources : []).map((k) => SOURCE_WORDS[k] ?? humanize(k));
  const card = (key, icon, name, ok, needed, text, okWord = "Connected", offWord) => ({
    key, icon, name, ok: Boolean(ok), needed, text,
    word: ok ? okWord : offWord ?? (needed ? "Not set up" : "Not connected"),
    tone: ok ? "success" : needed ? "warning" : "neutral",
  });
  return [
    card("business", "power_settings_new", "Business switched on", c.business_state === "active", true,
      c.business_state === "active" ? "Active" : `${humanize(c.business_state ?? "unknown")}: live needs setup finished and the business switched on`, "Active", "Not active"),
    card("phone", "call", "Phone number", c.phone, true, c.phone ? (formatCount(c.phone_numbers) ? `${formatCount(c.phone_numbers)} active` : "Active") : "No active number"),
    card("voice", "settings_voice", "Voice connection", c.vapi_linked, true,
      c.vapi_linked ? "A number is linked to the AI receptionist" : "No number is linked to the AI receptionist yet", "Connected", "Not linked"),
    card("receptionist", "support_agent", "AI receptionist", c.receptionist === "active", true,
      c.receptionist === "none" || !c.receptionist ? "Not set up" : humanize(c.receptionist), "On", c.receptionist === "none" || !c.receptionist ? "Not set up" : "Off"),
    card("answering", "phone_in_talk", "Answering calls", c.answering, false,
      c.last_served_at ? `Last call answered ${formatDateTime(c.last_served_at)}` : "No call answered yet", "Answering", "No call yet"),
    card("calendar", "calendar_month", "Calendar", c.calendar, false, c.calendar ? "Connected" : "Not connected"),
    card("leads", "person_add", "Lead sources", c.leads, false, sources.length ? sources.join(", ") : "None connected"),
  ];
}
// connections the server counts as disconnected or in error (c.problems); null when not sent
export function connectionProblems(connections) {
  const c = connections?.available ? connections.state : null;
  const n = Number(c?.problems);
  return c && Number.isFinite(n) ? n : null;
}

// ---------------------------------------------------------------- Calls: filter tabs and one call's panel
// The filter the owner asked for (13 Dec 2026): All, Answered, Transferred and Missed, sent to zella_admin_calls as
// p_filter (#805; null is all). The words for each are the server's choice of which calls count.
export const CALL_FILTERS = Object.freeze([[null, "All"], ["answered", "Answered"], ["transferred", "Transferred"], ["missed", "Missed"]]);

// The Calls tab's arguments. withFilter false: a server without #805, so p_filter is left out (the old function answers).
// Never a search text: searching by digits would confirm a caller's number (BIZ-22).
export function callArgs(businessId, { filter = null, offset = 0, from, limit = 25, withFilter = true } = {}) {
  const a = {
    p_from: from, p_to: null, p_business: businessId, p_direction: null, p_status: null, p_outcome: null,
    p_failed_only: false, p_q: null, p_limit: limit, p_offset: offset,
  };
  return withFilter ? { ...a, p_filter: filter ?? null } : a;
}

// A server without p_filter: PostgREST can't find a function with that argument (PGRST202), or Postgres says it doesn't
// exist. Any other error is a real failure and is said as one.
export function filterUnsupported(e) {
  if (!e) return false;
  if (e.code === "PGRST202") return true;
  return /p_filter|could not find the function|function .*zella_admin_calls.* does not exist/i.test(String(e.message ?? ""));
}

// One call's panel from zella_admin_call_detail: what the Calls row says, and the AI's summary only once an admin who
// may opened it (p_with_content, audited by the server). The read's masked from and to are never copied (PRV-7).
export function callDetailView(d) {
  const c = d?.call;
  if (!c) return null;
  const [row] = callRows([c]);
  const opened = d.content && typeof d.content === "object";
  return {
    ...row,
    answeredBy: c.ai_handled === true ? "The AI receptionist" : c.ai_handled === false ? "A person" : "Not recorded",
    transfer: c.transfer_status ? humanize(c.transfer_status) : "No transfer",
    summary: opened && typeof d.content.summary === "string" && d.content.summary.trim() ? d.content.summary.trim() : null,
    canOpenSummary: !opened && d.content_allowed === true && c.has_transcript === true,
    opened: Boolean(opened),
  };
}
