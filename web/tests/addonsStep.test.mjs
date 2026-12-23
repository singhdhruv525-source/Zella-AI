// The setup wizard's Add ons step and the business page's Add ons card (owner decision O7; contract
// docs/admin/ADDONS_BACKEND.md section 4). Only what the plan allows, with the price list's prices and quantity limits;
// the live total is the server's draft quote (business_addons_quote); the discount applies to the plan fee only. Pure
// rules in src/wizard/addonsRules.js.
//   cd web && node --test tests/addonsStep.test.mjs
// The dates below are written for UTC; pin it so the test reads the same on every machine.
process.env.TZ = "UTC";
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { priceCatalog } from "./fixtures/priceCatalog.mjs";
import { addonGroups, addonRefusal, cardChanges, changeLines, numbersNeeded, noticeLines, quoteView, saveText, searchRows, selectionList, stepLimit, withNumbers } from "../src/wizard/addonsRules.js";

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
  assert.equal(addonRefusal({ status: 409, code: "ADDON_STRIPE_BILLED", addon: "extra_user" }, names),
    "Extra user: paid for at sign up and billed by Stripe with the plan, so its quantity can't be changed. To stop it, set it to 0 on the business page. Nothing was changed.");
  // what zella_addon_billed_change answers for an add-on Stripe bills, with every key it sends
  const billedChange = readFileSync(new URL("../../sql/zella_signup_addons_recorded.sql", import.meta.url), "utf8").match(/jsonb_build_object\(('code', a\.addon_code[^\n]*'period_end'[^\n]*?)\)\);/)[1];
  assert.deepEqual([...billedChange.matchAll(/'(\w+)', (?:a\.\w+|0|'\w+'|v_until|true)/g)].map((m) => m[1]), ["code", "from", "to", "effective", "at", "billed_by_stripe"]);
  assert.match(changeLines({ changes: [{ code: "extra_user", from: 1, to: 0, effective: "period_end", at: "2027-01-22T18:00:00Z", billed_by_stripe: true }] }, names)[0], /^Extra user: 1 to 0\. Stops when the paid period ends \(/);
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

test("the automation runs pack can't be chosen yet; extra numbers hide without telephony.manage", () => {
  const g = addonGroups(priceCatalog, "nova");
  assert.equal(item(g, "automation_runs_1000").state, "Not available yet");
  assert.equal(item(g, "automation_runs_1000").pickable, false);
  assert.equal(item(addonGroups(priceCatalog, "nova", { telephony: false }), "extra_phone_number").state, "Needs telephony access");
  assert.equal(item(addonGroups(priceCatalog, "nova", { telephony: false }), "extra_phone_number").pickable, false);
});

test("each extra number added needs one chosen number; the list carries them on extra_phone_number only", () => {
  assert.equal(numbersNeeded({ extra_phone_number: 1 }, { extra_phone_number: 3 }), 2);
  assert.equal(numbersNeeded({ extra_phone_number: 3 }, { extra_phone_number: 1 }), 0);
  assert.equal(numbersNeeded({}, {}), 0);
  assert.deepEqual(withNumbers([{ code: "extra_phone_number", quantity: 2 }, { code: "extra_user", quantity: 1 }], ["+15555550101"]),
    [{ code: "extra_phone_number", quantity: 2, numbers: ["+15555550101"] }, { code: "extra_user", quantity: 1 }]);
  assert.deepEqual(withNumbers([{ code: "extra_user", quantity: 1 }], []), [{ code: "extra_user", quantity: 1 }]);
  assert.equal(addonRefusal({ status: 400, code: "NUMBERS_REQUIRED", addon: "extra_phone_number" }, {}), "Choose a number for each extra number added. Nothing was changed.");
  assert.equal(addonRefusal({ status: 403, code: "TELEPHONY_MANAGE_REQUIRED" }, {}), "Asking for numbers needs telephony access. Nothing was changed.");
  assert.equal(addonRefusal({ status: 409, code: "PACK_NOT_AVAILABLE_YET", addon: "automation_runs_1000" }, { automation_runs_1000: "1,000 automation runs" }), "1,000 automation runs: not available yet. Nothing was changed.");
});

test("the quote's notices in words, above the totals, as records only", () => {
  const names = { extra_user: "Extra user", custom_brand_voice: "Custom brand voice", minutes_250: "250 minutes", extra_phone_number: "Extra phone number" };
  const lines = noticeLines({ notices: [
    { kind: "over_seat_limit", code: "extra_user", effective_at: "2027-01-01T05:00:00Z", detail: { used: 4, limit_after: 2 } },
    { kind: "over_number_limit", code: "extra_phone_number", effective_at: "2027-01-01T05:00:00Z", detail: { used: 3, limit_after: 2 } },
    { kind: "downgrade_stop", code: "custom_brand_voice", effective_at: "2027-01-01T05:00:00Z", detail: { from: 1, to: 0 } },
    { kind: "pack_waiting_for_period", code: "minutes_250", effective_at: null, detail: {} },
    { kind: "something_new", code: "x", detail: {} },
  ] }, names);
  assert.deepEqual(lines, [
    "After Jan 1, 2027 this business will have 4 people on 2 seats. Nobody is removed.",
    "After Jan 1, 2027 this business will have 3 numbers with 2 allowed. No number is released.",
    "Custom brand voice stops on Jan 1, 2027, because the new plan doesn't include it.",
    "250 minutes waits for the business's first billing period before it's given.",
    "Something new.",
  ]);
  assert.deepEqual(quoteView({ notices: [{ kind: "pack_waiting_for_period", code: "minutes_250", detail: {} }] }, names).notices, ["250 minutes waits for the business's first billing period before it's given."]);
});

test("a scheduled reduction can be cancelled: the card sends the quantity it has now", () => {
  const lines = [{ code: "extra_user", quantity: 4, stop_at: "2027-01-01T05:00:00Z", quantity_after_stop: 1 }, { code: "call_intelligence", quantity: 1 }];
  // the same quantity as now is still left out when nothing is scheduled, or when the admin didn't ask to keep it
  assert.deepEqual(cardChanges(lines, { extra_user: 4, call_intelligence: 1 }, []), []);
  assert.deepEqual(cardChanges(lines, {}, ["extra_user"]), [{ code: "extra_user", quantity: 4 }]);
  // keeping a line with nothing scheduled sends nothing
  assert.deepEqual(cardChanges(lines, {}, ["call_intelligence"]), []);
  // a new quantity wins over keeping
  assert.deepEqual(cardChanges(lines, { extra_user: 2 }, ["extra_user"]), [{ code: "extra_user", quantity: 2 }]);
  const said = changeLines({ changes: [{ code: "extra_user", from: 4, to: 4, effective: "now", cancelled_stop_at: "2027-01-01T05:00:00Z" }] }, { extra_user: "Extra user" });
  assert.deepEqual(said, ["Extra user: the change set for Jan 1, 2027 is cancelled. It stays at 4."]);
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /Cancel scheduled change/);
  assert.match(c, /cardChanges\(/);
});

test("a discount waiting for approval shows the amount before it, and the lower amount as pending", () => {
  const v = quoteView(quote({ discount: { percent_bp: 1500, status: "waiting_for_approval" } }));
  assert.equal(v.pending, true);
  assert.equal(v.before, "$554.00");
  assert.equal(quoteView(quote()).pending, false);
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /v\.pending/);
  assert.match(c, /pending approval/);
  assert.match(c, /v\.waiting/);
});

test("nothing can be edited while an add ons save is on its way", () => {
  const step = src("wizard/AddonsStep.jsx");
  assert.match(step, /export function Stepper\(\{[^}]*disabled/);
  assert.match(step, /aria-pressed=\{q > 0\} disabled=\{busy \|\|/);
  assert.match(step, /<Quantity [^\n]*disabled=\{busy\}/);
  assert.match(step, /<NumberPicker[^\n]*disabled=\{busy\}/);
  const card = src("admin/BusinessAddons.jsx");
  assert.match(card, /<Stepper[^\n]*disabled=\{busy(?: \|\| retrying)?\}/);
  assert.match(card, /<NumberPicker[^\n]*disabled=\{busy\}/);
  assert.match(card, /<input value=\{reason\}[^\n]*disabled=\{busy(?: \|\| retrying)?\}/);
  const pick = src("wizard/NumberPicker.jsx");
  assert.match(pick, /export default function NumberPicker\(\{[^}]*disabled/);
});

test("a number search without a rows list is an error, never 'no numbers found'", () => {
  assert.deepEqual(searchRows({ rows: [] }), []);
  assert.deepEqual(searchRows({ rows: [{ e164: "+15555550100" }] }), [{ e164: "+15555550100" }]);
  assert.equal(searchRows({}), null);
  assert.equal(searchRows({ rows: "x" }), null);
  assert.equal(searchRows(null), null);
  const pick = src("wizard/NumberPicker.jsx");
  assert.match(pick, /searchRows\(r\)/);
  assert.doesNotMatch(pick, /Array\.isArray\(r\?\.rows\) \? r\.rows : \[\]/);
});

import { numberOrderLines, readQuote, replacementChange, saveReceipt } from "../src/wizard/addonsRules.js";

test("a yearly plan's first month carries the year's plan fee, after its discount; the monthly line has only add ons", () => {
  const y = quote({ plan: { tier: "nova", name: "Nova", billing_interval: "yearly" },
    totals: { currency: "USD", complete: true,
      monthly: { plan_fee_minor: 0, addons_minor: 5500, before_discount_minor: 5500, discount_minor: 0, after_discount_minor: 5500 },
      first_month: { plan_fee_minor: 499000, addons_minor: 5500, packs_minor: 7000, setup_fee_minor: 34900, before_discount_minor: 546400, discount_minor: 49900, after_discount_minor: 496500 } } });
  const v = quoteView(y);
  // 499000 - 49900 + 5500 = 454600: plan fee and add ons after the discount; setup fee and packs on their own lines
  assert.deepEqual(v.firstLines[0], ["First month's fees", "$4,546.00"]);
  assert.equal(v.first, "$4,965.00");
  // a monthly plan's first month line is still the monthly total
  assert.deepEqual(quoteView(quote()).firstLines[0], ["First month's fees", "$504.10"]);
});

test("an incomplete quote is unavailable, never an empty list; a valid one with no add ons is the empty case", () => {
  assert.equal(readQuote({ available: true }), null);
  assert.equal(readQuote({ ...quote(), monthly_addons: undefined }), null);
  assert.equal(readQuote({ ...quote(), totals: { complete: true } }), null);
  assert.equal(readQuote(null), null);
  const empty = quote({ monthly_addons: [] });
  assert.equal(readQuote(empty), empty);
  const a = src("admin/BusinessAddons.jsx"), s = src("wizard/AddonsStep.jsx");
  assert.match(a, /readQuote\(q\)/);
  assert.match(s, /readQuote\(q\)/);
});

test("a save is reported only on a recognized result with a valid saved quote; otherwise the draft and key stay", () => {
  const sq = quote({ source: "saved" });
  assert.deepEqual(saveReceipt({ result: "saved", quote: sq }), { text: "Add ons saved.", quote: sq });
  assert.deepEqual(saveReceipt({ result: "unchanged", quote: sq }), { text: "No changes to save.", quote: sq });
  assert.equal(saveReceipt({ result: "duplicate", quote: sq }).text, "Add ons saved.");
  assert.equal(saveReceipt({}), null);
  assert.equal(saveReceipt({ result: "saved" }), null);
  assert.equal(saveReceipt({ result: "saved", quote: { available: true } }), null);
  assert.equal(saveReceipt({ result: "maybe", quote: sq }), null);
  const a = src("admin/BusinessAddons.jsx"), s = src("wizard/AddonsStep.jsx");
  assert.doesNotMatch(s, /saveText\(a\) \|\| "Add ons saved\."/);
  assert.match(s, /const got = saveReceipt\(a\);\s*if \(!got\) \{/);
  assert.match(a, /const got = saveReceipt\(a\);\s*if \(!got\) \{/);
});

test("readQuote rejects empty or missing totals, and a missing first-month amount (a yearly fee could drop out)", () => {
  assert.equal(readQuote(quote({ totals: { currency: "USD", complete: true, monthly: {}, first_month: {} } })), null);
  const t = quote().totals;
  assert.equal(readQuote(quote({ totals: { ...t, first_month: { ...t.first_month, plan_fee_minor: undefined } } })), null);
  assert.equal(readQuote(quote({ totals: { ...t, first_month: { ...t.first_month, discount_minor: "x" } } })), null);
  assert.equal(readQuote(quote({ totals: { ...t, monthly: { ...t.monthly, after_discount_minor: null } } })), null);
  assert.equal(readQuote(quote({ plan: {} })), null);
  assert.equal(readQuote(quote({ one_off_packs: undefined })), null);
  assert.equal(readQuote(quote({ monthly_addons: [{ name: "No code" }] })), null);
  assert.ok(readQuote(quote()));
});

test("a save receipt needs a saved-source quote that can restore the selection", () => {
  const saved = quote({ source: "saved" });
  assert.equal(saveReceipt({ result: "saved", changes: [], quote: saved }).quote, saved);
  // the example from the review: no source, no packs, no plan, no amounts
  assert.equal(saveReceipt({ result: "saved", changes: [], quote: { plan: {}, monthly_addons: [], totals: { monthly: {}, first_month: {} } } }), null);
  assert.equal(saveReceipt({ result: "saved", quote: quote({ source: "draft" }) }), null);
  assert.equal(saveReceipt({ result: "saved", quote: quote() }), null);   // no source at all
});

test("the quote names an offer it takes off, and a discount still waiting is never in the total", () => {
  const o = quoteView(quote({ discount: { source: "offer", offer_name: "Spring", percent_bp: 500, status: "applies" } }));
  assert.equal(o.monthlyLines[1][0], "Offer Spring on the plan fee, 5%");
  const w = quoteView(quote({ discount: { source: "setup", percent_bp: 1000, status: "applies" }, pending_discount: { percent_bp: 2000, status: "waiting_for_approval" } }));
  assert.equal(w.pending, true);
  assert.equal(w.waiting, "A 20% discount waits for approval. It isn't in this total until it's approved.");
  assert.equal(w.monthly, "$504.10");
});

test("the extra numbers' orders: a failed one can be replaced from Add ons while a slot is open", () => {
  const q = quote({ number_orders: { open_slots: 1, orders: [{ id: "o1", e164: "+15555550101", status: "failed" }, { id: "o2", e164: "+15555550102", status: "approved" }] } });
  assert.deepEqual(numberOrderLines(q), [
    { id: "o1", text: "+15555550101: the order failed.", retry: true },
    { id: "o2", text: "+15555550102: approved, not placed yet.", retry: false },
  ]);
  assert.deepEqual(numberOrderLines(quote({ number_orders: { open_slots: 0, orders: [{ id: "o1", e164: "+15555550101", status: "failed" }] } }))[0].retry, false);
  assert.deepEqual(numberOrderLines(quote()), []);
  assert.deepEqual(replacementChange(2, "+15555550109"), [{ code: "extra_phone_number", quantity: 2, numbers: ["+15555550109"] }]);
  const a = src("admin/BusinessAddons.jsx");
  assert.match(a, /Ask for a replacement number/);
  assert.match(a, /replacementChange\(/);
});

test("a save that cancels number orders or asks for a replacement says so", () => {
  const names = { extra_phone_number: "Extra phone number" };
  assert.deepEqual(changeLines({ changes: [{ code: "extra_phone_number", from: 2, to: 0, effective: "now",
    number_orders_cancelled: [{ id: "o1", e164: "+15555550101", status: "cancelled", was: "approved" }] }] }, names),
    ["Extra phone number: 2 to 0. Changed now. 1 number order not placed yet was canceled, so it can't be bought."]);
  assert.deepEqual(changeLines({ changes: [{ code: "extra_phone_number", from: 2, to: 2, effective: "now", number_orders: [{ id: "o3", e164: "+15555550109", status: "requested" }] }] }, names),
    ["Extra phone number: replacement number requested (+15555550109). Nothing is bought until another owner approves it."]);
});

test("a discount waiting with nothing taken off yet says it isn't in the total; the business card shows the real monthly total", () => {
  const t = quote().totals;
  const v = quoteView(quote({ discount: { source: "setup", percent_bp: 1500, status: "waiting_for_approval" },
    totals: { ...t, monthly: { ...t.monthly, discount_minor: 0, after_discount_minor: 55400 } } }));
  assert.equal(v.waiting, "A 15% discount waits for approval. It isn't in this total until it's approved.");
  assert.equal(v.waitingInTotal, false);
  assert.match(src("admin/BusinessAddons.jsx"), /v\.pending && v\.waitingInTotal/);
});

test("Replacement number: a changed number or reason gets a new request key; an unchanged retry keeps it (CodeAnt on #816)", () => {
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /onChange=\{\(picked\) => setReplace\(\(r\) => \(\{ \.\.\.r, picked, key: newKey\(\) \}\)\)\}/);
  assert.match(c, /onChange=\{\(e\) => setReplace\(\(r\) => \(\{ \.\.\.r, reason: e\.target\.value, key: newKey\(\) \}\)\)\}/);
});

test("Add ons: Try again is off while a read runs, and only the newest read lands (CodeAnt on #816, UX-4)", () => {
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /const mine = \+\+asked\.current;\s*setRetrying\(true\);/);
  assert.match(c, /if \(mine !== asked\.current\) return;/);
  assert.match(c, /onRetry=\{load\} retrying=\{retrying\}/);
});

test("Add ons: no save while the quote is being read again, so a save never uses a quantity that is being replaced (CodeAnt on #816)", () => {
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /onClick=\{askReplacement\} disabled=\{busy \|\| retrying \|\| replace\.picked\.length !== 1/);
  assert.match(c, /onClick=\{save\} disabled=\{busy \|\| retrying \|\| reason\.trim\(\)\.length < 5/);
  assert.match(c, /async function save\(\) \{\n    if \(retrying\) return;/);
  assert.match(c, /async function askReplacement\(\) \{\n    if \(retrying \|\| /);
});

test("Add ons: a fresh quote clears a draft made from the old one, and a save drops any older read (CodeAnt on #816)", () => {
  const c = src("admin/BusinessAddons.jsx");
  // a quote read that lands replaces the numbers a draft was made from, so the draft goes with them
  assert.match(c, /setQuote\(q\);\n(?:\s+\/\/[^\n]*\n)?\s+setWant\(\{\}\); setKeep\(\[\]\); setReason\(""\); setNumbers\(\[\]\); key\.current = null;/);
  // a confirmed save is newer than any read still on its way: that read is dropped
  assert.match(c, /if \(!got\) \{ setSaid\(\{ lines: \[\], bad: SAVE_UNCONFIRMED \}\); return; \}\n\s+asked\.current\+\+; setRetrying\(false\);/);
  assert.equal((c.match(/asked\.current\+\+; setRetrying\(false\);/g) ?? []).length, 2);
});

test("Add ons: quantities, scheduled change, numbers and reason are read only while the quote is read again, so no edit is lost (CodeAnt on #816)", () => {
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /onChange=\{\(n\) => setOne\(l\.code, n\)\} disabled=\{busy \|\| retrying\} \/>/);
  assert.match(c, /onClick=\{\(\) => keepNow\(l\.code\)\} disabled=\{busy \|\| retrying\}/);
  assert.match(c, /<NumberPicker need=\{need\} chosen=\{numbers\.slice\(0, need\)\} onChange=\{setNumbers\} disabled=\{busy \|\| retrying\} \/>/);
  assert.match(c, /onChange=\{\(e\) => setReason\(e\.target\.value\)\} disabled=\{busy \|\| retrying\} \/>/);
});
