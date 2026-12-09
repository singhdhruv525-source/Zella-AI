// The redesigned menu (CRM redesign, phase 1; spec docs/superpowers/specs/2026-12-09-crm-redesign-design.md): five
// groups, each page with one home, labels in the business's own words. It uses the same four checks as today's menu
// (itemAllowed: module, role, capability; plus this business's own industry records). Batches switch the live menu to
// it page by page; until then today's buildNavigation stays in use.
import { NAV_ITEMS, capabilityOn, itemAllowed } from "./navConfig.js";

export const NEW_GROUPS = [
  { id: "today", label: "Today" },
  { id: "customers", label: "Customers" },
  { id: "inbox", label: "Inbox" },
  { id: "receptionist", label: "Receptionist and growth" },
  { id: "team", label: "Team and settings" },
];

// Every page that keeps a menu entry, in menu order. A label function gets the business's words (makeTerm).
// Pages not listed here moved (Settings, the bell) or merged into another page's tabs: see crm-feature-map.md.
export const PAGE_HOME = [
  { id: "today", group: "today" },
  { id: "calendar", group: "today", label: () => "Calendar" },
  { id: "tables", group: "today" },
  { id: "dispatch", group: "today", label: (t) => t("jobs") },
  { id: "resources", group: "today" },
  { id: "recurring", group: "today", label: (t) => t("plans") },
  { id: "checkins", group: "today" },
  { id: "waitlist", group: "today" },
  { id: "tasks", group: "today", label: () => "Follow ups" },
  { id: "leads", group: "customers", label: (t) => t("leads") },
  { id: "customers", group: "customers", label: (t) => t("customers") },
  { id: "money", group: "customers", label: () => "Payments and invoices" },
  { id: "inbox", group: "inbox" },
  { id: "calls", group: "inbox" },   // its own page again (owner, 9 Dec 2026, D-274), behind the calls module
  { id: "callbacks", group: "inbox" },
  { id: "drafts", group: "inbox", label: () => "To approve" },
  { id: "spam", group: "inbox" },
  { id: "receptionist", group: "receptionist", label: () => "AI receptionist" },
  { id: "knowledge", group: "receptionist", label: () => "Questions to answer" },
  { id: "automations", group: "receptionist" },
  { id: "reviews", group: "receptionist" },
  { id: "reports", group: "receptionist", label: () => "Reports" },
  { id: "team", group: "team", label: (t) => t("staff_plural") },
  { id: "integrations", group: "team" },
  { id: "settings", group: "team" },
];

// a child page keeps its parent's checks (today's menu shows it only under an allowed parent; CodeAnt on #747)
const ALL = NAV_ITEMS.flatMap((i) => (i.children ? [i, ...i.children.map((c) => ({ ...c, parent: i }))] : [i]));
const byId = Object.fromEntries(ALL.map((i) => [i.id, i]));

export function buildGroupedNavigation(access, term) {
  const items = PAGE_HOME.map((home) => {
    const item = byId[home.id];
    if (!item || !itemAllowed(access, item) || (item.parent && !itemAllowed(access, item.parent))) return null;
    const label = home.label ? home.label(term) : typeof item.label === "function" ? item.label(term) : item.label;
    return { ...item, group: home.group, label, children: undefined, parent: undefined };
  }).filter(Boolean);
  // This business's own industry records sit with its customers, never another industry's.
  const records = (access.recordTypes ?? []).filter((t) => t.enabled && capabilityOn(access.capabilities, t.capability))
    .map((t) => ({ id: `rec:${t.key}`, group: "customers", label: t.plural, icon: t.icon || "folder", page: `rec:${t.key}` }));
  const all = [...items, ...records];
  return NEW_GROUPS.map((g) => ({ ...g, items: all.filter((i) => i.group === g.id) })).filter((g) => g.items.length);
}
