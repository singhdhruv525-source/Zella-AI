// A business page's vital tiles (admin dashboard redesign, 30 Nov 2026): owner, plan, phone number, calls and go live
// progress, each from what business_detail (detail.ts) already sent. A value that wasn't sent or couldn't be read says
// so; nothing is made up. Pure: tested in web/tests/businessVitals.test.mjs.
import { goLiveRows } from "./goLiveReadiness.js";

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
  if (!p) return { label: "Plan", value: "Not sent", note: "" };
  if (!p.available) return { label: "Plan", value: "Not available", note: "Couldn't be read" };
  if (!p.plan) return { label: "Plan", value: "No plan", note: "Set it on Billing", tone: "warning" };
  return { label: "Plan", value: words(p.plan.tier), note: `${words(p.plan.billing_interval)}, version ${p.plan.version}` };
}

export function numberTile(data) {
  const n = data?.numbers;
  if (!n) return { label: "Phone number", value: "Not sent", note: "" };
  if (!n.available) return { label: "Phone number", value: "Not available", note: "Couldn't be read" };
  const rows = Array.isArray(n.rows) ? n.rows : [];
  if (!rows.length) return { label: "Phone number", value: "None yet", note: "Assign one on Phone & integrations", tone: "warning" };
  return { label: "Phone number", value: rows[0].e164, note: rows.length > 1 ? `and ${rows.length - 1} more` : words(rows[0].status) };
}

export function callsTile(data) {
  const c = data?.callCount;
  return typeof c === "number"
    ? { label: "Calls recorded", value: c.toLocaleString("en-US"), note: c ? "All time" : "No calls yet" }
    : { label: "Calls recorded", value: "Not available", note: "" };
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
