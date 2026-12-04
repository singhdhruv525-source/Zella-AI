// The top tabs shell's rules (owner decision MA6, the approved top tabs mock-up, "Sticky and keyboard"). Pure: tested in
// web/tests/topTabs.test.mjs. The component is web/src/ui/TopTabs.jsx.
import { tabKeyTarget } from "../business/tabs.js";

// The header compacts once the page has scrolled past 48 px and returns only under 8 px: the gap stops it flickering.
export const COMPACT_AT = 48;
export const EXPAND_UNDER = 8;

// prev: compact now; y: the page's scroll; spare: how far the page can scroll at all; shrink: how much shorter the
// header gets when it compacts. A page that couldn't stay past 48 px once the header shrinks stays full, or the
// shorter page would scroll back under 8 px and loop.
export function compactNext(prev, y, { spare = Infinity, shrink = 0 } = {}) {
  if (prev) return !(y < EXPAND_UNDER);
  return y > COMPACT_AT && spare - shrink > COMPACT_AT;
}

// The space a compact header keeps below itself (px): the height it gave up, so the content under it never moves when it
// compacts. Without it the browser's scroll anchoring pulled the page back by the shrink, under 8 px, and the header
// flipped between full and compact many times a second. full: its height when full (0 until measured).
export const reserveFor = (full, current) => Math.max(0, Math.round(full - current));

// The tabs of every group in the order shown, each with its group's key: the keyboard moves through this list
export const flatTabs = (groups) => (groups ?? []).flatMap((g) => (g.tabs ?? []).map((t) => ({ ...t, group: g.key })));

// Where Left, Right, Home and End move (wrapping across the groups); null for every other key. The tabs run across,
// so Up and Down are left to the page (WAI-ARIA tabs); Escape belongs to the Manage menu.
export const tabMove = (key, index, count) => tabKeyTarget(key, index, count, "horizontal");

// A tab's accessible name carries its hint ("People, No owner"); without one the visible label is the name
export const tabName = (label, hint) => (hint ? `${label}, ${hint}` : undefined);

// A step's name: "Step 11 of 12, Locations: optional, not set up"
export const stepName = (index, count, said) => `Step ${index + 1} of ${count}, ${said}`;

// The scrollLeft that brings an item fully into its sideways row, centred, or null when it is already in view clear of
// the fade edges (pad) or the row doesn't scroll. item: { left, width } within the row's content.
export function rowScrollTarget(item, { scrollLeft, clientWidth, scrollWidth }, pad = 40) {
  if (scrollWidth <= clientWidth) return null;
  const inView = item.left >= scrollLeft + (scrollLeft > 0 ? pad : 0) && item.left + item.width <= scrollLeft + clientWidth - pad;
  if (inView) return null;
  const centred = item.left - (clientWidth - item.width) / 2;
  return Math.max(0, Math.min(scrollWidth - clientWidth, centred));
}

// Which edges of a sideways row fade: the one that has more to see
export const fadeEdges = (scrollLeft, clientWidth, scrollWidth) => ({
  start: scrollLeft > 2,
  end: scrollLeft + clientWidth < scrollWidth - 2,
});

// Header actions: fold "compact" moves into Manage when the header is compact or on a phone (Edit setup); fold
// "phone" only on a phone (Refresh). An action with nothing for the menu always stays. Returns the keys shown and the
// menu entries ({ key, ...menu }) to put first in Manage.
export function foldActions(actions, { compact, phone }) {
  const shown = [], menu = [];
  for (const a of actions ?? []) {
    const folded = a.menu && ((a.fold === "compact" && (compact || phone)) || (a.fold === "phone" && phone));
    if (folded) menu.push({ key: a.key, ...a.menu });
    else shown.push(a.key);
  }
  return { shown, menu };
}
