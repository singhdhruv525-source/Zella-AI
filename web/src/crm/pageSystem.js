// The CRM page system (redesign batch 1; docs/DESIGN_SYSTEM.md "CRM page system"): one shell for every CRM page, built
// from the admin dashboard's approved parts. Header band (TopTabs, the industry tint and picture) with one primary
// action and an overflow menu, one page tab row (PillTabs), then the content: figures, the page's main list, then its
// cards, the less used ones folded. Record details open in the Popup (a side drawer on desktop, the sheet on a phone).
// These are its pure rules (web/tests/crmPageSystem.test.mjs).

// Tab counts, the same on every row: the figure as the pill's neutral badge (PillTabs `hint`, quiet: a count is not a
// warning, and only the selected tab is coral), part of the tab's name ("Upcoming, 4"). A count not known yet shows
// nothing, never 0. options: [[key, label, count]].
export function countTabs(options) {
  return options.map(([key, label, n]) => {
    const known = n !== null && n !== undefined;
    return { key, label, hint: known ? String(n) : undefined, quiet: true };
  });
}

// The header band holds one primary action; every other action goes into the overflow menu (More actions), never a row
// of buttons. actions: [{ key, label, icon, primary }] in the page's order.
export function headerActions(actions = []) {
  if (!actions.length) return { primary: null, overflow: [] };
  const primary = actions.find((a) => a.primary) ?? actions[0];
  return { primary, overflow: actions.filter((a) => a !== primary) };
}

// The phone's bottom: the sticky action and the live strip ("2 callers want a person") share one dock above the bar
// instead of two stacked bars over the content. docked: the redesign is on (the live menu keeps its approved stack).
export function dockMode({ action, strip, docked }) {
  if (!docked) return action && strip ? "stack" : action ? "action" : strip ? "strip" : "none";
  if (action && strip) return "dock";
  return action ? "action" : strip ? "strip" : "none";
}

// How many cards a page shows before Show more: its main list and the three that matter most for the industry.
export const MAIN_CARDS = 4;

// The first cards stay; the rest fold under one Show more. A card marked keep never folds (a restaurant's live table
// layout).
export function splitSections(sections, count = MAIN_CARDS) {
  const main = [], more = [];
  for (const s of sections) (s.keep || main.filter((m) => !m.keep).length < count ? main : more).push(s);
  return { main, more };
}
