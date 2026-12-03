// The business page's sections (owner approved the redesign mock-up, 1 Dec 2026; since the owner decision of 3 Dec 2026
// they are a row of tabs under the header, with no second sidebar): the page's sections grouped by what the admin is doing (running the business, setting it up, money and support), each with what's missing beside its
// name. Hints come only from what business_detail already sent; a read that wasn't sent or failed gives no hint (UX-1).
// Locations is first in Set up (a location is the frame the receptionist, phone and people settings sit in) and shows
// only when the server says the business can have more than one (business/locations.js showLocations).
// Pure: web/tests/businessSections.test.mjs.

export const SECTION_GROUPS = Object.freeze([
  { key: "run", label: "Run it", tabs: ["overview", "calls", "automations", "activity"] },
  { key: "setup", label: "Set up", tabs: ["locations", "receptionist", "phone", "people", "configuration"] },
  { key: "money", label: "Money and support", tabs: ["billing", "support"] },
]);

// tabs: the sections this admin may open (DETAIL_TABS, filtered by the page). Groups keep their order; an empty one goes.
export function groupedTabs(tabs) {
  const bySlug = new Map((tabs ?? []).map((t) => [t.slug, t]));
  return SECTION_GROUPS.map((g) => ({ ...g, tabs: g.tabs.map((s) => bySlug.get(s)).filter(Boolean) })).filter((g) => g.tabs.length);
}

// The tab row: the groups in order, each tab with its place in the row (for the arrow keys), its hint (a short badge)
// and its accessible name, which carries the hint ("People, No owner"); the group labels are only visual.
export function tabRow(tabs, hints) {
  let index = 0;
  return groupedTabs(tabs).map((g) => ({
    key: g.key, label: g.label,
    tabs: g.tabs.map((t) => {
      const hint = hints?.[t.slug] || null;
      return { slug: t.slug, label: t.label, hint, name: hint ? `${t.label}, ${hint}` : t.label, index: index++ };
    }),
  }));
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
  if (data?.plan?.available && !data.plan.plan) out.billing = "No plan";
  const rs = data?.receptionist?.status;
  if (typeof rs === "string" && rs !== "active") out.receptionist = rs === "missing" ? "Not set up" : "Off";
  return out;
}
