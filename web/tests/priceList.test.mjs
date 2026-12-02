// The price list (Plans area, "Price list" view) and the plan tiers: the pure rules in src/admin/priceList.js,
// src/lib/tiers.js and src/lib/money.js rateText. Money only from integer minor units (BIL-7, DB-11); a limit the
// system doesn't enforce yet says so (UX-1); a list that didn't load is never "none".
//   cd web && node --test tests/priceList.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { priceCatalog } from "./fixtures/priceCatalog.mjs";
import { TIERS, tierLabel } from "../src/lib/tiers.js";
import { rateText } from "../src/lib/money.js";
import { NOT_BUILT, addonGroups, automationPacks, limitRows, planCards, readPriceList } from "../src/admin/priceList.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const catalog = () => readPriceList(structuredClone(priceCatalog));

test("tiers: Core, Nova, Apex and Custom, in that order; Base and Pro are gone", () => {
  assert.deepEqual(TIERS.map(([k, l]) => [k, l]), [["core", "Core"], ["nova", "Nova"], ["apex", "Apex"], ["custom", "Custom"]]);
  assert.equal(tierLabel("apex"), "Apex");
  assert.equal(tierLabel(""), "");
  assert.ok(!TIERS.some(([k]) => k === "base" || k === "pro"));
});

test("every tier list in the app reads the one list (ARC-7), and none offers Base or Pro", () => {
  for (const f of ["admin/plans.js", "businessList.js", "businessPlans.js", "PlanStep.jsx", "settings/BillingPanels.jsx", "onboarding/steps.js"]) {
    const s = src(f);
    assert.doesNotMatch(s, /\[\s*"(base|pro)"\s*,\s*"(Base|Pro)"\s*\]|\b(base|pro):\s*"(Base|Pro)"|=== "pro" \? "Pro"/, f);
  }
  assert.match(src("PlanStep.jsx"), /TIERS/);
});

test("rates below a cent are exact, from thousandths of a cent", () => {
  assert.equal(rateText(300, "USD"), "$0.003");
  assert.equal(rateText(40000, "USD"), "$0.40");
  assert.equal(rateText(5000, "USD"), "$0.05");
  assert.equal(rateText(1500, "USD"), "$0.015");
  assert.equal(rateText(1, "USD"), "$0.00001");
  assert.equal(rateText(12.5, "USD"), "Not set");
  assert.equal(rateText(300, "xx"), "Not set");
});

test("readPriceList: unavailable is null, a malformed answer is an error, never an empty list", () => {
  assert.equal(readPriceList({ available: false }), null);
  assert.throws(() => readPriceList(null), /Price list didn't load/);
  assert.throws(() => readPriceList({ available: true, plans: "x" }), /Price list didn't load/);
  assert.equal(catalog().plans.length, 4);
});

test("plan cards: the three plans and Custom, prices from cents, setup fee, yearly price, included usage", () => {
  const cards = planCards(catalog());
  assert.deepEqual(cards.map((c) => c.name), ["Core", "Nova", "Apex", "Custom"]);
  const apex = cards[2];
  assert.equal(apex.price, "$1,099.00");
  assert.equal(apex.per, "a month");
  assert.equal(apex.yearly, "$10,990.00 a year");
  assert.equal(apex.setup, "$799.00 setup fee, once");
  assert.deepEqual(apex.included, [["Minutes", "1,750 a month"], ["Texts", "1,750 a month"], ["Emails", "5,000 a month"]]);
  const core = cards[0];
  assert.equal(core.price, "$239.00");
  assert.equal(core.setup, "$199.00 setup fee, once");
  const custom = cards[3];
  assert.equal(custom.custom, true);
  assert.equal(custom.note, "Priced per business");
  assert.equal(custom.price, "From $2,499.00");
  assert.equal(custom.yearly, "Quoted per business");
  assert.equal(custom.setup, "From $1,999.00 setup fee, once");
  assert.deepEqual(custom.included[0], ["Minutes", "From 4,000 a month"]);
});

test("limits: per plan in words; one the system doesn't enforce yet says Not built yet", () => {
  const rows = limitRows(catalog());
  const by = Object.fromEntries(rows.map((r) => [r.label, r]));
  assert.deepEqual(by.Users.cells.map((c) => c.text), ["2", "5", "Unlimited", "From 10"]);
  assert.equal(by.Users.notBuilt, false);
  assert.equal(by["Calls at the same time"].notBuilt, true);
  assert.equal(by["Calls at the same time"].status, NOT_BUILT);
  assert.deepEqual(by["Custom fields"].cells.map((c) => c.text), ["None", "20", "Unlimited", "Not set"]);
  assert.equal(by["Custom fields"].cells[3].muted, true);
  assert.deepEqual(by["Default spend cap"].cells.map((c) => c.text).slice(0, 3), ["$100.00 a month", "$300.00 a month", "$600.00 a month"]);
  assert.deepEqual(by["Recordings kept"].cells.map((c) => c.text), ["Not included", "30 days", "90 days", "365 days"]);
  // unknown limit keys still show, in words
  const more = limitRows(readPriceList({ ...structuredClone(priceCatalog), limits: [{ key: "brand_new_thing", values: { core: 1 }, enforced: true }] }));
  assert.equal(more[0].label, "Brand new thing");
  assert.equal(more[0].cells[1].text, "Not set");
});

test("add-ons grouped: automation, service, usage packs and overage; each per plan a price, Included or Not available", () => {
  const groups = addonGroups(catalog());
  assert.deepEqual(groups.map((g) => [g.key, g.title, g.rows.length]), [["automation", "Automation add ons", 6], ["service", "Service add ons", 22], ["usage_pack", "Usage packs", 12], ["overage", "Overage", 3]]);
  const fu = groups[0].rows[0];
  assert.deepEqual(fu.cells.map((c) => c.text), ["$19.00 a month", "Included", "Included", "Included"]);
  const cw = groups[0].rows.find((r) => r.key === "custom_workflow");
  assert.deepEqual(cw.cells.map((c) => [c.text, c.muted]), [["Not available", true], ["Not available", true], ["$49.00 a month", false], ["Quoted per business", true]]);
  const rec = groups[1].rows.find((r) => r.key === "recordings");
  assert.deepEqual(rec.cells.map((c) => c.text), ["$19.00 a month", "Included, 30 days", "Included, 90 days", "Included, 1 year"]);
  assert.equal(groups[1].rows.find((r) => r.key === "porting").cells[0].text, "Free");
  assert.equal(groups[2].rows[0].cells[0].text, "$30.00 a pack");
  assert.deepEqual(groups[3].rows.map((r) => r.cells[0].text), ["$0.40 a minute", "$0.05 a text", "$0.003 an email"]);
  assert.equal(groups[3].rows[0].cells[3].text, "$0.30 a minute");
});

test("automations: 44 by pack, with per plan inclusion", () => {
  const { total, packs } = automationPacks(catalog());
  assert.equal(total, 44);
  assert.deepEqual(packs.map((p) => [p.name, p.automations.length]), [["Essentials", 9], ["Follow-up Plus", 6], ["Win-back and recall", 7], ["Membership and package", 6],
    ["Industry pack: Events", 5], ["Industry pack: Restaurants and walk ins", 5], ["Industry pack: Education and tours", 5], ["AI call back", 1]]);
  const words = (p) => p.cells.map((c) => c.text);
  assert.deepEqual(words(packs[0]), ["Included", "Included", "Included", "Included"]);
  assert.deepEqual(words(packs[1]), ["With the pack", "Included", "Included", "Included"]);
  assert.deepEqual(words(packs[4]), ["Own industry only", "Own industry only", "Included", "Included"]);
  assert.deepEqual(words(packs[7]), ["Not available", "Not available", "Included", "Included"]);
});

test("the price list never shows internal costs, margins or vendor rates", () => {
  const s = src("admin/priceList.js") + src("admin/PriceList.jsx");
  assert.doesNotMatch(s, /margin|cost_|vendor|profit/i);
});
