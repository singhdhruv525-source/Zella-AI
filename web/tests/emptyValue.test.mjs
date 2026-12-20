// Owner decision D-317 (20 Dec 2026): an empty or not set value shows one small dash, with a spoken name; a value that
// failed to load still says so in words.
//   cd web && node --test tests/emptyValue.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { EMPTY, orDash } from "../src/lib/format.js";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");

test("EMPTY is one en dash, and orDash uses it only for a missing value", () => {
  assert.equal(EMPTY, "\u2013");
  for (const v of [null, undefined, ""]) assert.equal(orDash(v), EMPTY);
  assert.equal(orDash("Dec 20, 2026"), "Dec 20, 2026");
  assert.equal(orDash(0), 0);
  assert.equal(orDash("0"), "0");
});

test("EmptyValue draws the dash hidden from screen readers and says its label instead", () => {
  const src = read("../src/admin/adminOps.jsx");
  const fn = src.slice(src.indexOf("export function EmptyValue"), src.indexOf("export const whenText"));
  assert.match(fn, /<span aria-hidden="true">\{EMPTY\}<\/span><span className="zv-visually-hidden">\{label\}<\/span>/);
  assert.doesNotMatch(fn, /className="empty-value">\{label\}<\/span>/, "the label is no longer the visible text");
});

test("the sentence helpers keep their words; a dash is never put in a sentence", () => {
  const src = read("../src/admin/adminOps.jsx");
  assert.match(src, /export const whenText = \(v, empty = "Never"\)/);
  assert.match(src, /export const numText = \(n\) => formatCount\(n\) \|\| "Not available"/);
  assert.match(src, /export const durationText = \(s, empty = "Not available"\)/);
});

test("a stat card treats the dash like Not available (the small note size, never a 32px figure)", () => {
  const src = read("../src/admin/adminOps.jsx");
  assert.match(src, /value === "Not available" \|\| value === EMPTY \? "is-na"/);
});

test("the settings kit's Facts shows the dash for an empty fact, never None", () => {
  const src = read("../src/settings/SettingsKit.jsx");
  const facts = src.slice(src.indexOf("export function Facts"), src.indexOf("export function Facts") + 400);
  assert.match(facts, /<EmptyDash \/>/);
  assert.doesNotMatch(facts, /\? "None" :/);
  assert.match(src, /function EmptyDash\(\)[\s\S]*aria-hidden="true">\{EMPTY\}[\s\S]*zv-visually-hidden">Not set</);
});
