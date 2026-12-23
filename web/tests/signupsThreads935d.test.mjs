// CodeAnt on PR 935 at 3a400363c (thread 5006758393): switching the status tab or the page must never show the
// previous tab's or page's rows under the new heading. An answer is shown only for the tab, search and page it was
// asked for; until the new one arrives the list shows the skeleton, a failure shows the error with Try again, and the
// "Showing x to y" range comes from the answer's own page, never from the page just asked for.
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/signupsThreads935d.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { answerFor, pageRange } from "../src/admin/signups/signupsList.js";

const PAGE = readFileSync(new URL("../src/admin/signups/SignupsPage.jsx", import.meta.url), "utf8");

const ROWS = (n) => Array.from({ length: n }, (_, i) => ({ id: `s${i}` }));

test("5006758393: an answer counts only for the tab, search and page it was asked for", () => {
  const old = { rows: ROWS(3), counts: { all: 3 }, asked: { status: "review", query: "", offset: 0 } };
  assert.equal(answerFor(old, { status: "review", query: "", offset: 0 }), old);
  assert.equal(answerFor(old, { status: "draft", query: "", offset: 0 }), null, "another tab");
  assert.equal(answerFor(old, { status: "review", query: "acme", offset: 0 }), null, "another search");
  assert.equal(answerFor(old, { status: "review", query: "", offset: 25 }), null, "another page");
  assert.equal(answerFor(null, { status: "review", query: "", offset: 0 }), null);
});

test("5006758393: the range comes from the answer's own page", () => {
  assert.deepEqual(pageRange({ rows: ROWS(25), asked: { offset: 25 } }), { first: 26, last: 50 });
  assert.deepEqual(pageRange({ rows: [], asked: { offset: 0 } }), { first: 0, last: 0 });
  assert.deepEqual(pageRange(null), { first: 0, last: 0 });
});

test("5006758393: the list renders only the current answer and records what each answer was asked for", () => {
  // every answer remembers what it was asked for
  assert.match(PAGE, /asked: \{ status, query, offset \}/);
  // the screen reads the rows, counts and range only from the answer for the current tab, search and page
  assert.match(PAGE, /const shown = answerFor\(answer, \{ status, query, offset \}\)/);
  assert.match(PAGE, /pageRange\(shown\)/);
  assert.doesNotMatch(PAGE, /const rows = answer\?\.rows/);
  assert.doesNotMatch(PAGE, /offset \+ rows\.length/);
  // no current answer: the skeleton while loading, the error (with Try again) when it failed
  assert.match(PAGE, /loading && !shown \?/);
  assert.match(PAGE, /error && !shown \?/);
});
