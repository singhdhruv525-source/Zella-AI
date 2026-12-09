// The CRM page system (redesign batch 1, owner 9 Dec 2026: "clean and professional tabs and popup"): one shell for every
// CRM page. These are its pure rules; the browser behaviour (keyboard, focus return) is in tests/browser/crm-today.cjs.
import { test } from "node:test";
import assert from "node:assert/strict";
import { countTabs, dockMode, headerActions, splitSections, MAIN_CARDS } from "../src/crm/pageSystem.js";
import { tabName } from "../src/ui/topTabsLogic.js";

test("counts read the same on every tab row: the figure as the pill's neutral badge, named with the label", () => {
  const tabs = countTabs([["all", "All", 6], ["upcoming", "Upcoming", 4], ["cancelled", "Canceled", 0]]);
  assert.deepEqual(tabs, [
    { key: "all", label: "All", hint: "6", quiet: true },
    { key: "upcoming", label: "Upcoming", hint: "4", quiet: true },
    { key: "cancelled", label: "Canceled", hint: "0", quiet: true },
  ]);
  assert.equal(tabName(tabs[1].label, tabs[1].hint), "Upcoming, 4");
});

test("a count that isn't known yet shows no figure, never 0", () => {
  assert.deepEqual(countTabs([["all", "All", null]]), [{ key: "all", label: "All", hint: undefined, quiet: true }]);
});

test("one primary action in the header band; every other action goes into the overflow menu", () => {
  const acts = [{ key: "book", label: "New service call", primary: true }, { key: "lead", label: "Add lead" }];
  const out = headerActions(acts);
  assert.equal(out.primary.key, "book");
  assert.deepEqual(out.overflow.map((a) => a.key), ["lead"]);
  assert.deepEqual(headerActions([]), { primary: null, overflow: [] });
  // no action marked primary: the first one leads
  assert.equal(headerActions([{ key: "lead", label: "Add lead" }]).primary.key, "lead");
});

test("the phone's bottom: the sticky action and the live strip share one dock instead of stacking", () => {
  assert.equal(dockMode({ action: true, strip: true, docked: true }), "dock");
  assert.equal(dockMode({ action: true, strip: false, docked: true }), "action");
  assert.equal(dockMode({ action: false, strip: true, docked: true }), "strip");
  assert.equal(dockMode({ action: false, strip: false, docked: true }), "none");
  // the live menu keeps its approved stack until the owner merges the redesign
  assert.equal(dockMode({ action: true, strip: true, docked: false }), "stack");
});

test("the most important cards first; the rest fold under one Show more", () => {
  const sections = ["list", "callbacks", "activity", "work", "records", "tasks", "upcoming", "week"].map((key) => ({ key }));
  const { main, more } = splitSections(sections);
  assert.equal(main.length, MAIN_CARDS);
  assert.deepEqual(main.map((s) => s.key), ["list", "callbacks", "activity", "work"]);
  assert.deepEqual(more.map((s) => s.key), ["records", "tasks", "upcoming", "week"]);
  // a page with few cards folds nothing
  assert.deepEqual(splitSections(sections.slice(0, 3)).more, []);
  // a card marked keep stays out of the fold (the live table layout for a restaurant)
  const r = splitSections([{ key: "list" }, { key: "a" }, { key: "b" }, { key: "c" }, { key: "tables", keep: true }, { key: "d" }]);
  assert.ok(r.main.some((s) => s.key === "tables"));
});
