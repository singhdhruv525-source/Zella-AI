// The price list (Plans area, "Price list" tab) and the plan tiers: the pure rules in src/admin/priceList.js,
// src/lib/tiers.js and src/lib/money.js. They read pricing_catalog (docs/admin/PRICING_BUILD.md section 7); the fixture
// is generated from sql/zella_pricing_v11.sql. The layout and words follow the UX and content brief and the dashboard
// review of 2 Dec 2026: plan chips, a rail of sections, one plan as a label and value list, All plans as one table per
// section. Money only from integer minor units (BIL-7, DB-11); a limit the documents don't state is "Not stated",
// never 0; a limit the system doesn't enforce yet keeps its value and says "Not built yet" (UX-1, UX-14).
//   cd web && node --test tests/priceList.test.mjs
import { tabFrom } from "../src/admin/plansKit/plansKit.js";
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { priceCatalog } from "./fixtures/priceCatalog.mjs";
import { TIERS, tierLabel } from "../src/lib/tiers.js";
import { amountText, rateText } from "../src/lib/money.js";
import {
  ALL, PRICE_RAIL, SECTION_KEYS, allPlans, planChips, planFacts, planIdentity, railHints, readPriceList, sectionFromHash, sectionHead,
} from "../src/admin/priceList.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const catalog = () => readPriceList(structuredClone(priceCatalog));
const facts = (tier, section) => Object.fromEntries(planFacts(catalog(), tier, section).map((r) => [r.label, r]));
const values = (tier, section) => Object.fromEntries(planFacts(catalog(), tier, section).map((r) => [r.label, r.value]));

test("tiers: Core, Nova, Apex and Custom, in that order; Base and Pro are gone", () => {
  assert.deepEqual(TIERS.map(([k, l]) => [k, l]), [["core", "Core"], ["nova", "Nova"], ["apex", "Apex"], ["custom", "Custom"]]);
  assert.equal(tierLabel("apex"), "Apex");
  assert.equal(tierLabel(""), "");
  assert.ok(!TIERS.some(([k]) => k === "base" || k === "pro"));
});

test("every tier list in the app reads the one list (ARC-7), and none offers Base or Pro", () => {
  for (const f of ["admin/plans.js", "businessList.js", "businessPlans.js", "PlanStep.jsx", "settings/BillingPanels.jsx", "onboarding/steps.js"]) {
    assert.doesNotMatch(src(f), /\[\s*"(base|pro)"\s*,\s*"(Base|Pro)"\s*\]|\b(base|pro):\s*"(Base|Pro)"|=== "pro" \? "Pro"/, f);
  }
  assert.match(src("plan/planModel.js"), /TIERS/);
});

test("money objects, whole dollars without cents on the price list, and rates below a cent exactly", () => {
  assert.equal(amountText({ amount_minor: 109900, currency: "USD" }), "$1,099.00");
  assert.equal(amountText({ amount_minor: 109900, currency: "USD" }, { whole: true }), "$1,099");
  assert.equal(amountText({ amount_minor: 1950, currency: "USD" }, { whole: true }), "$19.50");
  assert.equal(amountText(null), "Not set");
  assert.equal(rateText({ amount_millicents: 300, currency: "USD" }), "$0.003");
  assert.equal(rateText({ amount_millicents: 40000, currency: "USD" }), "$0.40");
  assert.equal(rateText({ amount_millicents: 1, currency: "USD" }), "$0.00001");
  assert.equal(rateText({ amount_millicents: 12.5, currency: "USD" }), "Not set");
  assert.equal(rateText({ amount_millicents: 300, currency: "xx" }), "Not set");
  assert.equal(rateText(null), "Not set");
});

test("readPriceList: unavailable is null, a malformed answer is an error, never an empty list", () => {
  assert.equal(readPriceList({ available: false }), null);
  assert.throws(() => readPriceList(null), /Price list didn't load/);
  assert.throws(() => readPriceList({ available: true, plans: "x" }), /Price list didn't load/);
  assert.throws(() => readPriceList({ available: true, plans: [{}], addons: [], automations: [] }), /Price list didn't load/);
  assert.equal(catalog().plans.length, 4);
  assert.equal(catalog().catalog_version, "v11");
});

test("plan chips: each plan with its monthly price, then All plans", () => {
  const chips = planChips(catalog());
  assert.deepEqual(chips.map((c) => [c.key, c.name, c.price]), [["core", "Core", "$239"], ["nova", "Nova", "$499"], ["apex", "Apex", "$1,099"], ["custom", "Custom", "from $2,499"], [ALL, "All plans", ""]]);
  assert.equal(chips[0].aria, "Core, $239 a month");
  assert.equal(chips[3].aria, "Custom, from $2,499 a month");
});

test("the rail: Plan, Add ons, Usage and Automations groups; a section can be linked by #hash", () => {
  assert.deepEqual(PRICE_RAIL.map((g) => [g.label, g.sections.map(([, l]) => l)]), [
    ["Plan", ["Summary", "Limits"]], ["Add ons", ["Automation add ons", "Service add ons"]], ["Usage", ["Usage packs", "Overage"]], ["Automations", ["Automation packs"]]]);
  assert.deepEqual(SECTION_KEYS, ["summary", "limits", "automation_addons", "service_addons", "packs", "overage", "automation_packs"]);
  const hints = railHints(catalog(), "core");
  assert.deepEqual(hints, { limits: "11 not built yet", automation_addons: "6", service_addons: "22", packs: "12", overage: "3", automation_packs: "8" });
  assert.equal(sectionFromHash("#limits"), "limits");
  assert.equal(sectionFromHash("#nothing"), "summary");
  assert.equal(sectionFromHash(""), "summary");
  // a link to a price list section opens the Price list tab, at that section (the Plans and offers page reads it)
  assert.equal(tabFrom("/plans", "#limits"), "price");
  assert.equal(tabFrom("/plans", "#nothing"), "overview");
  assert.match(src("admin/plansKit/PlansTabs.jsx"), /useState\(\(\) => sectionFromHash\(window\.location\.hash\)\)/);
});

test("identity: the plan's price lines; Custom's who it's for; All plans says what it is", () => {
  assert.deepEqual(planIdentity(catalog(), "core"), { name: "Core", lines: ["$239 a month", "$2,390 a year", "Setup fee $199, once", "Activation in 3 business days"] });
  assert.deepEqual(planIdentity(catalog(), "custom").lines, ["From $2,499 a month", "Yearly quoted per business", "Setup fee from $1,999, once",
    "For businesses with 10 or more users and 4 or more locations or 3,000 or more minutes a month"]);
  assert.deepEqual(planIdentity(catalog(), ALL), { name: "All plans", lines: ["Core, Nova, Apex and Custom side by side."] });
});

test("section titles and notes, one plan and All plans", () => {
  assert.deepEqual(sectionHead(catalog(), "core", "summary"), { title: "Summary", note: "Core at a glance." });
  assert.equal(sectionHead(catalog(), "nova", "limits").note, "What Nova includes. A limit marked Not built yet is on the price list, but Zella Voice doesn't enforce it yet.");
  assert.equal(sectionHead(catalog(), ALL, "limits").note, "Every plan's limits side by side. A limit marked Not built yet isn't enforced yet.");
  assert.equal(sectionHead(catalog(), "core", "packs").note, "Packs last 90 days. They're used after the plan's own minutes, texts and emails run out.");
  assert.equal(sectionHead(catalog(), "core", "automation_packs").note, "44 automations in 8 packs.");
  assert.equal(sectionHead(catalog(), "core", "service_addons").note, "Extra features Core can add. Add ons have no setup fee.");
});

test("summary of one plan: prices, usage, overage, activation and automations", () => {
  assert.deepEqual(values("core", "summary"), {
    Monthly: "$239 a month", Yearly: "$2,390 a year", "Setup fee": "$199, once", Minutes: "200 a month", Texts: "400 a month", Emails: "1,000 a month",
    "Extra minute": "$0.40", "Extra text": "$0.05", "Extra email": "$0.003", Activation: "3 business days", Automations: "9 included, 3 packs to add" });
  const custom = values("custom", "summary");
  assert.equal(custom.Monthly, "From $2,499 a month");
  assert.equal(custom.Yearly, "Quoted per business");
  assert.equal(custom["Setup fee"], "From $1,999, once");
  assert.equal(custom["Extra text"], "Priced in the contract");
  assert.equal(custom.Activation, "10 to 15 business days");
  assert.equal(values("apex", "summary").Automations, "44 included");
});

test("limits of one plan: Not built yet keeps its value at full ink; only Not stated is grey; Core recordings by add on", () => {
  const core = facts("core", "limits");
  assert.equal(core["Calls at the same time"].value, "2");
  assert.equal(core["Calls at the same time"].notBuilt, true);
  assert.equal(core["Calls at the same time"].muted, false);
  assert.equal(core.Users.notBuilt, false);
  assert.equal(core["Custom fields"].value, "None");
  assert.equal(core["Texts a day"].value, "100");
  assert.equal(core["Automation runs a month"].value, "1,000");
  assert.equal(core["Longest call"].value, "10 minutes");
  assert.equal(core["Knowledge size"].value, "5,000 words");
  assert.equal(core["Default spend cap"].value, "$100 a month");
  assert.equal(core["Recordings kept"].value, "With the Call recordings add on");
  assert.equal(core["Recordings kept"].muted, false);
  assert.match(core["Recordings kept"].note, /Recording stays off until counsel reviews consent and disclosures\./);
  // owner decisions P7 as corrected (minutes only, on monthly and yearly plans, whatever rollover_applies_to says) and P8
  assert.equal(core.Rollover.value, "Up to 20% of unused minutes carries into the next month");
  const monthly = readPriceList({ ...structuredClone(priceCatalog), plans: priceCatalog.plans.map((p) => ({ ...p, rollover_applies_to: "monthly" })) });
  assert.equal(planFacts(monthly, "core", "limits").find((r) => r.key === "rollover_percent").value, "Up to 20% of unused minutes carries into the next month");
  assert.equal(core.Rollover.note, "");
  assert.equal(core["Default spend cap"].note, "Each business can change its own.");
  assert.equal(core["Most minutes carried over"].value, "40");
  // rollover is minutes only (owner, 2 Dec 2026): texts and emails don't roll over, whatever the catalog's rows say
  assert.equal(core["Most texts carried over"].value, "Doesn't roll over");
  assert.equal(core["Most emails carried over"].value, "Doesn't roll over");
  assert.equal(core["Most emails carried over"].notBuilt, false);
  assert.equal(facts("apex", "limits")["Most minutes carried over"].value, "350");
  assert.equal(core["Minute packs a month"].value, "Up to 2");
  assert.equal(core["Most extra minutes from packs a month"].value, "Up to 500");
  assert.equal(core["Automation packs it can add"].value, "Up to 2");
  assert.equal(core.Activation.value, "3 business days");
  assert.equal(planFacts(catalog(), "core", "limits").filter((r) => r.notBuilt).length, 11);
  assert.equal(facts("custom", "limits")["Recordings kept"].value, "1 year");
  assert.equal(facts("nova", "limits")["Recordings kept"].value, "30 days");
  const custom = facts("custom", "limits");
  assert.equal(custom["Custom fields"].value, "Set in the contract");
  assert.equal(custom["Custom fields"].muted, true);
  assert.ok(!planFacts(catalog(), "core", "limits").some((r) => /^(minutes|texts|emails)$|eligibility/.test(r.key)));
  // a key this page doesn't know yet still shows, in words; a missing key is Not stated, never 0
  const more = readPriceList({ ...structuredClone(priceCatalog), plans: priceCatalog.plans.map((p) => ({ ...p, limits: p.tier === "core" ? { brand_new_thing: 3 } : {} })) });
  assert.equal(planFacts(more, "core", "limits")[0].label, "Brand new thing");
  assert.deepEqual(allPlans(more, "limits").rows[0].cells.map((c) => [c.text, c.muted]), [["3", false], ["Not stated", true], ["Not stated", true], ["Set in the contract", true]]);
});

test("add ons of one plan: included first, then priced, then not available; units in a note; Popular marked", () => {
  const rows = planFacts(catalog(), "core", "automation_addons");
  assert.deepEqual(rows.map((r) => [r.label, r.value]), [
    ["Follow-up Plus pack", "$19 a month"], ["Win-back and recall pack", "$29 a month"], ["Membership and package pack", "$19 a month"],
    ["Extra industry pack", "$19 a month"], ["Single automation", "$7 a month"], ["Extra custom workflow", "Not available"]]);
  assert.equal(rows[0].note, "6 automations");
  assert.equal(rows[0].popular, true);
  assert.equal(rows[2].popular, false);
  assert.equal(rows[0].money, true);
  assert.equal(rows.at(-1).muted, true);
  const nova = planFacts(catalog(), "nova", "automation_addons");
  assert.deepEqual(nova.map((r) => r.value), ["Included", "Included", "Included", "$19 a month", "$7 a month", "Not available"]);
  assert.equal(nova[0].included, true);
  const svc = Object.fromEntries(planFacts(catalog(), "core", "service_addons").map((r) => [r.label, r]));
  assert.equal(svc["Extra phone number"].value, "$15 a month, up to 2");
  assert.equal(svc["Keep your existing number"].value, "Free");
  assert.equal(svc["Extra CRM contacts"].note, "10,000 contacts a unit");
  assert.equal(svc["Inbound email assistant"].note, "Up to 1,000 emails a month");
  assert.equal(svc["Longer recording storage"].value, "Not available");
  assert.equal(planFacts(catalog(), "custom", "service_addons").find((r) => r.key === "call_intelligence").value, "Priced in the contract");
});

test("packs and overage of one plan", () => {
  const packs = planFacts(catalog(), "core", "packs");
  assert.equal(packs.length, 12);
  assert.deepEqual([packs[0].label, packs[0].value], ["100 minutes", "$30 a pack"]);
  assert.equal(planFacts(catalog(), "custom", "packs")[0].value, "Priced in the contract");
  assert.deepEqual(planFacts(catalog(), "core", "overage").map((r) => [r.label, r.value]), [["Extra minute", "$0.40 a minute"], ["Extra text", "$0.05 a text"], ["Extra email", "$0.003 an email"]]);
  assert.deepEqual(planFacts(catalog(), "custom", "overage").map((r) => r.value), ["$0.30 a minute", "Priced in the contract", "Priced in the contract"]);
});

test("automation packs: a pack's price is the add on's row, in the same words; own industry and AI call back in words", () => {
  const rows = planFacts(catalog(), "core", "automation_packs");
  assert.deepEqual(rows.map((r) => [r.label, r.count, r.value]), [
    ["Essentials", 9, "Included"], ["Follow-up Plus", 6, "$19 a month"], ["Win-back and recall", 7, "$29 a month"], ["Membership and package", 6, "$19 a month"],
    ["Industry pack: Events", 5, "Included for the business's own industry"], ["Industry pack: Restaurants and walk-ins", 5, "Included for the business's own industry"],
    ["Industry pack: Education and tours", 5, "Included for the business's own industry"], ["AI call-back", 1, "Not available"]]);
  // one source: the same words as the add on's own row
  const addon = planFacts(catalog(), "core", "automation_addons").find((r) => r.key === "follow_up_plus_pack");
  assert.equal(rows[1].value, addon.value);
  assert.equal(rows[1].addOn, "Follow-up Plus pack");
  assert.equal(rows[0].automations[0], "Appointment confirmation");
  assert.equal(rows.at(-1).note, "Stays off until counsel approves the consent wording.");
  assert.equal(rows[0].included, true);
});

test("All plans: one table per section; money right aligned; shared prices in one column", () => {
  const lim = allPlans(catalog(), "limits");
  assert.equal(lim.first, "Limit");
  assert.deepEqual(lim.columns.map((c) => c.name), ["Core", "Nova", "Apex", "Custom"]);
  const calls = lim.rows.find((r) => r.key === "concurrent_calls");
  assert.equal(calls.notBuilt, true);
  assert.deepEqual(calls.cells.map((c) => [c.text, c.muted]), [["2", false], ["5", false], ["10", false], ["20", false]]);
  assert.equal(allPlans(catalog(), "automation_addons").first, "Add on");
  assert.equal(allPlans(catalog(), "automation_addons").rows[0].cells[0].money, true);
  assert.equal(allPlans(catalog(), "automation_addons").rows[0].cells[1].money, false);
  // all 12 packs cost the same on Core, Nova and Apex: one column for those, Custom on its own
  const packs = allPlans(catalog(), "packs");
  assert.deepEqual(packs.columns.map((c) => c.name), ["Core, Nova and Apex", "Custom"]);
  assert.deepEqual(packs.rows[0].cells.map((c) => c.text), ["$30 a pack", "Priced in the contract"]);
  // overage differs on Custom's minute only: every column stays
  assert.deepEqual(allPlans(catalog(), "overage").columns.map((c) => c.name), ["Core, Nova and Apex", "Custom"]);
  assert.deepEqual(allPlans(catalog(), "overage").rows[2].cells.map((c) => c.text), ["$0.003 an email", "Priced in the contract"]);
  assert.equal(allPlans(catalog(), "service_addons").columns.length, 4);
  const auto = allPlans(catalog(), "automation_packs");
  assert.equal(auto.first, "Pack");
  assert.equal(auto.rows.length, 8);
  assert.deepEqual(auto.rows[1].cells.map((c) => c.text), ["$19 a month", "Included", "Included", "Included"]);
  const sum = allPlans(catalog(), "summary");
  assert.deepEqual(sum.cards.map((c) => [c.key, c.name, c.tag]), [["core", "Core", ""], ["nova", "Nova", ""], ["apex", "Apex", ""], ["custom", "Custom", "Priced per business"]]);
  assert.equal(sum.cards[2].rows.find((r) => r.label === "Monthly").value, "$1,099 a month");
});

test("the page never shows internal costs, margins or vendor rates; reads pricing_catalog; no selection tint on a card", () => {
  const page = src("admin/plansKit/PlansOffersPage.jsx"), tabs = src("admin/plansKit/PlansTabs.jsx");
  const s = src("admin/priceList.js") + page + tabs;
  assert.doesNotMatch(s, /margin|cost_|vendor|profit/i);
  assert.match(page, /maybe\("pricing_catalog"\)/);
  assert.match(src("admin/plansKit/io.js"), /isUnknownAction/);
  assert.doesNotMatch(src("PlansPage.css"), /\.pr-card\.is-custom/);
});
