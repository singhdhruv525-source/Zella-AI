// The price list (Plans area, "Price list" view) and the plan tiers: the pure rules in src/admin/priceList.js,
// src/lib/tiers.js and src/lib/money.js. They read pricing_catalog (docs/admin/PRICING_BUILD.md section 7); the fixture
// is generated from sql/zella_pricing_v11.sql. Money only from integer minor units (BIL-7, DB-11); a limit the
// documents don't state is "Not stated", never 0; a limit the system doesn't enforce yet says so (UX-1).
//   cd web && node --test tests/priceList.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { priceCatalog } from "./fixtures/priceCatalog.mjs";
import { TIERS, tierLabel } from "../src/lib/tiers.js";
import { amountText, rateText } from "../src/lib/money.js";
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

test("money objects and rates below a cent are exact: amount_minor, and amount_millicents (thousandths of a cent)", () => {
  assert.equal(amountText({ amount_minor: 109900, currency: "USD" }), "$1,099.00");
  assert.equal(amountText(null), "Not set");
  assert.equal(rateText({ amount_millicents: 300, currency: "USD" }), "$0.003");
  assert.equal(rateText({ amount_millicents: 40000, currency: "USD" }), "$0.40");
  assert.equal(rateText({ amount_millicents: 5000, currency: "USD" }), "$0.05");
  assert.equal(rateText({ amount_millicents: 1500, currency: "USD" }), "$0.015");
  assert.equal(rateText({ amount_millicents: 1, currency: "USD" }), "$0.00001");
  assert.equal(rateText({ amount_millicents: 12.5, currency: "USD" }), "Not set");
  assert.equal(rateText({ amount_millicents: 300, currency: "xx" }), "Not set");
  assert.equal(rateText({}), "Not set");
  assert.equal(rateText(null), "Not set");
});

test("readPriceList: unavailable is null, a malformed answer is an error, never an empty list", () => {
  assert.equal(readPriceList({ available: false }), null);
  assert.throws(() => readPriceList(null), /Price list didn't load/);
  assert.throws(() => readPriceList({ available: true, plans: "x" }), /Price list didn't load/);
  assert.throws(() => readPriceList({ available: true, plans: [{}], addons: [], automations: [] }), /Price list didn't load/);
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
  assert.equal(cards[0].price, "$239.00");
  const custom = cards[3];
  assert.equal(custom.custom, true);
  assert.equal(custom.note, "Priced per business");
  assert.equal(custom.price, "From $2,499.00");
  assert.equal(custom.yearly, "Quoted per business");
  assert.equal(custom.setup, "From $1,999.00 setup fee, once");
  assert.deepEqual(custom.included[0], ["Minutes", "4,000 a month"]);
  assert.equal(custom.eligibility, "For 10 or more users and 4 or more locations or 3,000 or more minutes a month.");
  assert.equal(cards[0].eligibility, "");
});

test("limits: per plan in words; missing is Not stated (Custom: Set in the contract), never 0; unenforced says Not built yet", () => {
  const rows = limitRows(catalog());
  const by = Object.fromEntries(rows.map((r) => [r.label, r]));
  assert.deepEqual(by.Users.cells.map((c) => c.text), ["2", "5", "Unlimited", "Unlimited"]);
  assert.equal(by.Users.notBuilt, false);
  assert.deepEqual(by["Custom fields"].cells.map((c) => [c.text, c.muted]), [["None", false], ["20", false], ["Unlimited", false], ["Set in the contract", true]]);
  assert.deepEqual(by["Texts sent a day"].cells.map((c) => c.text), ["100", "300", "750", "Set in the contract"]);
  assert.equal(by["Texts sent a day"].notBuilt, true);
  assert.equal(by["Texts sent a day"].status, NOT_BUILT);
  assert.equal(by["Calls at the same time"].notBuilt, true);
  assert.equal(by["Phone numbers included"].notBuilt, false);
  assert.deepEqual(by["Default spend cap"].cells.map((c) => c.text), ["$100.00 a month", "$300.00 a month", "$600.00 a month", "Set in the contract"]);
  assert.deepEqual(by["Recordings kept"].cells.map((c) => c.text), ["Not stated", "30 days", "90 days", "365 days"]);
  assert.match(by["Recordings kept"].note, /Recording stays off until counsel reviews/);
  assert.deepEqual(by.Activation.cells.map((c) => c.text), ["3 business days", "5 business days", "7 business days", "10 to 15 business days"]);
  assert.deepEqual(by["Minute packs a month"].cells.map((c) => c.text), ["Up to 2", "Unlimited", "Unlimited", "Set in the contract"]);
  // the cards' usage and Custom's eligibility aren't repeated as rows
  assert.ok(!rows.some((r) => /^(minutes|texts|emails)$|eligibility/.test(r.key)));
  // a key this page doesn't know yet still shows, in words
  const more = limitRows(readPriceList({ ...structuredClone(priceCatalog), plans: priceCatalog.plans.map((p) => ({ ...p, limits: p.tier === "core" ? { brand_new_thing: 3 } : {} })) }));
  assert.equal(more[0].label, "Brand new thing");
  assert.deepEqual(more[0].cells.map((c) => c.text), ["3", "Not stated", "Not stated", "Set in the contract"]);
});

test("add ons grouped: automation, service, usage packs and overage; each per plan a price, Included or Not available", () => {
  const groups = addonGroups(catalog());
  assert.deepEqual(groups.map((g) => [g.key, g.title, g.rows.length]), [["automation", "Automation add ons", 6], ["service", "Service add ons", 22], ["pack", "Usage packs", 12], ["overage", "Overage", 3]]);
  const row = (g, code) => groups.find((x) => x.key === g).rows.find((r) => r.key === code);
  assert.deepEqual(row("automation", "follow_up_plus_pack").cells.map((c) => c.text), ["$19.00 a month", "Included", "Included", "Included"]);
  assert.deepEqual(row("automation", "extra_custom_workflow").cells.map((c) => [c.text, c.muted]),
    [["Not available", true], ["Not available", true], ["$49.00 a month", false], ["Priced in the contract", true]]);
  assert.deepEqual(row("service", "extra_phone_number").cells.map((c) => c.text), ["$15.00 a month, up to 2", "$15.00 a month, up to 5", "$15.00 a month, up to 10", "$15.00 a month"]);
  assert.equal(row("service", "number_porting").cells[0].text, "Free");
  assert.equal(row("service", "extra_crm_contacts").name, "Extra CRM contacts (10,000 a unit)");
  assert.equal(row("pack", "minutes_100").cells[0].text, "$30.00 a pack");
  assert.equal(row("pack", "minutes_100").name, "100 minutes, lasts 90 days");
  assert.deepEqual(groups[3].rows.map((r) => [r.name, ...r.cells.map((c) => c.text)]), [
    ["Extra minute", "$0.40 a minute", "$0.40 a minute", "$0.40 a minute", "$0.30 a minute"],
    ["Extra text", "$0.05 a text", "$0.05 a text", "$0.05 a text", "Priced in the contract"],
    ["Extra email", "$0.003 an email", "$0.003 an email", "$0.003 an email", "Priced in the contract"]]);
  // an own industry add on reads in words
  const own = addonGroups(readPriceList({ ...structuredClone(priceCatalog), addons: [{ code: "x", kind: "automation", name: "X", billing: "monthly",
    plans: { core: { availability: "if_own_industry", price: { amount_minor: 1900, currency: "USD" }, max_quantity: null } } }] }));
  assert.equal(own[0].rows[0].cells[0].text, "Included for its own industry, else $19.00 a month");
  assert.equal(own[0].rows[0].cells[1].text, "Not set");
});

test("automations: 44 by pack, with per plan inclusion; AI call back says it stays off for now", () => {
  const { total, packs } = automationPacks(catalog());
  assert.equal(total, 44);
  assert.deepEqual(packs.map((p) => [p.name, p.automations.length]), [["Essentials", 9], ["Follow-up Plus", 6], ["Win-back and recall", 7], ["Membership and package", 6],
    ["Industry pack: Events", 5], ["Industry pack: Restaurants and walk-ins", 5], ["Industry pack: Education and tours", 5], ["AI call-back", 1]]);
  const words = (p) => p.cells.map((c) => c.text);
  assert.deepEqual(words(packs[0]), ["Included", "Included", "Included", "Included"]);
  assert.deepEqual(words(packs[1]), ["With the pack", "Included", "Included", "Included"]);
  assert.deepEqual(words(packs[4]), ["Own industry only", "Own industry only", "Included", "Included"]);
  assert.deepEqual(words(packs[7]), ["Not available", "Not available", "Included", "Included"]);
  assert.match(packs[7].note, /off until counsel approves/);
  assert.equal(packs[0].note, "");
});

test("the price list never shows internal costs, margins or vendor rates, and reads pricing_catalog", () => {
  const s = src("admin/priceList.js") + src("admin/PriceList.jsx");
  assert.doesNotMatch(s, /margin|cost_|vendor|profit/i);
  assert.match(src("admin/PriceList.jsx"), /"pricing_catalog"/);
  assert.match(src("admin/PriceList.jsx"), /isUnknownAction/);
});
