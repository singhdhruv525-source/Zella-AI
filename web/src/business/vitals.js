// A business page's vital tiles (admin dashboard redesign, 30 Nov 2026): owner, plan, phone number, calls and go live
// progress, each from what business_detail (detail.ts) already sent. A value that wasn't sent or couldn't be read says
// so; nothing is made up. Pure: tested in web/tests/businessVitals.test.mjs.
import { goLiveRows } from "./goLiveReadiness.js";
import { isAnswered } from "../copy/labels.js";

const words = (s) => String(s ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());

// The owner: the active owner member (masked email), else the owner invitation (with its state), else none.
export function ownerTile(data) {
  const m = (Array.isArray(data?.members) ? data.members : []).find((x) => x.role === "owner" && x.status === "active");
  if (m) return { label: "Owner", value: m.name || m.email || "Owner", note: m.name ? m.email ?? "" : "Active" };
  const i = data?.invitation;
  if (i) return { label: "Owner", value: i.owner_name || i.email || "Invited", note: `Invitation ${i.status === "sent" ? "sent" : words(i.status).toLowerCase()}`, tone: i.status === "failed" || i.status === "expired" ? "warning" : undefined };
  return { label: "Owner", value: "No owner yet", note: "Invite one from People", tone: "warning" };
}

export function planTile(data) {
  const p = data?.plan;
  if (!p) return { label: "Plan", value: "Not available", note: "" };
  if (!p.available) return { label: "Plan", value: "Not available", note: "Couldn't be read" };
  if (!p.plan) return { label: "Plan", value: "No plan", note: "Set it on Billing", tone: "warning" };
  return { label: "Plan", value: words(p.plan.tier), note: `${words(p.plan.billing_interval)}, version ${p.plan.version}` };
}

export function numberTile(data) {
  const n = data?.numbers;
  if (!n) return { label: "Phone number", value: "Not available", note: "" };
  if (!n.available) return { label: "Phone number", value: "Not available", note: "Couldn't be read" };
  const rows = Array.isArray(n.rows) ? n.rows : [];
  if (!rows.length) return { label: "Phone number", value: "None yet", note: "Assign one on Phone and integrations", tone: "warning" };
  return { label: "Phone number", value: rows[0].e164, note: rows.length > 1 ? `and ${rows.length - 1} more` : words(rows[0].status) };
}

export function callsTile(data) {
  const c = data?.callCount;
  return typeof c === "number"
    ? { label: "Calls", value: c.toLocaleString("en-US"), note: c ? "All time" : "No calls yet" }
    : { label: "Calls", value: "Not available", note: "" };
}

// go live progress from the same two server reports as the Go live readiness panel
export function goLiveTile(data) {
  const r = data?.readiness?.available ? data.readiness.report : null;
  const a = data?.activation?.available && !data.activation.notAllowed ? data.activation.report : null;
  const g = goLiveRows(r, a);
  if (!g) return { label: "Go live", value: "Not available", note: "", progress: null };
  const open = g.total - g.done;
  return { label: "Go live", value: `${g.done} of ${g.total}`, note: open ? `${open} still to do` : "Every check done", progress: g.done / g.total, tone: open ? "warning" : "success" };
}

export const vitalTiles = (data) => [ownerTile(data), planTile(data), numberTile(data), callsTile(data), goLiveTile(data)];

// the letters on the business's badge: first letters of the first two words ("Glow Studio" -> "GS")
export const initials = (name) => String(name ?? "").trim().split(/\s+/).slice(0, 2).map((w) => w[0] ?? "").join("").toUpperCase() || "?";

// The page's four stat cards (owner-approved mock-up). Before live: owner, plan, phone number and calls.
export const setupTiles = (data) => [ownerTile(data), planTile(data), numberTile(data), callsTile(data)];

// After live (owner-approved density, 13 Dec 2026): calls in the last 30 days and how many the AI answered, from a real
// read of those calls (calls30: the Overview's zella_admin_calls read, last 30 days, up to 100 rows), then open support
// tickets and open alerts from business_detail. The server sends the newest 10 tickets, so a full list says its count is
// of those. No figure is made up: a read that failed, or more calls than it holds, is Not available.
const TICKETS_SENT = 10;
const OPEN_TICKETS = new Set(["open", "in_progress"]);
export function ticketsTile(data) {
  const t = data?.tickets;
  if (!Array.isArray(t)) return { label: "Open support tickets", value: "Not available", note: "" };
  const open = t.filter((x) => OPEN_TICKETS.has(x?.status)).length;
  const note = t.length >= TICKETS_SENT ? `Of the newest ${TICKETS_SENT} tickets` : open ? "Open or in progress" : "None open";
  return { label: "Open support tickets", value: open.toLocaleString("en-US"), note, tone: open ? "warning" : undefined };
}
const ALERTS_SENT = 10;   // DETAIL_LIMITS.alerts in business_detail
export function alertsTile(data) {
  const a = data?.alerts;
  if (!a?.available || typeof a.count !== "number") return { label: "Open alerts", value: "Not available", note: "" };
  // countExact (business_detail since #810) says whether the database counted them. Otherwise the count is the rows
  // sent, which stop at 10: fewer than a full page is every open alert, a full page may be more, so it is "10+"
  const capped = a.countExact !== true && Array.isArray(a.rows) && a.rows.length >= ALERTS_SENT && a.count === a.rows.length;
  return { label: "Open alerts", value: a.count.toLocaleString("en-US") + (capped ? "+" : ""), note: a.count ? "Not resolved" : "Nothing needs attention", tone: a.count ? "warning" : undefined };
}
export function calls30Tile(data, read) {
  const label = "Calls, last 30 days";
  if (!read) return { label, value: "Not available", note: "" };
  if (read.loading && !read.data) return { label, value: "Loading…", note: "" };
  const total = Number(read.data?.total);
  if (read.error || !Number.isFinite(total)) return { label, value: "Not available", note: "Couldn't be read" };
  const all = typeof data?.callCount === "number" ? `${data.callCount.toLocaleString("en-US")} all time` : "";
  return { label, value: total.toLocaleString("en-US"), note: total ? all : "No calls in the last 30 days" };
}
export function answeredTile(read) {
  const label = "Answered by the AI";
  const rows = read?.data?.rows, total = Number(read?.data?.total);
  if (!read || read.error || !Array.isArray(rows) || !Number.isFinite(total)) return { label, value: read?.loading ? "Loading…" : "Not available", note: "" };
  if (rows.length < total) return { label, value: "Not available", note: "Over 100 calls, see AI and phone" };
  // a database without the answered-reader update sends no answered flag: which calls were answered is unknown, so no
  // count is shown rather than a false zero (CodeAnt on #816)
  if (rows.some((r) => typeof r?.answered !== "boolean")) return { label, value: "Not available", note: "Couldn't be read" };
  // answered calls only, by the server's answered flag (D-286): a call is created ringing with ai_handled true, before
  // anyone answers (CodeAnt on #816)
  const n = rows.filter((r) => r?.ai_handled === true && isAnswered(r)).length;
  return { label, value: n.toLocaleString("en-US"), note: total ? `${Math.round((100 * n) / total)}% of calls` : "No calls in the last 30 days" };
}
export const liveTiles = (data, calls30) => [calls30Tile(data, calls30), answeredTile(calls30), ticketsTile(data), alertsTile(data)];
