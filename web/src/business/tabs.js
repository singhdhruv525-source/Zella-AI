// The tabs of one business's page and their addresses: /businesses/<id>/<slug> (BIZ-30). Slugs are single words, so
// they never clash with "setup" (the wizard) or need a dash. Pure: tested in web/tests/businessTabs.test.mjs.
export const DETAIL_TABS = [
  { slug: "overview", label: "Overview" },
  { slug: "billing", label: "Billing" },
  { slug: "configuration", label: "Configuration" },
  { slug: "people", label: "People" },
  { slug: "locations", label: "Locations" },
  { slug: "receptionist", label: "AI receptionist" },
  { slug: "phone", label: "Phone and integrations" },
  { slug: "automations", label: "Automations" },
  { slug: "calls", label: "Calls" },
  // Support tickets are inside Activity (owner, 20 Dec 2026): one "Activity and support" tab
  { slug: "activity", label: "Activity and support" },
];
export const DEFAULT_TAB = "overview";
export const isDetailTab = (slug) => DETAIL_TABS.some((t) => t.slug === slug);
// An old tab address and the tab that has its content now: /businesses/<id>/support opens Activity and support
// (owner, 20 Dec 2026), so saved links keep working; the shell corrects the address.
export const TAB_MOVED = Object.freeze({ support: "activity" });
// The corrected address for an old tab address (/businesses/<id>/support to /businesses/<id>/activity), or null.
export function movedTabPath(pathname) {
  const m = /^\/businesses\/([^/]+)\/([^/]+)\/?$/.exec(pathname ?? "");
  return m && Object.hasOwn(TAB_MOVED, m[2]) ? `/businesses/${m[1]}/${TAB_MOVED[m[2]]}` : null;
}
export const detailTabOf = (slug) => (Object.hasOwn(TAB_MOVED, slug ?? "") ? TAB_MOVED[slug] : isDetailTab(slug) ? slug : DEFAULT_TAB);

// Where focus goes from tab `index` of `count` for a key (roving tabindex, WAI-ARIA tabs), or null for other keys.
// orientation: "horizontal" when the tabs run across (a narrow screen): Up and Down are then left alone, so the page
// still scrolls with them (WAI-ARIA tabs pattern). "vertical" or none: both pairs move.
export function tabKeyTarget(key, index, count, orientation) {
  if (orientation === "horizontal" && (key === "ArrowUp" || key === "ArrowDown")) return null;
  // Right and Down move on, Left and Up move back: the tabs run across on a narrow screen and down the side rail on a wide one
  if (key === "ArrowRight" || key === "ArrowDown") return (index + 1) % count;
  if (key === "ArrowLeft" || key === "ArrowUp") return (index - 1 + count) % count;
  if (key === "Home") return 0;
  if (key === "End") return count - 1;
  return null;
}

// Where a row's overflow menu (ManageMenu, drawn fixed at the end of the page) starts, so it stays inside the window
// (CodeAnt on #697): below its button (gap px under it) when it fits; above it when it doesn't and it fits there; else
// pinned margin px inside the window. button: { top, bottom } on screen; height: the menu's (0 before it is measured).
export function menuTop(button, height, viewport, gap = 4, margin = 8) {
  const below = button.bottom + gap;
  if (below + height <= viewport - margin) return below;
  const above = button.top - gap - height;
  if (above >= margin) return above;
  return Math.max(margin, Math.min(below, viewport - margin - height));
}
