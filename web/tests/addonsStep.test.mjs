// The setup wizard's Add ons step and the business page's Add ons card (owner decision O7; contract
// docs/admin/ADDONS_BACKEND.md section 4). Only what the plan allows, with the price list's prices and quantity limits;
// the live total is the server's draft quote (business_addons_quote); the discount applies to the plan fee only. Pure
// rules in src/wizard/addonsRules.js.
//   cd web && node --test tests/addonsStep.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { priceCatalog } from "./fixtures/priceCatalog.mjs";
import { addonGroups, addonRefusal, changeLines, quoteView, saveText, selectionList, stepLimit } from "../src/wizard/addonsRules.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const item = (groups, code) => groups.flatMap((g) => g.items).find((i) => i.code === code);

test("only what the plan allows can be added; the rest says why, in words", () => {
  const g = addonGroups(priceCatalog, "nova");
  assert.deepEqual(g.map((x) => x.key), ["popular", "service", "automation", "packs"]);
  assert.equal(item(g, "follow_up_plus_pack").state, "Included in Nova");
  assert.equal(item(g, "follow_up_plus_pack").pickable, false);
  assert.equal(item(g, "custom_integration").state, "Not available on Nova");
  assert.equal(item(g, "extra_location").state, "Not offered yet");
  assert.equal(item(g, "extra_location").pickable, false);
  const num = item(g, "extra_phone_number");
  assert.equal(num.pickable, true);
  assert.equal(num.price, "$15 a month each");
  assert.equal(num.max, 5);
  assert.equal(item(g, "number_porting").price, "Free");
  assert.equal(item(g, "minutes_250").price, "$70 once");
  assert.equal(g[3].note, "Paid once, not monthly. Each pack lasts 90 days and never carries over.");
  const custom = addonGroups(priceCatalog, "custom");
  assert.equal(item(custom, "call_intelligence").state, "Priced in the contract");
});

test("quantities stop at the plan's limits: per add on, Core's automation cap and minute packs", () => {
  assert.equal(stepLimit(priceCatalog, "nova", {}, "extra_phone_number"), 5);
  assert.equal(stepLimit(priceCatalog, "nova", { extra_phone_number: 5 }, "extra_phone_number", 1), 0);
  // Core: 2 packs or 4 single automations, a pack uses half of it
  assert.equal(stepLimit(priceCatalog, "core", { follow_up_plus_pack: 1 }, "single_automation", 1), 2);
  assert.equal(stepLimit(priceCatalog, "core", { follow_up_plus_pack: 1, win_back_recall_pack: 1 }, "single_automation", 1), 0);
  assert.equal(stepLimit(priceCatalog, "core", { single_automation: 2 }, "follow_up_plus_pack", 1), 1);
  // Core: up to 2 minute packs and 500 minutes from packs
  assert.equal(stepLimit(priceCatalog, "core", { minutes_250: 1 }, "minutes_250", 1), 1);
  assert.equal(stepLimit(priceCatalog, "core", { minutes_250: 2 }, "minutes_100", 1), 0);
  assert.equal(stepLimit(priceCatalog, "nova", { minutes_1000: 1 }, "minutes_500", 1), 1);
  assert.equal(stepLimit(priceCatalog, "nova", { minutes_1000: 1, minutes_500: 1 }, "minutes_100", 1), 0);
});

test("the selection sent is every add on with a quantity, nothing else", () => {
  assert.deepEqual(selectionList({ extra_user: 2, call_intelligence: 1, minutes_250: 0 }), [{ code: "call_intelligence", quantity: 1 }, { code: "extra_user", quantity: 2 }]);
});

const quote = (o = {}) => ({ available: true, charging: "not_charged", currency: "USD",
  plan: { tier: "nova", name: "Nova", billing_interval: "monthly" },
  plan_fee: { list_minor: 49900, discount_minor: 4990, amount_minor: 44910, currency: "USD", interval: "monthly" },
  discount: { percent_bp: 1000, status: "applies" }, setup_fee: { amount_minor: 34900, currency: "USD" },
  monthly_addons: [{ code: "extra_phone_number", name: "Extra phone number", quantity: 2, amount: { amount_minor: 3000, currency: "USD" }, warning: null },
    { code: "call_intelligence", name: "Call intelligence", quantity: 1, amount: { amount_minor: 2500, currency: "USD" }, warning: null }],
  one_off_packs: [{ code: "minutes_250", name: "250 minutes", quantity: 1, amount: { amount_minor: 7000, currency: "USD" } }],
  totals: { currency: "USD", complete: true,
    monthly: { plan_fee_minor: 49900, addons_minor: 5500, before_discount_minor: 55400, discount_minor: 4990, after_discount_minor: 50410 },
    first_month: { plan_fee_minor: 49900, addons_minor: 5500, packs_minor: 7000, setup_fee_minor: 34900, before_discount_minor: 97300, discount_minor: 4990, after_discount_minor: 92310 } }, ...o });

test("the live total is the server's quote: monthly before and after the discount, the first month, never charged", () => {
  const v = quoteView(quote());
  assert.equal(v.monthly, "$504.10");
  assert.equal(v.first, "$923.10");
  assert.deepEqual(v.monthlyLines, [["Nova plan fee", "$499.00"], ["Discount on the plan fee, 10%", "-$49.90"], ["Extra phone number x 2", "$30.00"],
    ["Call intelligence", "$25.00"], ["Before the discount", "$554.00"], ["After the discount", "$504.10"]]);
  assert.deepEqual(v.firstLines, [["First month's fees", "$504.10"], ["Setup fee, once, never discounted", "$349.00"], ["250 minutes, once", "$70.00"]]);
  assert.equal(v.charging, "Not charged: payments are off.");
  assert.equal(v.waiting, "");
});

test("a discount above 10% shows both totals and says the lower one waits; an incomplete total is never final", () => {
  const v = quoteView(quote({ discount: { percent_bp: 1500, status: "waiting_for_approval" } }));
  assert.equal(v.waiting, "The 15% discount waits for approval. Until then the total is $554.00 a month.");
  const w = quoteView(quote({ totals: { ...quote().totals, complete: false } }));
  assert.equal(w.monthly, "Not final");
  assert.match(w.incomplete, /isn't priced on this plan/);
});

test("saves and refusals in words, naming the add on when a rule named one", () => {
  assert.equal(saveText({ result: "saved" }), "Add ons saved.");
  assert.equal(saveText({ result: "unchanged" }), "No changes to save.");
  assert.equal(saveText({ result: "duplicate" }), "Add ons saved.");
  const names = { extra_user: "Extra user" };
  assert.equal(addonRefusal({ status: 409, code: "QUANTITY_LIMIT", addon: "extra_user", message: "x" }, names), "Extra user: more than this plan allows. Nothing was changed.");
  assert.equal(addonRefusal({ status: 409, code: "AUTOMATION_LIMIT", addon: "single_automation" }, {}), "Single automation: more automations than this plan allows. Nothing was changed.");
  assert.equal(addonRefusal({ status: 403, code: "NOT_ALLOWED" }, {}), "Your role can't change add ons. Nothing was changed.");
  assert.equal(addonRefusal({ status: 403, message: "Not allowed" }, {}), "Your role can't change add ons. Nothing was changed.");
  assert.equal(addonRefusal({ status: 409, code: "PLAN_REQUIRED" }, {}), "Save a plan first, in Plan and pricing. Nothing was changed.");
  assert.equal(addonRefusal({ status: 503, code: "NOT_INSTALLED" }, {}), "Add ons aren't on this server yet. Nothing was changed.");
  assert.match(addonRefusal(new TypeError("Failed to fetch"), {}), /may or may not have been saved/);
});

test("the business page says when each change takes effect", () => {
  const lines = changeLines({ changes: [{ code: "extra_user", from: 1, to: 3, effective: "now" },
    { code: "call_intelligence", from: 1, to: 0, effective: "period_end", at: "2027-01-01T05:00:00Z" }] }, { extra_user: "Extra user", call_intelligence: "Call intelligence" });
  assert.deepEqual(lines, ["Extra user: 1 to 3. Starts now.", "Call intelligence: 1 to 0. Stops at the end of the month (Jan 1, 2027)."]);
});

test("the step and the card use the add ons actions, with an idempotency key", () => {
  const s = src("wizard/AddonsStep.jsx");
  assert.match(s, /callOwnerFunction\("business_addons_quote"/);
  assert.match(s, /callOwnerFunction\("setup_save_addons"/);
  assert.match(s, /idempotencyKey/);
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /callOwnerFunction\("business_addons_set"/);
  assert.match(c, /reason/);
});
