// Phone navigation (approved 25 Nov 2026, P1 to P29): which tabs the bottom bar shows on a phone, as pure
// functions. The CRM tabs are built from buildNavigation()'s output (navConfig.js), so a tab can never open a page the
// menu hides for this person's role, this business's plan or its industry. The admin tabs come from the admin's own
// NAVIGATION list and the person's permissions. Every page stays in the menu; the bar is a shortcut, never the
// only way in.
//
// CRM rule (owner, 22 Dec 2026, D-353; it replaces the 25 Nov tabs): Home | Calls | Messages | Calendar, the same for
// every industry. The whole menu is in the drawer (the button at the top left). A tab the person or the business can't
// open gives its place to the customer list (the industry's word), then to Tasks.

// Under 768 wide: the bottom bar. (The admin dashboard keeps its slim icon rail from 768 to 1023, owner decision 7.)
export const PHONE_MAX = 767;
export const PHONE_QUERY = `(max-width: ${PHONE_MAX}px)`;

export const MORE_TAB = { key: "more", label: "More", icon: "menu" };

// A count on a tab: plain numbers, capped at 99+, nothing for zero or an unknown count.
export function badgeText(count) {
  const n = Number(count);
  if (!Number.isFinite(n) || n <= 0) return "";
  return n > 99 ? "99+" : String(Math.floor(n));
}

// The tab's name for screen readers: the count is part of it ("Inbox, 2 waiting"). state "failed": the count couldn't
// be read; "stale": it is the last one read and may be out of date.
export function tabName(label, count, noun = "waiting", state = "ok") {
  if (state === "failed") return `${label}, count not available`;
  const text = badgeText(count);
  const name = text ? `${label}, ${text} ${noun}` : label;
  return state === "stale" ? `${name}, may be out of date` : name;
}

/**
 * The CRM's four tabs, from buildNavigation(access, term) for this business and person.
 * Returns [{ key, page, label, icon, badge }], in bar order, without duplicates.
 */
export function crmTabs(groups = []) {
  const items = groups.flatMap((g) => g.items);
  const out = [];
  // the tab's own page: Calls without the Calls page would open Callbacks, so its place goes to the customer list
  for (const page of ["today", "calls", "inbox", "calendar"]) {
    const item = [(i) => i.page === page, (i) => i.id === "customers", (i) => i.id === "tasks"]
      .map((is) => items.find(is)).find((i) => i && !out.some((t) => t.key === i.page));
    if (item) out.push({ key: item.page, page: item.page, label: item.label, icon: item.icon, badge: item.badge });
  }
  return out;
}

// The admin bar: Overview | Businesses | Support | Operations | More (owner decision 4). A page the role can't open
// gives its place to the next allowed of Verification and Audit logs.
const ADMIN_PREFERRED = [
  ["Overview", "Overview", "space_dashboard"],
  ["Businesses", "Businesses", "storefront"],
  ["Support", "Support", "support_agent"],
  ["Platform operations", "Operations", "monitor_heart"],
];
const ADMIN_REPLACEMENTS = [
  ["Verification", "Verification", "verified_user"],
  ["Audit logs", "Audit logs", "history"],
];

/**
 * The admin's four page tabs (More is added by the bar).
 *   navigation: the admin NAVIGATION list ({ label, perm, path, ... })
 *   can:        (perm) => boolean, the person's permissions (null perm = everyone)
 * Returns [{ key, page, label, icon, path }]: key and page are the NAVIGATION label (the page's key).
 */
export function adminTabs(navigation = [], can = () => false) {
  const allowed = (label) => {
    const item = navigation.find((n) => n.label === label);
    return item && (!item.perm || can(item.perm)) ? item : null;
  };
  const spare = ADMIN_REPLACEMENTS.filter(([label]) => allowed(label));
  const out = [];
  for (const [label, short, icon] of ADMIN_PREFERRED) {
    const item = allowed(label);
    if (item) { out.push({ key: label, page: label, label: short, icon, path: item.path }); continue; }
    const next = spare.shift();
    if (next) {
      const [rLabel, rShort, rIcon] = next;
      out.push({ key: rLabel, page: rLabel, label: rShort, icon: rIcon, path: allowed(rLabel).path });
    }
  }
  return out;
}

// Which tab is selected: the tab for the open page, or More when the page came from the side panel (P4).
export function selectedTab(tabs, page) {
  return tabs.some((t) => t.key === page) ? page : MORE_TAB.key;
}
