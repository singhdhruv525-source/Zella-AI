// The pure part of the Zella Voice data table (web/src/components/zv/paging.js): page count, the window of page
// numbers shown, and the sort cycle ascending, descending, none.
import test from "node:test";
import assert from "node:assert/strict";
import { pageCount, pageWindow, nextSort } from "../src/components/zv/paging.js";

test("pageCount", () => {
  assert.equal(pageCount(0, 25), 0);
  assert.equal(pageCount(51, 25), 3);
  assert.equal(pageCount(50, 25), 2);
  assert.equal(pageCount(1, 25), 1);
  assert.equal(pageCount(10, 0), 0, "a zero page size never divides by zero");
});

test("pageWindow", () => {
  assert.deepEqual(pageWindow(1, 3), [1, 2, 3]);
  assert.deepEqual(pageWindow(10, 20), [8, 9, 10, 11, 12]);
  assert.deepEqual(pageWindow(1, 20), [1, 2, 3, 4, 5]);
  assert.deepEqual(pageWindow(20, 20), [16, 17, 18, 19, 20]);
  assert.deepEqual(pageWindow(1, 0), []);
  assert.deepEqual(pageWindow(99, 3), [1, 2, 3], "a page past the end is clamped");
});

test("nextSort cycles ascending, descending, none", () => {
  const a = nextSort(null, "name");
  assert.deepEqual(a, { column: "name", dir: "asc" });
  const d = nextSort(a, "name");
  assert.deepEqual(d, { column: "name", dir: "desc" });
  assert.equal(nextSort(d, "name"), null);
  assert.deepEqual(nextSort(d, "date"), { column: "date", dir: "asc" }, "another column starts ascending");
});
