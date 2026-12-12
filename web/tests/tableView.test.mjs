import { test } from "node:test";
import assert from "node:assert/strict";
import { nextSort, ariaSort, visibleColumns, toggleColumn, loadPrefs, savePrefs, selectionState, toggleRow, toggleAll, bulkSummary, withUnchanged } from "../src/ui/table/tableView.js";

const COLS = [
  { key: "name", label: "Name", locked: true },
  { key: "stage", label: "Stage" },
  { key: "source", label: "Source" },
  { key: "owner", label: "Owner", hidden: true },
];

test("a header click sorts ascending, then descending, then back to the default", () => {
  assert.deepEqual(nextSort(null, "name"), { key: "name", dir: "asc" });
  assert.deepEqual(nextSort({ key: "name", dir: "asc" }, "name"), { key: "name", dir: "desc" });
  assert.equal(nextSort({ key: "name", dir: "desc" }, "name"), null);
  assert.deepEqual(nextSort({ key: "name", dir: "desc" }, "stage"), { key: "stage", dir: "asc" });
});

test("aria-sort names the sorted column for screen readers", () => {
  assert.equal(ariaSort({ key: "name", dir: "asc" }, "name"), "ascending");
  assert.equal(ariaSort({ key: "name", dir: "desc" }, "name"), "descending");
  assert.equal(ariaSort({ key: "name", dir: "desc" }, "stage"), "none");
});

test("aria-sort reports the page's default order before any header click", () => {
  const fallback = { key: "added", dir: "desc" };
  assert.equal(ariaSort(null, "added", fallback), "descending");
  assert.equal(ariaSort(null, "name", fallback), "none");
  assert.equal(ariaSort({ key: "name", dir: "asc" }, "added", fallback), "none", "a chosen sort replaces the default");
  assert.equal(ariaSort(null, "added"), "none");
});

test("columns: defaults hide what is marked hidden, a locked column can never be hidden", () => {
  assert.deepEqual(visibleColumns(COLS, null).map((c) => c.key), ["name", "stage", "source"]);
  const shown = toggleColumn(COLS, null, "owner");
  assert.deepEqual(visibleColumns(COLS, shown).map((c) => c.key), ["name", "stage", "source", "owner"]);
  assert.deepEqual(toggleColumn(COLS, shown, "name"), shown, "the name column stays");
  const fewer = toggleColumn(COLS, shown, "stage");
  assert.deepEqual(visibleColumns(COLS, fewer).map((c) => c.key), ["name", "source", "owner"]);
});

test("saved preferences survive a reload, and storage that fails or holds junk never breaks the page", () => {
  const mem = new Map();
  const store = { getItem: (k) => mem.get(k) ?? null, setItem: (k, v) => mem.set(k, v) };
  savePrefs(store, "biz1:leads", { columns: ["name", "owner"], views: [{ name: "Mine", filter: "mine" }] });
  assert.deepEqual(loadPrefs(store, "biz1:leads"), { columns: ["name", "owner"], views: [{ name: "Mine", filter: "mine" }] });
  assert.deepEqual(loadPrefs(store, "biz2:leads"), { columns: null, views: [] }, "each business keeps its own");
  mem.set("zv-table:biz1:junk", "{not json");
  assert.deepEqual(loadPrefs(store, "biz1:junk"), { columns: null, views: [] });
  const broken = { getItem: () => { throw new Error("blocked"); }, setItem: () => { throw new Error("blocked"); } };
  assert.deepEqual(loadPrefs(broken, "x"), { columns: null, views: [] });
  assert.doesNotThrow(() => savePrefs(broken, "x", { columns: [], views: [] }));
});

test("selection: rows, select all on this page, and the header's mixed state", () => {
  const ids = ["a", "b", "c"];
  let sel = new Set();
  assert.equal(selectionState(sel, ids), "none");
  sel = toggleRow(sel, "a");
  assert.equal(selectionState(sel, ids), "some");
  sel = toggleAll(sel, ids);
  assert.equal(selectionState(sel, ids), "all");
  sel = toggleAll(sel, ids);
  assert.equal(selectionState(sel, ids), "none");
});

test("a bulk result says exactly what happened, never more", () => {
  assert.equal(bulkSummary("Owner changed", 4, 4, 0), "Owner changed for 4 leads.");
  assert.equal(bulkSummary("Owner changed", 4, 3, 1), "Owner changed for 3 of 4 leads. 1 couldn't be changed; try again.");
  assert.equal(bulkSummary("Stage changed", 1, 1, 0), "Stage changed for 1 lead.");
  assert.equal(bulkSummary("Stage changed", 2, 0, 2), "Nothing changed. 2 couldn't be changed; try again.");
});

test("a bulk change says how many already had the value, and never counts them as changed", () => {
  assert.equal(withUnchanged("Owner changed for 2 leads.", 0, "already had that owner"), "Owner changed for 2 leads.");
  assert.equal(withUnchanged("Owner changed for 2 leads.", 1, "already had that owner"), "Owner changed for 2 leads. 1 already had that owner.");
  assert.equal(withUnchanged(null, 3, "already had that owner"), "Nothing to change. 3 already had that owner.");
});
