// The business page's side rail (owner approved the redesign mock-up, 1 Dec 2026): the page's sections grouped by what
// the admin is doing (running the business, setting it up, money and support), each with what's missing beside its
// name. Hints come only from what business_detail already sent; a read that wasn't sent or failed gives no hint (UX-1).
// Locations is first in Set up (a location is the frame the receptionist, phone and people settings sit in) and shows
// only when the server says the business can have more than one (business/locations.js showLocations).
// Pure: web/tests/businessSections.test.mjs.

import { standingView } from "./billingTab.js";

// Support tickets joined Activity (owner, 20 Dec 2026: one "Activity and support" tab), so the last group is Money.
// The groups show in the tab row as thin dividers, in this order (owner-approved mock-up, 20 Dec 2026).
export const SECTION_GROUPS = Object.freeze([
  { key: "run", label: "Run it", tabs: ["overview", "calls", "automations", "activity"] },
  { key: "setup", label: "Set up", tabs: ["locations", "receptionist", "phone", "people", "configuration"] },
  { key: "money", label: "Money", tabs: ["billing"] },
]);

// tabs: the sections this admin may open (DETAIL_TABS, filtered by the page). Groups keep their order; an empty one goes.
export function groupedTabs(tabs) {
  const bySlug = new Map((tabs ?? []).map((t) => [t.slug, t]));
  return SECTION_GROUPS.map((g) => ({ ...g, tabs: g.tabs.map((s) => bySlug.get(s)).filter(Boolean) })).filter((g) => g.tabs.length);
}

// { [slug]: short words } for the sections missing something a business needs to run
export function sectionHints(data) {
  const out = {};
  if (Array.isArray(data?.members)) {
    const owner = data.members.some((m) => m.role === "owner" && m.status === "active");
    const inv = data.invitation;
    if (!owner && !inv) out.people = "No owner";
    else if (!owner && (inv?.status === "failed" || inv?.status === "expired")) out.people = inv.status === "failed" ? "Invitation failed" : "Invitation expired";
  }
  if (data?.numbers?.available && Array.isArray(data.numbers.rows) && !data.numbers.rows.length) out.phone = "No number";
  const rs = data?.receptionist?.status;
  if (typeof rs === "string" && rs !== "active") out.receptionist = rs === "missing" ? "Not set up" : "Off";
  return out;
}

// The Billing tab's badge (UX-1): the standing word the Billing tab itself shows, from the same read
// (zella_admin_business_billing), only when something is wrong. Paid up and every other word: no badge. A read that is
// loading or not on this server: no badge, never a guess from another read. read: the read's state ({ error }); a read
// that failed shows "Not available", so a warning that was there never just disappears.
const BILLING_BADGE = new Set(["payment_failed", "read_only", "paused", "suspended"]);
export function billingHint(bill, read = {}) {
  if (read?.error) return { text: "Not available", tone: "quiet" };
  if (!BILLING_BADGE.has(bill?.standing?.word)) return null;
  const { word, tone } = standingView(bill, null);
  return { text: word, tone };
}
