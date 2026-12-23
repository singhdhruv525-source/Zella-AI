// The admin header's breadcrumb (owner, 21 Dec 2026): a page under Businesses' sub items reads
// "Platform / Businesses / Signups", and one signup "Platform / Businesses / Signups / <name>". The phone status picker
// on Signups is hidden as a whole on wider screens (its arrow was showing on its own).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as sections from "../src/navigation/adminSections.js";

const dash = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
const list = readFileSync(new URL("../src/admin/signups/SignupsPage.jsx", import.meta.url), "utf8");

test("a sub page of Businesses names Businesses in the breadcrumb", () => {
  assert.equal(typeof sections.crumbsOf, "function");
  assert.deepEqual(sections.crumbsOf("Signups"), ["Businesses", "Signups"]);
  assert.deepEqual(sections.crumbsOf("Signups", { title: "Signups", item: "Bright Smile" }), ["Businesses", "Signups", "Bright Smile"]);
  assert.deepEqual(sections.crumbsOf("Verification"), ["Businesses", "Verification"]);
  assert.deepEqual(sections.crumbsOf("Businesses", { title: "Businesses" }), ["Businesses"], "All businesses itself: no repeat");
  assert.deepEqual(sections.crumbsOf("Support"), ["Support"], "other sections keep one crumb");
  assert.deepEqual(sections.crumbsOf("Help assistant"), ["Help assistant"]);
});

test("the dashboard draws the breadcrumb from crumbsOf, and one signup reports its name", () => {
  assert.match(dash, /crumbsOf\(/);
  assert.match(dash, /onCrumb=/);
  assert.match(list, /onCrumb/);
});

test("the phone status picker is hidden as a whole on wider screens", () => {
  assert.doesNotMatch(list, /<NativeSelect[^>]*className="tw:md:hidden"/);
  assert.match(list, /<div className="tw:md:hidden"[^>]*>\s*<NativeSelect/);
});
