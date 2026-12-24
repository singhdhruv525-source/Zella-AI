// The pure rules behind the business page's sections in the kit's layouts (owner-approved mock-ups
// web/src/dev/KitBusinessTabs*.jsx and KitBusinessSetupTabs.jsx): which state a section shows (before or after go
// live), what each section still needs from the server's go live checks, the Calls rows without any caller number, the
// tab counts, the connection cards and the pager's words. Every fact comes from what business_detail or a tab's own read
// already sent; nothing here decides a rule (NN-6), and a read that failed or wasn't sent is never shown as empty or 0
// (UX-1). Pure: web/tests/businessSectionKit.test.mjs.
import { humanize, isAnswered } from "../copy/labels.js";
import { formatCount, formatDateTime, formatPhone, formatRelative } from "../lib/format.js";
import { actionLabel } from "../copy/auditActions.js";
import { usdCents } from "../lib/extraLines.js";

// After live: the server marked the business live (onboarding active), also while suspended or canceled. The Overview
// uses the same rule for its layout (OverviewTab.jsx), so every section follows the page.
export const wentLive = (b) => b?.onboarding_status === "active";

// The go live checks (journey.js checksOf rows, goLiveReadiness.js keys) each section is about.
export const SECTION_CHECKS = Object.freeze({
  receptionist: ["receptionist", "knowledge", "transfer", "fallback", "hours"],
  phone: ["phone", "voice"],
  people: ["owner", "identity"],
  automations: ["automations"],
  configuration: ["capabilities", "records"],
  billing: ["payment"],
});

// What the section is for before live, said after its count (never a promise the server didn't make).
const BEFORE_LIVE = {
  receptionist: "It answers calls only after this business goes live.",
  phone: "Calls reach the AI receptionist only after this business goes live.",
  people: "The owner gets an email to join and can then invite their team.",
  automations: "Automations that are set up start when this business goes live.",
  configuration: "Modules and record types can be changed at any time.",
  billing: "Nothing is charged until the business goes live and payments are switched on.",
};
// the strip's lead while a section's checks are open (owner-approved mock-ups: one short sentence, then the count)
const LEAD = {
  receptionist: "The AI receptionist isn't set up yet.",
  phone: "Connections are needed before go live.",
  people: "The owner hasn't joined yet.",
  automations: "Nothing is sent before go live.",
  configuration: "Configuration isn't finished yet.",
  billing: "No first payment yet.",
};

// The section's to do strip before live, from the server's checks only. checks: checksOf(data). The strip is short: a
// lead and a count; the checks themselves are on the Overview's Ready to go live card. With no checks sent for this
// section (not shown to this admin, or an older server) it says only what the section is for, never that something is
// done. A partial list (checksOf partial) is counted as shown.
export function sectionTodo(checks, section) {
  const keys = SECTION_CHECKS[section] ?? [];
  const note = BEFORE_LIVE[section] ?? "";
  const rows = Array.isArray(checks?.rows) ? checks.rows.filter((r) => keys.includes(r.key)) : [];
  const part = checks?.partial === true;
  const more = part ? " Some checks aren't shown here." : "";
  if (!rows.length) return { open: null, title: section === "automations" ? LEAD.automations : "", text: note, rows: [] };
  const open = rows.filter((r) => !r.ok);
  const done = rows.length - open.length;
  const count = `${done} of ${rows.length} ${part ? "shown " : ""}go live ${rows.length === 1 ? "check" : "checks"} done.`;
  if (!open.length) return { open: 0, title: section === "automations" ? LEAD.automations : count, text: `${note}${more}`.trim(), rows };
  return { open: open.length, title: LEAD[section] ?? count, text: `${count} ${note}${more}`.trim(), rows };
}

// ---------------------------------------------------------------- Calls
// The Calls tab's rows: when (with direction), what happened, status and length. The read (zella_admin_calls) also sends
// a masked caller and the business's number; neither is copied here, so no caller number, masked or not, reaches the
// screen (owner, 13 Dec 2026; PRV-7, BIZ-22).
// The words of a call, as the mock-ups write them: the day said relative to today on the business's own clock (DB-10),
// what happened as a sentence, the status as Answered, Transferred, Missed or No answer, the length in whole minutes.
const dayKey = (ms, tz) => new Date(ms).toLocaleDateString("en-CA", { timeZone: tz });
const clockText = (ms, tz) => new Date(ms).toLocaleTimeString("en-US", { timeZone: tz, hour: "numeric", minute: "2-digit" });
// the calendar day before a YYYY-MM-DD key (a day can be 23 or 25 hours, so never "24 hours ago")
const dayBefore = (key) => { const [y, m, d] = key.split("-").map(Number); return new Date(Date.UTC(y, m - 1, d - 1)).toISOString().slice(0, 10); };
const zoneOf = (tz) => { try { new Date().toLocaleString("en-US", { timeZone: tz }); return tz; } catch { return "America/New_York"; } };
export function callWhen(at, tz = "America/New_York", now = Date.now()) {
  const t = at ? new Date(at).getTime() : NaN;
  if (!Number.isFinite(t)) return "Not recorded";
  const z = zoneOf(tz || "America/New_York");
  const day = dayKey(t, z);
  if (day === dayKey(now, z)) return `Today, ${clockText(t, z)}`;
  if (day === dayBefore(dayKey(now, z))) return `Yesterday, ${clockText(t, z)}`;
  const sameYear = day.slice(0, 4) === dayKey(now, z).slice(0, 4);
  const date = new Date(t).toLocaleDateString("en-US", { timeZone: z, month: "short", day: "numeric", ...(sameYear ? {} : { year: "numeric" }) });
  return `${date}, ${clockText(t, z)}`;
}
// the one transfer state that reached a person (calls_transfer_status_chk)
const TRANSFERRED = new Set(["connected"]);
const OUTCOME_WORDS = { booked: "Booked an appointment", left_message: "Took a message", resolved: "Answered a question", callback_needed: "Needs a callback",
  wrong_number: "Wrong number", spam: "Spam" };
export function callWhat(r) {
  if (TRANSFERRED.has(r?.transfer_status)) return "Transferred to a person";
  // failed is a call that didn't connect, only missed is missed (the callResult contract in copy/labels.js)
  if (r?.status === "failed") return r?.direction === "outbound" ? "Callback didn't connect" : "Call didn't connect";
  if (r?.status === "missed") return r?.direction === "outbound" ? "Callback not reached" : "Missed call";
  if (r?.outcome && OUTCOME_WORDS[r.outcome]) return OUTCOME_WORDS[r.outcome];
  if (r?.outcome) return humanize(r.outcome);
  return "No outcome recorded";
}
export function callStatusOf(r) {
  if (!r?.status) return { word: "Not recorded", tone: "neutral" };
  if ((r.status === "completed" || r.status === "answered") && TRANSFERRED.has(r.transfer_status)) return { word: "Transferred", tone: "neutral" };
  // Answered only from the server's flag (D-286, copy/labels.js callResult): "answered" is a call still going, and a
  // completed call the definition doesn't count is Not answered; one whose flag wasn't read is Ended (UX-1)
  if (r.status === "answered") return { word: "In progress", tone: "neutral" };
  if (r.status === "completed") return r.answered === true ? { word: "Answered", tone: "success" } : { word: r.answered === false ? "Not answered" : "Ended", tone: "neutral" };
  if (r.status === "missed") return { word: r.direction === "outbound" ? "No answer" : "Missed", tone: "danger" };
  if (r.status === "failed") return { word: "Didn't connect", tone: "danger" };   // the shared call labels (copy/labels.js callResult)
  return { word: "In progress", tone: "neutral" };
}
export function callLength(sec) {
  if (sec === null || sec === undefined || sec === "") return "Not recorded";
  const v = Math.max(0, Math.round(Number(sec)));
  if (!Number.isFinite(v)) return "Not recorded";
  if (v === 0) return "0 min";
  if (v < 60) return "Under 1 min";
  const m = Math.round(v / 60);
  return m < 60 ? `${m} min` : `${Math.floor(m / 60)} h${m % 60 ? ` ${m % 60} min` : ""}`;
}
export function callRows(rows, tz = "America/New_York", now = Date.now()) {
  return (Array.isArray(rows) ? rows : []).map((r, i) => {
    const at = r?.started_at ?? r?.created_at ?? null;
    return {
      id: String(r?.id ?? `${at}-${i}`),
      when: callWhen(at, tz, now),
      exact: at ? formatDateTime(at, zoneOf(tz || "America/New_York")) : "",
      whenIso: at && !Number.isNaN(new Date(at).getTime()) ? new Date(at).toISOString() : null,
      direction: r?.direction === "outbound" ? "Outbound" : r?.direction === "inbound" ? "Inbound" : "Direction not recorded",
      what: callWhat(r),
      status: callStatusOf(r),
      length: callLength(r?.duration_seconds),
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
  // calls that went away while a later page was open: say so and keep the way back
  if (Number.isFinite(n) && n <= 0 && offset > 0) return { text: "Nothing on this page", prev: true, next: false, paged: true };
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
// business_detail sends at most 100 members (DETAIL_LIMITS.members): a full list may be more, so it gets no count
export const SHOWN_MEMBERS = 100;
const OPEN_TICKET = new Set(["open", "in_progress"]);
export function tabCounts(data) {
  const out = {};
  if (typeof data?.callCount === "number" && Number.isFinite(data.callCount)) out.calls = data.callCount;
  if (Array.isArray(data?.members) && data.members.length && data.members.length < SHOWN_MEMBERS) out.people = data.members.length;
  if (Array.isArray(data?.tickets) && data.tickets.length < SHOWN_TICKETS) {
    const open = data.tickets.filter((t) => OPEN_TICKET.has(t?.status)).length;
    if (open) out.activity = open;   // tickets are in Activity and support (owner, 20 Dec 2026)
  }
  return out;
}
// the count's words for the tab's accessible name ("Calls, 128 in all")
const COUNT_WORDS = { calls: (n) => `${formatCount(n)} in all`, people: (n) => `${formatCount(n)} ${n === 1 ? "member" : "members"}`, activity: (n) => `${formatCount(n)} open ${n === 1 ? "ticket" : "tickets"}` };
export const countWords = (slug, n) => (COUNT_WORDS[slug] ?? ((x) => formatCount(x)))(n);

// ---------------------------------------------------------------- Phone and integrations
const SOURCE_WORDS = { website: "Website form", meta: "Facebook and Instagram", google: "Google" };
// The connection cards from business_detail's `connections` (sql/zella_connection_state.sql, the one definition of
// connected, answering and live): the phone number (with the business's own numbers), the voice connection (with the
// last call it answered), the calendar and the lead sources, as the owner-approved mock-up. The business and AI
// receptionist states are the header's, so they have no card. needed: required before go live; a missing optional one
// is Not connected, never a problem. Returns null when the server didn't send the state (an older server).
// more: { numbers: business_detail numbers rows, calendar: the setup's calendar choice, now }
const CALENDAR = { google: "Google Calendar", outlook: "Outlook Calendar" };
export function connectionCards(connections, more = {}) {
  const c = connections?.available ? connections.state : null;
  if (!c) return null;
  const sources = (Array.isArray(c.lead_sources) ? c.lead_sources : []).map((k) => SOURCE_WORDS[k] ?? humanize(k));
  // only the business's own numbers (no location, or the Main one; business_detail's main flag): another location's
  // number is never shown as the business's. An older server without the flag: every number counts (CodeAnt on #816)
  const nums = (Array.isArray(more.numbers) ? more.numbers : []).filter((n) => n?.main !== false);
  // the server sends numbers newest first, paused ones too: an active number leads, as in the header (header.js)
  const first = nums.find((n) => n?.status === "active") ?? nums[0];
  const card = (key, icon, name, ok, needed, text, okWord = "Connected", offWord, offTone) => ({
    key, icon, name, ok: Boolean(ok), needed, text,
    word: ok ? okWord : offWord ?? (needed ? "Not set up" : "Not connected"),
    tone: ok ? "success" : offTone ?? (needed ? "warning" : "neutral"),
  });
  // no active number: the one shown says its status, so it isn't read as the connected number
  const firstState = !first || first.status === "active" ? "" : first.status ? `, ${humanize(first.status).toLowerCase()}` : ", status not recorded";
  const phoneText = first ? `${formatPhone(first.e164) || first.e164}${first.label ? `, ${first.label}` : ""}${firstState}${nums.length > 1 ? `, and ${nums.length - 1} more` : ""}`
    : c.phone ? (formatCount(c.phone_numbers) ? `${formatCount(c.phone_numbers)} active` : "Active") : "Choose a new Zella Voice number or forward the business's own number";
  const last = c.last_served_at ? formatRelative(c.last_served_at, more.now ?? Date.now()).toLowerCase() : "";
  const voiceText = c.vapi_linked ? (c.answering ? `Answering calls${last ? `, last call ${last}` : ""}` : last ? `Not answering now, last call ${last}` : "Linked, no call answered yet")
    : c.phone ? "No number is linked to the AI receptionist yet" : "Connects once the phone number is set up";
  const cal = CALENDAR[more.calendar] ?? "";
  return [
    card("phone", "call", "Phone number", c.phone, true, phoneText),
    // the voice line waits on the number: before it, it is Waiting, not a problem of its own
    card("voice", "settings_voice", "Voice connection", c.vapi_linked, true, voiceText, "Connected", c.phone ? "Not linked" : "Waiting", c.phone ? "warning" : "neutral"),
    card("calendar", "calendar_month", "Calendar", c.calendar, false,
      c.calendar ? `${cal || "Connected"}${cal ? ", bookings go on the owner's calendar" : ""}` : "Connect Google or Outlook so bookings land on the owner's calendar"),
    card("leads", "person_add", "Lead sources", c.leads, false, sources.length ? sources.join(", ") : "Optional: new leads from the website form and other sources"),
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

// Reads one page of calls. A server without p_filter (before #805) answers the plain list instead, and turnOff() hides
// the tabs and clears the filter. Clearing a picked filter reruns the read while this one is in flight; that rerun
// (same business, page and page load, the key) shares the plain query already sent, so one goes out (CodeAnt on #816).
export function callsReader(read) {
  let plain = null;   // { key, answer }: the fallback's plain read, kept only for the rerun its cleared filter starts
  const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);
  return async ({ key, filterOn, filter, args, turnOff }) => {
    const kept = plain;
    plain = null;
    if (!filterOn) return kept && same(kept.key, key) ? kept.answer : read(args(null, false));
    try {
      return await read(args(filter, true));
    } catch (e) {
      if (!filterUnsupported(e)) throw e;
      const answer = read(args(null, false));
      if (filter !== null && filter !== undefined) plain = { key, answer };   // All has no filter to clear: no rerun
      turnOff();
      return answer;
    }
  };
}

// One call's panel from zella_admin_call_detail: what the Calls row says, and the AI's summary only once an admin who
// may opened it (p_with_content, audited by the server). The read's masked from and to are never copied (PRV-7).
export function callDetailView(d, tz = "America/New_York") {
  const c = d?.call;
  if (!c) return null;
  const [row] = callRows([c], tz);
  const opened = d.content && typeof d.content === "object";
  return {
    ...row,
    // who answered, only for a call the server counts as answered (its answered flag, D-286): ai_handled is set on calls no
    // one answered too (CodeAnt on #816). A completed call whose flag wasn't sent is Ended, so who answered is Not
    // recorded, never Not answered (UX-1, CodeAnt on #816)
    answeredBy: isAnswered(c) ? (c.ai_handled === true ? "The AI receptionist" : c.ai_handled === false ? "A person" : "Not recorded")
      : c.status === "completed" && typeof c.answered !== "boolean" ? "Not recorded" : "Not answered",
    transfer: c.transfer_status ? humanize(c.transfer_status) : "No transfer",
    summary: opened && typeof d.content.summary === "string" && d.content.summary.trim() ? d.content.summary.trim() : null,
    canOpenSummary: !opened && d.content_allowed === true && c.has_transcript === true,
    opened: Boolean(opened),
  };
}

// ---------------------------------------------------------------- hours, activity, the Ready list, last sign in
const DAY_NAMES = [["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"], ["thu", "Thursday"], ["fri", "Friday"], ["sat", "Saturday"], ["sun", "Sunday"]];
const twelve = (hhmm) => {
  const m = /^(\d{1,2}):(\d{2})/.exec(String(hhmm ?? ""));
  if (!m) return String(hhmm ?? "");
  const h = Number(m[1]), min = m[2], ap = h >= 12 ? "PM" : "AM", h12 = h % 12 || 12;
  return min === "00" ? `${h12} ${ap}` : `${h12}:${min} ${ap}`;
};
// What callers get: the badge under the facts, from the status read. Only when a call was served. A last call on older
// settings says the next call gets newer settings only when settings for the next call are ready (current_config_hash);
// with none ready it says so, matching the "Not ready yet" fact, never a promise of newer settings.
export function callersBadge(st) {
  const last = st?.delivery?.last_served;
  if (!last) return null;
  if (last.is_current) return { tone: "success", text: "Calls get the current settings" };
  return st.current_config_hash
    ? { tone: "warning", text: "The next call gets newer settings" }
    : { tone: "warning", text: "The next call isn't ready yet" };
}
// The opening hours the setup saved, in one sentence: days with the same hours run together ("Monday to Friday 8 AM to
// 6 PM, Saturday 9 AM to 1 PM, Sunday closed"). Days with nothing saved are left out; nothing saved at all is "".
export function hoursSentence(hours) {
  if (!hours || typeof hours !== "object") return "";
  const day = DAY_NAMES.map(([k, name]) => {
    const h = hours[k];
    // every range of a split day: the saved ranges, else the first range and the setup's extra (CodeAnt on #816)
    const ranges = Array.isArray(h?.ranges) && h.ranges.length ? h.ranges : [{ open: h?.open, close: h?.close }, ...(Array.isArray(h?.extra) ? h.extra : [])];
    const text = h?.closed ? "closed" : h?.open ? ranges.filter((r) => r?.open).map((r) => `${twelve(r.open)} to ${twelve(r.close)}`).join(" and ") : null;
    return { name, text };
  });
  const parts = [];
  for (let i = 0; i < day.length; i += 1) {
    if (!day[i].text) continue;
    let j = i;
    while (j + 1 < day.length && day[j + 1].text === day[i].text) j += 1;
    parts.push(`${j > i ? `${day[i].name} to ${day[j].name}` : day[i].name} ${day[i].text}`);
    i = j;
  }
  return parts.join(", ");
}

// What an audit row changed, for the Activity tab, in plain words: ids, JSON and internal settings are left out, money
// in minor units is said as money, stored words as words and true or false as Yes or No (the Audit logs page keeps the
// full record, business/changes.js).
const UUIDISH = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const INTERNAL = new Set(["dedupe_minutes", "checks", "config_hash", "idempotency_key", "request_id"]);
const said = (k, v) => {
  if (v === null || v === undefined || v === "") return "not set";
  if (typeof v === "boolean") return v ? "Yes" : "No";
  if (/_(cents|minor)$/.test(k) && Number.isFinite(Number(v))) return usdCents(Number(v));
  if (typeof v === "string" && /^[a-z]+(_[a-z]+)+$|^[a-z]+$/.test(v)) return humanize(v);
  const t = String(v);
  return t.length > 60 ? `${t.slice(0, 57)}…` : t;
};
// contact details never show here (the owner's rule: no customer phone numbers on the admin dashboard; CodeAnt on #816):
// a contact field says only that it changed, and a value that looks like a phone number or an email is never printed
const CONTACT_KEY = /(^|_)(phone|phones|e164|email|emails|mobile|cell|contact|caller|forward_to|transfer_to|from_number|to_number)(_|$)/;
const EMAIL = /[^\s@]+@[^\s@]+\.[^\s@]+/;
const ISO_DATE = /\d{4}-\d{2}-\d{2}/;
// a phone number: a run of digits, spaces and ( ) . - with 10 to 15 digits in it, never a date
const phoneLike = (t) => !ISO_DATE.test(t) && (t.match(/\+?\d[\d\s().-]{8,}\d/g) ?? []).some((m) => { const n = m.replace(/\D/g, "").length; return n >= 10 && n <= 15; });
const hidesContact = (k, ...vals) => CONTACT_KEY.test(k) || vals.some((v) => typeof v === "string" && (EMAIL.test(v) || phoneLike(v)));
export function activityLines(oldData, newData) {
  const before = oldData && typeof oldData === "object" && !Array.isArray(oldData) ? oldData : null;
  const after = newData && typeof newData === "object" && !Array.isArray(newData) ? newData : {};
  const keys = [...new Set([...Object.keys(before ?? {}), ...Object.keys(after)])];
  const out = [];
  for (const k of keys) {
    const a = after[k], b = before?.[k];
    if (INTERNAL.has(k) || /(^|_)id$|_ids?$/.test(k)) continue;
    if ([a, b].some((v) => (v && typeof v === "object") || (typeof v === "string" && (UUIDISH.test(v) || /^[[{]/.test(v.trim()))))) continue;
    if (before && JSON.stringify(a ?? null) === JSON.stringify(b ?? null)) continue;
    const label = humanize(k.replace(/_(cents|minor)$/, ""));
    if (hidesContact(k, a, b)) { out.push(`${label}: changed`); continue; }
    out.push(before && Object.hasOwn(before, k) && b !== null && b !== undefined && b !== "" ? `${label}: ${said(k, b)} → ${said(k, a)}` : `${label}: ${said(k, a)}`);
  }
  return out.slice(0, 4);
}
// a change the database recorded on its own (a trigger's "(system record)"): it repeats the person's change beside it
export const isSystemRecord = (log) => /\(system record\)$/.test(actionLabel(log?.action, log?.entity_type));

// The Ready to go live list, led by what a person does first (owner-approved mock-up), each check worded as its step
const READY_ORDER = ["owner", "hours", "phone", "receptionist", "test_call", "steps", "identity", "voice", "transfer", "fallback", "knowledge", "records", "capabilities", "automations", "payment"];
const READY_WORDS = { owner: "Invite the owner", hours: "Add opening hours", phone: "Assign a phone number", receptionist: "Set up the AI receptionist",
  test_call: "Pass a test call", steps: "Finish the setup steps", identity: "Verify the owner's identity", voice: "Connect the voice line",
  transfer: "Add a way to reach a person", fallback: "Set a fallback number", knowledge: "Add an approved answer", records: "Add the industry's records", capabilities: "Switch on the features it needs",
  automations: "Switch on an automation", payment: "Take the first payment" };
export function readyChecks(rows) {
  const rank = (k) => { const i = READY_ORDER.indexOf(k); return i === -1 ? 99 : i; };
  // a stable sort keeps the server's order inside one rank
  return (Array.isArray(rows) ? rows : []).map((r) => ({ ...r, title: READY_WORDS[r.key] ?? r.title }))
    .sort((a, b) => rank(a.key) - rank(b.key));
}

// a last sign in as Today, Yesterday or its date, on the business's clock
export function lastSeen(at, tz = "America/New_York", now = Date.now()) {
  const t = at ? new Date(at).getTime() : NaN;
  if (!Number.isFinite(t)) return "Never";
  const z = zoneOf(tz || "America/New_York");
  if (dayKey(t, z) === dayKey(now, z)) return "Today";
  if (dayKey(t, z) === dayBefore(dayKey(now, z))) return "Yesterday";
  return new Date(t).toLocaleDateString("en-US", { timeZone: z, month: "short", day: "numeric", year: "numeric" });
}

// ---------------------------------------------------------------- Billing's usage cards
// One resource's plan allowance this period, for the Billing tab's number cards (owner-approved mock-up): "312 of 600"
// with its bar. Before a billing period there is nothing to count yet; an overview that didn't load is Not available.
export function usageStat(overview, resource) {
  if (!overview || typeof overview !== "object") return { value: "Not available", pct: null, note: "" };
  const plan = (Array.isArray(overview.balances) ? overview.balances : []).find((b) => b.resource === resource && b.kind === "plan");
  if (!plan) return { value: "Not started", pct: null, note: "Usage is counted from go live" };
  const granted = Number(plan.granted ?? 0), used = Number(plan.used ?? 0);
  return { value: `${formatCount(used) || "0"} of ${formatCount(granted) || "0"}`, pct: granted > 0 ? Math.min(100, Math.round((100 * used) / granted)) : 0,
    note: "The owner is alerted at 80%" };
}

// ---------------------------------------------------------------- People: invitations
// An invitation still on its way: pending or sent, and not past its expiry. Failed and expired ones stay listed (they can
// be sent again) but are never counted as waiting (CodeAnt on #816).
const past = (at, now) => Boolean(at) && !Number.isNaN(Date.parse(at)) && Date.parse(at) <= now;
const isWaiting = (i, now) => (i?.status === "pending" || i?.status === "sent") && !past(i?.expires_at, now);
export function invitationGroups(invitations, now = Date.now()) {
  const all = Array.isArray(invitations) ? invitations : [];
  // a canceled (revoked) invitation isn't open: it is listed with the closed ones
  const open = all.filter((i) => i?.status !== "accepted" && i?.status !== "revoked");
  const waiting = open.filter((i) => isWaiting(i, now)).length;
  const stuck = open.length - waiting;
  const description = !all.length ? "No invitations sent yet."
    : `${waiting ? `${waiting} waiting` : "None waiting"}${stuck ? `, ${stuck} failed or expired` : ""}.`;
  return { open, waiting, stuck, description, accepted: all.filter((i) => i?.status === "accepted"), revoked: all.filter((i) => i?.status === "revoked") };
}
// The owner's invitation as the People tab's empty state says it: none, waiting, failed or expired (anything else, such as
// accepted, reads as waiting until the member list shows the owner)
export function ownerInviteState(invitation, now = Date.now()) {
  if (!invitation) return "none";
  if (invitation.status === "failed") return "failed";
  if (invitation.status === "expired" || ((invitation.status === "pending" || invitation.status === "sent") && past(invitation.expires_at, now))) return "expired";
  return "waiting";
}
