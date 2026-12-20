// The top tabs shell (owner decision MA6, the approved top tabs mock-up): the header band compacts after 48 px of
// scroll and returns under 8 px, the tabs are one horizontal tablist across their groups, the current tab is scrolled
// into its row, and on a phone or compact header Edit setup and Refresh move into Manage. Pure: web/src/ui/topTabsLogic.js.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  COMPACT_AT, EXPAND_UNDER, compactNext, reserveFor, fadeEdges, flatTabs, foldActions, rowScrollTarget, stepName, tabMove, tabName,
} from "../src/ui/topTabsLogic.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

// ---------------------------------------------------------------- compact header
test("the header compacts after 48 px of scroll and returns only under 8 px", () => {
  assert.equal(COMPACT_AT, 48);
  assert.equal(EXPAND_UNDER, 8);
  assert.equal(compactNext(false, 0), false);
  assert.equal(compactNext(false, 48), false, "48 is not past 48");
  assert.equal(compactNext(false, 49), true);
  // the gap between 8 and 48 keeps the state it has, so the header never flickers
  assert.equal(compactNext(true, 30), true);
  assert.equal(compactNext(false, 30), false);
  assert.equal(compactNext(true, 8), true, "8 is not under 8");
  assert.equal(compactNext(true, 7), false);
});

test("a page too short to stay scrolled once the header shrinks never compacts (no loop)", () => {
  // 120 px of scroll room, the header shrinks by 90: compacting would leave 30, under the 48 it needs
  assert.equal(compactNext(false, 60, { spare: 120, shrink: 90 }), false);
  assert.equal(compactNext(false, 60, { spare: 400, shrink: 90 }), true);
  // once compact, only the scroll position decides
  assert.equal(compactNext(true, 20, { spare: 30, shrink: 90 }), true);
});

test("compacting never moves the content: the header keeps the height it gave up as space below it", () => {
  // without this the browser's scroll anchoring pulled the page back by the shrink (120 px to 5), under 8 px, and the
  // header flipped between full and compact dozens of times a second on a phone
  assert.equal(reserveFor(242, 126), 116);
  assert.equal(reserveFor(242, 242), 0);
  assert.equal(reserveFor(0, 126), 0, "not measured yet: nothing reserved");
  assert.equal(reserveFor(120, 130), 0, "never negative");
  const css = src("ui/topTabs.css");
  assert.match(css, /\.zt\.is-compact \{[^}]*margin-bottom: calc\(var\(--zt-gap, var\(--zella-space-4\)\) \+ var\(--zt-reserve, 0px\)\);/);
  assert.match(css, /html:has\(\.zt\) \{ overflow-anchor: none; \}/);
  // a page that sets its own gap sets --zt-gap, never margin-bottom, so the reserve always applies
  assert.doesNotMatch(src("PlansPage.css") + src("CreateBusinessWizard.css") + src("settings/settings.css") + src("IndustryConfiguration.css"), /\.zt\b[^{]*\{[^}]*margin-bottom/);
  const shell = src("ui/TopTabs.jsx");
  assert.match(shell, /el\.style\.setProperty\("--zt-reserve", `\$\{reserveFor\(/);
});

// ---------------------------------------------------------------- keyboard
test("tabs are one horizontal row: Left, Right, Home and End move and wrap across groups; Up and Down stay with the page", () => {
  const groups = [{ key: "a", tabs: [{ key: "overview" }, { key: "calls" }] }, { key: "b", tabs: [{ key: "people" }] }, { key: "c", tabs: [{ key: "billing" }] }];
  const flat = flatTabs(groups);
  assert.deepEqual(flat.map((t) => t.key), ["overview", "calls", "people", "billing"]);
  assert.deepEqual(flat.map((t) => t.group), ["a", "a", "b", "c"]);
  assert.equal(tabMove("ArrowRight", 1, flat.length), 2, "Right crosses into the next group");
  assert.equal(tabMove("ArrowRight", 3, flat.length), 0, "Right wraps at the end");
  assert.equal(tabMove("ArrowLeft", 0, flat.length), 3, "Left wraps at the start");
  assert.equal(tabMove("Home", 2, flat.length), 0);
  assert.equal(tabMove("End", 0, flat.length), 3);
  assert.equal(tabMove("ArrowDown", 1, flat.length), null);
  assert.equal(tabMove("ArrowUp", 1, flat.length), null);
  assert.equal(tabMove("Enter", 1, flat.length), null);
  assert.equal(tabMove("Escape", 1, flat.length), null, "Escape is the Manage menu's, never the tabs'");
});

test("the keyboard reuses tabKeyTarget from business/tabs.js, always horizontal", () => {
  const s = src("ui/topTabsLogic.js");
  assert.match(s, /import \{ tabKeyTarget \} from "\.\.\/business\/tabs\.js";/);
  assert.match(s, /tabKeyTarget\(key, index, count, "horizontal"\)/);
});

test("a tab with a hint says it in its name; the group names stay out of the name", () => {
  assert.equal(tabName("People", "No owner"), "People, No owner");
  assert.equal(tabName("Calls", ""), undefined);
  assert.equal(tabName("Calls", null), undefined);
  assert.equal(stepName(10, 12, "Locations: optional, not set up"), "Step 11 of 12, Locations: optional, not set up");
});

// ---------------------------------------------------------------- the row on a phone
test("the current tab is scrolled into its row, centred, only when it isn't already in view", () => {
  const row = { scrollLeft: 0, clientWidth: 360, scrollWidth: 1100 };
  assert.equal(rowScrollTarget({ left: 100, width: 80 }, row), null, "already in view: the row stays");
  // off to the right: centred
  assert.equal(rowScrollTarget({ left: 700, width: 100 }, row), 700 - (360 - 100) / 2);
  // near the end: never past the end of the row
  assert.equal(rowScrollTarget({ left: 1040, width: 60 }, row), 1100 - 360);
  // off to the left: never before the start
  assert.equal(rowScrollTarget({ left: 10, width: 80 }, { ...row, scrollLeft: 400 }), 0);
  // half hidden under a fade edge counts as not in view
  assert.equal(rowScrollTarget({ left: 300, width: 80 }, row), 300 - (360 - 80) / 2);
  // a row that doesn't scroll never moves
  assert.equal(rowScrollTarget({ left: 700, width: 100 }, { scrollLeft: 0, clientWidth: 1200, scrollWidth: 1200 }), null);
});

test("the fade shows on the edge that has more", () => {
  assert.deepEqual(fadeEdges(0, 360, 1100), { start: false, end: true });
  assert.deepEqual(fadeEdges(200, 360, 1100), { start: true, end: true });
  assert.deepEqual(fadeEdges(740, 360, 1100), { start: true, end: false });
  assert.deepEqual(fadeEdges(0, 1200, 1200), { start: false, end: false });
});

// ---------------------------------------------------------------- actions and Manage
test("compact or on a phone, Edit setup and Refresh move into Manage; the first status stays", () => {
  const edit = { key: "edit", fold: "compact", menu: { label: "Edit setup" } };
  const refresh = { key: "refresh", fold: "phone", menu: { label: "Refresh" } };
  const save = { key: "save", menu: null };
  const acts = [edit, refresh, save];
  assert.deepEqual(foldActions(acts, { compact: false, phone: false }), { shown: ["edit", "refresh", "save"], menu: [] });
  assert.deepEqual(foldActions(acts, { compact: true, phone: false }), { shown: ["refresh", "save"], menu: [{ key: "edit", label: "Edit setup" }] });
  assert.deepEqual(foldActions(acts, { compact: false, phone: true }), { shown: ["save"], menu: [{ key: "edit", label: "Edit setup" }, { key: "refresh", label: "Refresh" }] });
  // an action with nothing to put in the menu is never hidden
  assert.deepEqual(foldActions([{ key: "x", fold: "compact", menu: null }], { compact: true, phone: true }).shown, ["x"]);
});

// ---------------------------------------------------------------- the component and its styles
test("one shared shell: a header band, one tablist of grouped pills, and the stepper, in web/src/ui", () => {
  const s = src("ui/TopTabs.jsx");
  assert.match(s, /role="tablist"/);
  assert.match(s, /aria-orientation="horizontal"/);
  assert.match(s, /role="tab"/);
  assert.match(s, /aria-selected=\{on\}/);
  assert.match(s, /tabIndex=\{on \? 0 : -1\}/);
  assert.match(s, /aria-current=\{s\.current \? "step" : undefined\}/);
  assert.match(s, /<nav className=\{`zt-steps-wrap /);
  assert.match(s, /<ol>/);
  assert.match(s, /aria-hidden="true">\{g\.label\}/, "group names are only visual");
  assert.match(s, /compactNext\(/);
  assert.match(s, /rowScrollTarget\(/);
});

test("the shell's styles: 44 px targets, reduce motion, tokens only, a tinted band, pinned with the tabs", () => {
  const css = src("ui/topTabs.css");
  assert.match(css, /\.zt \{[^}]*position: sticky;/);
  assert.match(css, /\.zt-tab \{[^}]*min-height: 44px;/);
  assert.match(css, /\.zt-step \{[^}]*min-height: 44px;/);
  assert.match(css, /@media \(prefers-reduced-motion: reduce\)/);
  assert.match(css, /\.zt-tab\[aria-selected="true"\] \.zt-pill,[^{]*\{[^}]*var\(--zella-primary-soft\)/);
  assert.doesNotMatch(css, /#[0-9a-fA-F]{3,8}\b/, "no raw colours (UX-13)");
  const small = [...css.matchAll(/font-size: (\d+(\.\d+)?)px/g)].map((m) => Number(m[1])).filter((n) => n < 12);
  assert.deepEqual(small, [], "no admin text under 12 px");
});

// ---------------------------------------------------------------- where the shell is used
test("the price list: the plan in the header band in its tint, the picker a radio group in the actions, sections as tabs", () => {
  const s = src("admin/PriceList.jsx");
  assert.doesNotMatch(s, /sp-brail/);
  assert.match(s, /<TopTabs tint=\{tierTint\(plan\)\}/);
  assert.match(s, /actions=\{\[\{ key: "plan", node: picker \}, refresh\]\}/);
  assert.match(s, /role="radiogroup" aria-label="Plan" onKeyDown=\{chipKeys\}/);
  assert.match(s, /label: "Price list sections", idPrefix: "pr", current: section/);
  assert.match(s, /role="tabpanel" aria-labelledby=\{`pr-tab-\$\{section\}`\}/);
});

test("plan detail: the same shell, back to all plans, four tabs, the panel labelled by its tab", () => {
  const s = src("admin/PlansHome.jsx");
  assert.doesNotMatch(s, /po-rail|po-rnav/);
  assert.match(s, /back=\{\{ label: "All plans", onClick: onBack \}\}/);
  assert.match(s, /idPrefix: "po", current: tab, onSelect: setTab/);
  assert.match(s, /id="po-panel" role="tabpanel" aria-labelledby=\{`po-tab-\$\{tab\}`\}/);
});

test("Settings: the admin's categories as tabs and its pages as a second row; the business app keeps its tree", () => {
  const w = src("settings/SettingsWorkspace.jsx");
  assert.match(w, /layout = "tree"/);
  assert.match(w, /if \(layout === "tabs"\) \{/);
  assert.match(w, /idPrefix: "zs-cat"/);
  assert.match(w, /<PillNav label=\{`\$\{cat\.label\} pages`\} className="zt-sub"/);
  assert.match(w, /actions=\{\[\{ key: "search", node: searchBox \}\]\}/, "the search stays, in the header");
  assert.match(src("SettingsPage.jsx"), /layout="tabs" \/>/);
  assert.doesNotMatch(src("BusinessSettings.jsx"), /layout="tabs"/, "the CRM is out of scope");
});

test("Industries: a searchable industry picker in the header band, not 28 tabs", () => {
  const s = src("IndustryConfiguration.jsx");
  assert.doesNotMatch(s, /<aside className="owner-panel ic-list">/);
  assert.match(s, /function IndustryPicker\(/);
  assert.match(s, /aria-expanded=\{open\} aria-controls="ic-picker-panel"/);
  assert.match(s, /if \(e\.key === "Escape" && open\) \{ e\.stopPropagation\(\); close\(\); \}/);
  assert.match(s, /placeholder="Filter industries" aria-label="Filter industries"/);
  // choosing still goes through select(), which asks first about unsaved changes
  assert.match(s, /onPick=\{select\}/);
});

test("the screens that already had top tabs use the same pills", () => {
  assert.match(src("admin/adminOps.jsx"), /<PillTabs label=\{label\} idPrefix=\{id\} controls=\{null\}/);
  assert.match(src("SecurityAbuse.jsx"), /<PillTabs label="Security and abuse sections"/);
  assert.doesNotMatch(src("SecurityAbuse.jsx"), /className="op-tabs"/);
  // AI and phone moved to the UI Kit (owner, 20 Dec 2026): its six views are tabs that are addresses, the current one
  // marked for screen readers (aria-current), as the pills were
  assert.match(src("admin/aiphone/AiPhonePage.jsx"), /<nav aria-label="AI and phone views"/);
  assert.match(src("admin/aiphone/AiPhonePage.jsx"), /aria-current=\{view === key \? "page" : undefined\}/);
  for (const f of ["admin/AutomationsPage.jsx", "admin/MessagingPage.jsx", "admin/BillingRecords.jsx"]) assert.match(src(f), /<Tabs label="[^"]+ sections"/, f);
});

test("the band never clips Manage or a picker: its decoration is a clipped layer of its own", () => {
  const css = src("ui/topTabs.css");
  const band = css.match(/\.zt-band \{([^}]*)\}/)?.[1] ?? "";
  assert.doesNotMatch(band, /overflow: hidden/);
  assert.match(css, /\.zt-deco \{[^}]*overflow: hidden;/);
});

// review 6176877194: with New industry open, choosing the industry that was open before goes back to it (its draft
// kept), never leaves the New industry form on screen; another industry still asks first when something is unsaved
test("Industries: picking the industry that was open before closes New industry and keeps its draft", () => {
  const page = src("IndustryConfiguration.jsx");
  const sel = page.slice(page.indexOf("function select(id) {"), page.indexOf("function discardAndSwitch()"));
  assert.match(sel, /if \(id === selectedId\) \{\n\s+if \(creating\) \{ setCreating\(false\); setNotice\(""\); setError\(""\); \}\n\s+return;\n\s+\}/);
  assert.ok(sel.indexOf("if (id === selectedId)") < sel.indexOf("if (unsaved)"), "the same industry needs no unsaved question: its draft stays");
  assert.match(sel, /if \(unsaved\) \{\n\s+setPendingReload\(false\);\n\s+setPendingId\(id\);/);
});

// review thread 4794443375: Discard and switch from the New industry form opens the industry chosen, never leaves the
// New industry form on screen
test("Industries: Discard and switch closes New industry", () => {
  const page = src("IndustryConfiguration.jsx");
  const fn = page.slice(page.indexOf("function discardAndSwitch() {"), page.indexOf("\n  }\n", page.indexOf("function discardAndSwitch() {")));
  assert.match(fn, /setSelectedId\(pendingId\);/);
  assert.match(fn, /setCreating\(false\);/);
});
