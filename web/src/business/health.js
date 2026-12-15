// A live business's "How it's running" and "Plan and usage" cards on the business page's Overview (owner-approved
// mock-up, web/src/dev/KitBusinessProfile.jsx). Built only from what business_detail already sends (detail.ts
// detailExtras): the AI receptionist's status, the connection state, the delivery counts, call routing, numbers,
// integrations, the last test call, the plan and this period's balances. Nothing is read or decided here. A fact that
// wasn't sent or couldn't be read is "Not available", never a reassuring guess (UX-1); every row says its state in
// words, the icon only supports it (UX-14). Pure: web/tests/businessHealth.test.mjs.
import { humanize } from "../copy/labels.js";
import { formatDate, formatDateTime } from "../ownerFormat.js";
import { formatCount } from "../lib/format.js";

const NOT = "Not available";

// each tone's icon and the word a screen reader hears before the row
export const HEALTH_TONES = Object.freeze({
  ok: { icon: "check_circle", word: "Working" },
  warning: { icon: "warning", word: "Needs a look" },
  danger: { icon: "error", word: "Problem" },
  neutral: { icon: "remove", word: "Not used" },
  unknown: { icon: "help", word: "Not known" },
});

const isNum = (n) => typeof n === "number" && Number.isFinite(n);
const plural = (n, one, many = `${one}s`) => `${formatCount(n)} ${n === 1 ? one : many}`;
const unknown = (key, title) => ({ key, title, tone: "unknown", text: NOT });

function receptionist(data) {
  const title = "AI receptionist";
  const s = data?.receptionist?.status;
  if (typeof s !== "string" || !s) return unknown("receptionist", title);
  if (s === "active") return { key: "receptionist", title, tone: "ok", text: "On" };
  if (s === "missing") return { key: "receptionist", title, tone: "danger", text: "Not set up" };
  return { key: "receptionist", title, tone: "warning", text: humanize(s) };
}

// zella_business_connections: answering is a call served in the last 7 days (sql/zella_connection_state.sql)
function answering(data) {
  const title = "Answering calls";
  const c = data?.connections;
  const st = c?.available ? c.state : null;
  if (!st || typeof st.answering !== "boolean") return unknown("answering", title);
  const last = st.last_served_at ? formatDateTime(st.last_served_at) : null;
  if (st.answering) return { key: "answering", title, tone: "ok", text: last ? `Yes, last call ${last}` : "Yes" };
  return { key: "answering", title, tone: "warning", text: last ? `No call in the last 7 days. Last call ${last}` : "No call answered yet" };
}

// assistant_deliveries counted by the database over the window (detail.ts: not_ready and unknown_number)
function unserved(data) {
  const d = data?.deliveries;
  const days = isNum(d?.lastDays) ? d.lastDays : 7;
  const title = `Calls that couldn't be served, last ${days} days`;
  const c = d?.available ? d.counts : null;
  if (!c || !isNum(c.not_ready) || !isNum(c.unknown_number)) return unknown("unserved", title);
  const total = c.not_ready + c.unknown_number;
  if (!total) return { key: "unserved", title, tone: "ok", text: "None" };
  const parts = [c.not_ready && `${formatCount(c.not_ready)} not ready`, c.unknown_number && `${formatCount(c.unknown_number)} to a number not linked`].filter(Boolean);
  return { key: "unserved", title, tone: "danger", text: `${plural(total, "call")}: ${parts.join(", ")}` };
}

// routing as detail.ts routingFrom works it out; the transfer number itself stays on the AI receptionist tab
function transfers(data) {
  const title = "Transfers to a person";
  const r = data?.routing;
  if (!r || typeof r.transfer_enabled !== "boolean") return unknown("transfers", title);
  if (!r.transfer_enabled) return { key: "transfers", title, tone: "warning", text: "Off. Callers can't be put through to a person" };
  // the route picks the number calls go to (primary: the transfer number; fallback: the fallback number)
  const fallback = r.transfer_route === "fallback";
  if (!(fallback ? r.fallback_number : r.transfer_number)) return { key: "transfers", title, tone: "warning", text: fallback ? "On, but no fallback number is saved" : "On, but no transfer number is saved" };
  if (r.transfer_open_hours_only === false) return { key: "transfers", title, tone: "ok", text: "On, at any time" };
  // during opening hours with none saved: no time a call can be put through (CodeAnt on #804)
  // hours that couldn't be read (null, #810) are unknown; an older server without the field keeps the earlier answer
  if (r.has_hours === null) return unknown("transfers", title);
  if (r.has_hours === false) return { key: "transfers", title, tone: "warning", text: "On during opening hours, but no opening hours are saved" };
  return { key: "transfers", title, tone: "ok", text: "On, during opening hours" };
}

const NUMBERS_SENT = 20;

function numbers(data) {
  const title = "Phone numbers";
  const n = data?.numbers;
  if (!n?.available || !Array.isArray(n.rows)) return unknown("numbers", title);
  if (!n.rows.length) return { key: "numbers", title, tone: "danger", text: "No number assigned" };
  // business_detail sends the newest 20 (DETAIL_LIMITS.numbers) and, past that cap, older active numbers and the main
  // one, marked older: those are counted apart, so "the newest 20" is only ever said of the newest (CodeAnt on #837)
  const rows = n.rows.filter((x) => !x?.older);
  const extra = n.rows.length - rows.length;
  const active = rows.filter((x) => x?.status === "active").length;
  const capped = rows.length >= NUMBERS_SENT ? ` of the newest ${NUMBERS_SENT}` : "";
  // the older active numbers are read at most 20, newest first (DETAIL_LIMITS.numbers), and the newest 20 can hold some of
  // them: with 20 or more active seen in all, there may be more, so it says at least, never all of them (CodeAnt on #832)
  const atLeast = active + extra >= NUMBERS_SENT ? "at least " : "";
  const more = extra ? `, and ${atLeast}${formatCount(extra)} older active number${extra === 1 ? "" : "s"}` : "";
  if (active === rows.length) return { key: "numbers", title, tone: "ok", text: `${formatCount(active)} active${capped}${more}` };
  return { key: "numbers", title, tone: active || extra ? "warning" : "danger", text: `${formatCount(active)} of ${formatCount(rows.length)} active${capped}${more}` };
}

// the provider records on the Phone and integrations tab; their error text never shows here (SEC-14)
const BROKEN = new Set(["error", "disconnected"]);
function integrations(data) {
  const title = "Integrations";
  const list = data?.integrations;
  if (!Array.isArray(list)) return unknown("integrations", title);
  if (!list.length) return { key: "integrations", title, tone: "neutral", text: "None connected" };
  const bad = list.filter((i) => BROKEN.has(i?.status)).length;
  if (bad) return { key: "integrations", title, tone: "danger", text: `${formatCount(bad)} of ${formatCount(list.length)} need attention` };
  // only an active one is connected; any other state (switched off, paused) is said as turned off, never as connected
  const on = list.filter((i) => i?.status === "active").length;
  const off = list.length - on;
  if (!off) return { key: "integrations", title, tone: "ok", text: `${formatCount(on)} connected` };
  if (!on) return { key: "integrations", title, tone: "neutral", text: `${formatCount(off)} turned off` };
  return { key: "integrations", title, tone: "ok", text: `${formatCount(on)} connected, ${formatCount(off)} turned off` };
}

// detail.ts sends lastTest null both for "no test yet" and for a read that failed, so "none" is said only when the
// go live checklist itself reports the test call check as open
function testCall(data) {
  const title = "Last test call";
  const a = data?.activation;
  if (!a?.available || a.notAllowed) return unknown("test_call", title);
  // lastTestAvailable false (business_detail since #810): the latest test couldn't be read, so its state is unknown
  if (a.lastTestAvailable === false) return unknown("test_call", title);
  const t = a.lastTest;
  if (t && t.created_at) return t.ok === true
    ? { key: "test_call", title, tone: "ok", text: `Passed ${formatDateTime(t.created_at)}` }
    : { key: "test_call", title, tone: "danger", text: `Failed ${formatDateTime(t.created_at)}` };
  const check = (Array.isArray(a.report?.checks) ? a.report.checks : []).find((c) => c?.key === "test_call");
  // the check reads the latest test only, so it never says no test has ever passed
  if (check && check.ok !== true) return { key: "test_call", title, tone: "warning", text: "The go live test call check isn't done" };
  return unknown("test_call", title);
}

// The card's rows, in the order the owner reads them: is it on, is it answering, are calls lost, then the parts.
export function healthRows(data) {
  return [receptionist(data), answering(data), unserved(data), transfers(data), numbers(data), integrations(data), testCall(data)];
}

const money = (cents) => `$${(cents / 100).toFixed(2)}`;

// The plan and this period's balances (detail.ts: plan from business_plans, usage from allowance_buckets). Prices only
// when the server says this admin may see them (pricesShown, billing.view).
export function planUsageView(data) {
  const p = data?.plan;
  let plan;
  if (!p?.available) plan = { state: "unknown", title: NOT, detail: "" };
  else if (!p.plan) plan = { state: "none", title: "No plan saved yet", detail: "A billing admin saves one in Plan and pricing." };
  else {
    const x = p.plan;
    const title = `${humanize(x.tier)} plan${x.billing_interval ? `, ${humanize(x.billing_interval).toLowerCase()}` : ""}`;
    const bits = [x.version != null ? `Version ${x.version}` : null, p.pricesShown === true && isNum(x.price_cents) ? money(x.price_cents) : null].filter(Boolean);
    plan = { state: "ready", title, detail: bits.join(", ") };
  }
  const u = data?.usage;
  let usage;
  if (!u?.available) usage = { state: "unknown", period: "", text: NOT, rows: [] };
  else if (!u.period) usage = { state: "none", period: "", text: "No current billing period", rows: [] };
  else {
    const period = `${formatDate(u.period.from)} to ${formatDate(u.period.to)}${u.period.trial ? " (trial)" : ""}`;
    const rows = Object.entries(u.totals ?? {}).map(([key, t]) => {
      const used = Number(t?.used) || 0, granted = Number(t?.granted) || 0;
      return { key, label: humanize(key), used, granted, text: `${formatCount(used)} of ${formatCount(granted)}`, percent: granted > 0 ? Math.min(100, Math.round((100 * used) / granted)) : null };
    });
    usage = rows.length ? { state: "ready", period, text: "", rows } : { state: "none", period, text: "No balances yet", rows: [] };
  }
  return { plan, usage };
}
