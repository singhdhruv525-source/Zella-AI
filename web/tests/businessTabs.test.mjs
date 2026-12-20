// BIZ-30 part a: the tabs of one business's page, their addresses and keyboard moves.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DEFAULT_TAB, DETAIL_TABS, isDetailTab, tabKeyTarget } from "../src/business/tabs.js";

test("every tab has a one word slug, never the wizard's", () => {
  for (const t of DETAIL_TABS) assert.match(t.slug, /^[a-z]+$/, t.slug);
  assert.equal(isDetailTab("setup"), false);
  assert.equal(isDetailTab("people"), true);
  assert.equal(isDetailTab(undefined), false);
  assert.equal(DEFAULT_TAB, "overview");
});

test("arrow keys wrap, Home and End jump, other keys do nothing", () => {
  assert.equal(tabKeyTarget("ArrowRight", 7, 8), 0);
  assert.equal(tabKeyTarget("ArrowLeft", 0, 8), 7);
  assert.equal(tabKeyTarget("Home", 5, 8), 0);
  assert.equal(tabKeyTarget("End", 1, 8), 7);
  assert.equal(tabKeyTarget("Enter", 1, 8), null);
});

test("the address keeps the tab: /businesses/<id>/<tab>, setup still opens the wizard", () => {
  const dash = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
  assert.match(dash, /third !== "setup"/);
  assert.match(dash, /route\.detailTab = detailTabOf\(third\);/);
  // the old Support tab address opens Activity and support, and the address is corrected (owner, 20 Dec 2026)
  assert.match(dash, /legacyTarget\(path\) \?\? movedTabPath\(path\)/);
  assert.match(dash, /third === "setup"\) route\.wizard/);
  const page = readFileSync(new URL("../src/BusinessDetails.jsx", import.meta.url), "utf8");
  for (const attr of ['role="tabpanel"', "aria-labelledby", "id={`bd-panel-${t.slug}`}", "onSelect={(slug) => setTab(slug)}"]) assert.ok(page.includes(attr), attr);
  // the tabs themselves are the header card's (owner-approved kit mock-up, 13 Dec 2026): one tab stop, each tab
  // controlling its panel
  const shell = readFileSync(new URL("../src/business/BusinessHeader.jsx", import.meta.url), "utf8");
  for (const attr of ['role="tablist"', 'role="tab"', "aria-controls={`bd-panel-${t.slug}`}", "tabIndex={on ? 0 : -1}", "id={`bd-tab-${t.slug}`}"]) assert.ok(shell.includes(attr), attr);
});

test("an old tab address opens the tab that has it now: Support is in Activity and support (owner, 20 Dec 2026)", async () => {
  const { detailTabOf, movedTabPath, isDetailTab } = await import("../src/business/tabs.js");
  const id = "0b2f6a4e-1c3d-4e5f-8a9b-0c1d2e3f4a5b";
  assert.equal(isDetailTab("support"), false);
  assert.equal(detailTabOf("support"), "activity");
  assert.equal(detailTabOf("billing"), "billing");
  assert.equal(detailTabOf("nonsense"), "overview");
  assert.equal(detailTabOf(undefined), "overview");
  assert.equal(detailTabOf("constructor"), "overview");
  assert.equal(movedTabPath(`/businesses/${id}/support`), `/businesses/${id}/activity`);
  assert.equal(movedTabPath(`/businesses/${id}/support/`), `/businesses/${id}/activity`);
  assert.equal(movedTabPath(`/businesses/${id}/billing`), null);
  assert.equal(movedTabPath(`/businesses/${id}/setup/plan`), null);
  assert.equal(movedTabPath("/support"), null);
});
