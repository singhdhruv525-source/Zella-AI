// The admin menu's twelve sections (admin dashboard review, 29 Nov 2026): pages that do one job share one menu item, and
// a row of links at the top of each page moves between them. Every page keeps its own address, permission and
// phone tab, so saved links and the server's checks don't change. Pure: tested in web/tests/adminSections.test.mjs.
// `pages` are NAVIGATION labels (OwnerDashboard.jsx), in the order the row shows them; the menu opens the first one
// the admin may use.
export const ADMIN_SECTIONS = [
  { key: "Overview", icon: "space_dashboard", group: null, pages: ["Overview"] },
  // Signups is part of Businesses (owner, 21 Dec 2026, D-348): its pages are sub items in the sidebar, not a row of links
  { key: "Businesses", icon: "storefront", group: "Businesses", pages: ["Businesses", "Signups", "Verification"], subNav: { Businesses: "All businesses" }, subIcons: { Businesses: "list_alt", Signups: "person_add", Verification: "verified_user" } },
  { key: "Industries", icon: "category", group: "Configuration", pages: ["Industry configuration", "Modules & features"] },
  // one screen with its own tabs (owner, 20 Dec 2026): /plans and /offers both open it, so no row of links on top
  { key: "Plans and offers", icon: "credit_card", group: "Configuration", pages: ["Plans & subscriptions", "Offers & promotions"], oneScreen: true },
  { key: "AI and phone", icon: "smart_toy", group: "AI & communications", pages: ["AI and phone"] },
  { key: "Messaging", icon: "forum", group: "AI & communications", pages: ["Messaging"] },
  // its own item (owner, 14 Dec 2026: "make a providers tab in side bar not in settings")
  { key: "Providers", icon: "hub", group: "AI & communications", pages: ["Providers"] },
  // one screen with four tabs (owner, 20 Dec 2026): Health, Go live, Automations and Integrations, so no row of links
  { key: "Operations", icon: "monitor_heart", group: "Operations", pages: ["Platform operations", "Automations", "Integrations"], oneScreen: true },
  { key: "Support", icon: "support_agent", group: "Operations", pages: ["Support"] },
  // its own item right below Support (owner, 21 Dec 2026: "bot should get own page below support"): Live chat, Knowledge,
  // Behavior and Test of the Zella Voice assistant (D-346, D-349)
  { key: "Help assistant", icon: "smart_toy", group: "Operations", pages: ["Help assistant"] },
  { key: "Security", icon: "gpp_maybe", group: "Administration", pages: ["Security & abuse", "Users & access", "Audit logs"] },
  { key: "Settings", icon: "settings", group: "Administration", pages: ["Settings"] },
];
export const SECTION_GROUPS = [null, "Businesses", "Configuration", "AI & communications", "Operations", "Administration"];

// The section a page belongs to, or null.
export const sectionOf = (page) => ADMIN_SECTIONS.find((s) => s.pages.includes(page)) ?? null;

// The sections this admin sees, each with the pages they may open (in order) and the page its menu item opens.
//   allowed(page) => boolean: the admin may open that NAVIGATION page.
export function visibleSections(allowed) {
  return ADMIN_SECTIONS.map((s) => ({ ...s, open: s.pages.filter((p) => allowed(p)) }))
    .filter((s) => s.open.length > 0)
    .map((s) => ({ ...s, entry: s.open[0] }));
}

// The links at the top of a page: the other pages of its section this admin may open, with the page itself. Empty when
// the section has only one page they may use (nothing to move between).
export function sectionLinks(page, allowed) {
  const s = sectionOf(page);
  if (!s || s.oneScreen || s.subNav) return [];
  const open = s.pages.filter((p) => allowed(p));
  return open.length > 1 && open.includes(page) ? open : [];
}

// A section whose pages show as sub items under it in the sidebar (Businesses: All businesses, Signups, Verification),
// each with its label there; [] for the others. The admin's permissions still pick which ones show (visibleSections).
export function subNavOf(section) {
  if (!section?.subNav) return [];
  // icon: shown in the narrow icon rail, where there is no room for the words (PR 935, 5006907828)
  return section.pages.map((page) => ({ page, label: section.subNav[page] ?? page, icon: section.subIcons?.[page] ?? section.icon }));
}

// The admin header's breadcrumb after "Platform" (owner, 21 Dec 2026): a page shown as a sub item under its section
// (Businesses: Signups, Verification) names its section first, and one open item (a signup's name) comes last.
//   crumbsOf("Signups", { title, item }) => ["Businesses", "Signups", "<name>"]
export function crumbsOf(page, { title, item } = {}) {
  const s = sectionOf(page);
  const label = title ?? page;
  const crumbs = s?.subNav && page !== s.pages[0] ? [s.key, label] : [label];
  return item ? [...crumbs, item] : crumbs;
}
