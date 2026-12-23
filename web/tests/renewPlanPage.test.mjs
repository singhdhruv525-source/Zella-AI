// The Renew plan page (settings/billing/renew; owner approved the screen 21 Dec 2026): the server's answer read into
// each state, the total the server will charge, the "I agree" words, Custom at its agreed amount only, owner only, and
// consent before automatic payment changes. Pure, local: nothing calls a server.
//   cd web && node --test tests/renewPlanPage.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { autopayConsentText, consentText } from "../supabase/functions/_shared/paymentConsent.js";
import { addonCodes, addonRows, billedWords, canRenew, changeOf, choiceProblem, choiceSignature, firstChoice, intervalNote, limitLines, offersInterval, plainName, readCheckout, renewalAsPayment, renewalConsent, runningOn, summaryOf, usd, yearlySaving } from "../src/billing/renewalModel.js";
import { RENEW_SCENARIOS, createRenewFake } from "../src/dev/renewFake.js";

const src = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const PAGE = src("../src/billing/RenewPlanPage.jsx");
const MODEL = src("../src/billing/renewalModel.js");

test("each answer from the server is one state of the page", () => {
  assert.equal(readCheckout(RENEW_SCENARIOS.renew).kind, "renew");
  assert.equal(readCheckout(RENEW_SCENARIOS.paused).kind, "resume");
  assert.equal(readCheckout(RENEW_SCENARIOS.bill).kind, "pay_invoice");
  assert.equal(readCheckout(RENEW_SCENARIOS.bill).invoiceId, RENEW_SCENARIOS.bill.pay_invoice);
  assert.equal(readCheckout(RENEW_SCENARIOS.autopay).kind, "autopay_on");
  assert.equal(readCheckout(RENEW_SCENARIOS.notyet).kind, "not_yet");
  assert.equal(readCheckout({ open: false, why: "no_plan" }).kind, "no_plan");
  assert.equal(readCheckout({ open: false, why: "something new" }).kind, "no_plan");
  // an answer the page can't read is an error, never a guessed state
  for (const bad of [null, undefined, "x", {}, { open: "yes" }, { open: true, kind: "other" }, { open: true, kind: "renew_early", plans: [], current: { tier: "nova" } },
    { open: true, kind: "renew_early", plans: RENEW_SCENARIOS.renew.plans }]) {
    assert.equal(readCheckout(bad), null, JSON.stringify(bad));
  }
});

test("a plan without a price is never shown as $0", () => {
  const c = readCheckout({ ...RENEW_SCENARIOS.renew, plans: [...RENEW_SCENARIOS.renew.plans, { tier: "zero", name: "Zero", monthly_minor: 0, yearly_minor: null }] });
  assert.ok(!c.plans.some((p) => p.tier === "zero"));
  assert.equal(usd(null), null);
  assert.equal(usd(-1), null);
  assert.equal(usd(49900), "$499");
  assert.equal(usd(103247), "$1,032.47");
});

test("the total is the plan for the period plus each add-on for the same period, all the server's prices", () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  const monthly = summaryOf(c, { tier: "nova", interval: "monthly", addons: ["call_intelligence"] });
  assert.equal(monthly.planMinor, 49900);
  assert.deepEqual(monthly.lines.map((l) => [l.code, l.minor]), [["call_intelligence", 2500]]);
  assert.equal(monthly.totalMinor, 52400);
  const yearly = summaryOf(c, { tier: "nova", interval: "yearly", addons: ["call_intelligence"] });
  assert.equal(yearly.planMinor, 499000);
  assert.equal(yearly.totalMinor, 499000 + 2500 * 12);
  assert.equal(yearly.unit, "/yr");
  // an add-on the chosen plan includes or doesn't sell is never charged or sent
  const apex = { tier: "apex", interval: "monthly", addons: ["call_intelligence", "extra_location"] };
  assert.equal(summaryOf(c, apex).totalMinor, 109900 - 6653 + 3900);
  assert.deepEqual(addonCodes(c, apex), ["extra_location"]);
});

test("the add-ons and extras billed with the plan are listed and in the total once, and keep their billing period", () => {
  const raw = structuredClone(RENEW_SCENARIOS.renew);
  raw.other_items = [{ code: "ai_texting", name: "Two way AI texting", quantity: 1, amount_minor: 2000 }, { code: "extra_phone_number", name: "Extra phone number", quantity: 2, amount_minor: 3000 },
    { code: "broken", name: "Broken", quantity: 1 }];
  for (const p of raw.plans) { p.choices.monthly.total_minor += 5000; delete p.choices.yearly; }   // as the server answers
  const c = readCheckout(raw), before = readCheckout(RENEW_SCENARIOS.renew);
  const pick = { tier: "nova", interval: "monthly", addons: ["call_intelligence"] };
  const s = summaryOf(c, pick), was = summaryOf(before, pick);
  assert.deepEqual(s.lines.map((l) => [l.name, l.minor]), [["Two way AI texting", 2000], ["Extra phone number (2)", 3000], ...was.lines.map((l) => [l.name, l.minor])]);
  assert.equal(s.totalMinor, was.totalMinor + 5000);
  assert.equal(s.planMinor + s.lines.reduce((n, l) => n + l.minor, 0), s.totalMinor, "the lines add up to the total");
  assert.deepEqual(addonCodes(c, pick), ["call_intelligence"], "they are never sent as add-ons to buy");
  // even when an answer still lists it: what is billed already is a row that says so, never a second switch
  assert.ok(raw.addons.nova.some((a) => a.code === "extra_phone_number"));
  assert.ok(!addonRows(c, "nova").paid.some((a) => a.code === "extra_phone_number"));
  assert.deepEqual(addonCodes(c, { ...pick, addons: ["extra_phone_number"] }), []);
  assert.deepEqual(c.otherItems.map(billedWords), ["You have this now, billed with your plan. Message us to change it.", "You have 2, billed with your plan. Message us to add or stop one."]);
  assert.doesNotMatch(PAGE, /on or off any time/);
  const yearly = { ...pick, interval: "yearly" };
  assert.equal(summaryOf(c, yearly), null);
  assert.equal(choiceProblem(c, yearly), "Your total includes Two way AI texting, $20; Extra phone number (2), $30. These are billed monthly with your plan, so you can't switch to yearly billing here. Message us and we'll help.");
  assert.equal(intervalNote(c), choiceProblem(c, yearly), "said on the page instead of a Yearly choice that can't be paid");
  assert.equal(intervalNote(before), null);
  assert.match(PAGE, /yearlyOffered && monthlyOffered && !intervalNote\(c\)/);
  assert.match(PAGE, /\{intervalNote\(c\) && <p/);
  assert.notEqual(choiceSignature(c, pick), choiceSignature(before, pick), "a new total is a new payment");
});

// review of the schedule fixes: the same add-on in both lists (billed by Stripe since sign-up, and a running record of ours)
test("an add-on Stripe already bills is never a second row, a second charge or a code sent, on any plan", () => {
  const runs = (code, name, monthly) => ({ code, name, quantity: 1, active_until: null, stops_at: "2026-12-27T17:00:00Z",
    plans: Object.fromEntries(["core", "nova", "apex"].map((t) => [t, { status: "renewing", monthly_minor: monthly, quantity: 1 }])) });
  const billed = (code, name, amount) => ({ code, name, source: "signup", quantity: 1, amount_minor: amount });
  const A = [["ai_texting", "Two way AI texting", 2000], ["extra_user", "Extra user", 1500], ["custom_brand_voice", "Custom brand voice", 3900]];
  for (const codes of [A.slice(0, 1), A]) {
    const more = codes.reduce((n, x) => n + x[2], 0);
    const raw = structuredClone(RENEW_SCENARIOS.renew);
    raw.other_items = codes.map((x) => billed(...x));
    raw.running_addons = [...codes.map((x) => runs(...x)), runs("facebook_instagram_leads", "Facebook and Instagram leads", 3900)];
    for (const p of raw.plans) { p.choices.monthly.total_minor += more; delete p.choices.yearly; }
    const c = readCheckout(raw);
    for (const tier of ["core", "nova", "apex"]) {
      const first = { ...firstChoice(c), tier }, s = summaryOf(c, first), names = codes.map((x) => x[1]);
      const server = raw.plans.find((p) => p.tier === tier).choices.monthly.total_minor;
      assert.equal(s.totalMinor, server + 3900, `${tier}, ${codes.length}: the server's total plus only the add-on that is ours`);
      for (const n of names) assert.equal(s.lines.filter((l) => l.name === n).length, 1, `${tier}: ${n} once in the summary`);
      assert.deepEqual(addonRows(c, tier).paid.filter((a) => codes.some((x) => x[0] === a.code)), [], `${tier}: no switch for them`);
      assert.deepEqual(addonCodes(c, { ...first, addons: [...first.addons, ...codes.map((x) => x[0])] }), ["facebook_instagram_leads"], `${tier}: only ours is sent`);
      assert.deepEqual([s.stops, s.ending, s.nowIncluded].flat().filter((a) => codes.some((x) => x[0] === a.code)), [], `${tier}: and never said to stop or end`);
    }
  }
});

test("extra numbers bought after sign-up and one of our own records are different numbers: both are charged, once each", () => {
  const raw = structuredClone(RENEW_SCENARIOS.renew);
  raw.other_items = [{ code: "extra_phone_number", source: "extra", name: "Extra phone number", quantity: 2, amount_minor: 3000 }];
  raw.running_addons = [{ code: "extra_phone_number", name: "Extra phone number", quantity: 1, active_until: null, stops_at: "2026-12-27T17:00:00Z", plans: { nova: { status: "renewing", monthly_minor: 1500, quantity: 1 } } }];
  for (const p of raw.plans) { p.choices.monthly.total_minor += 3000; delete p.choices.yearly; }
  const c = readCheckout(raw), first = firstChoice(c), s = summaryOf(c, first);
  assert.deepEqual(first.addons, ["extra_phone_number"]);
  assert.equal(s.totalMinor, 49900 + 3000 + 1500);
  assert.deepEqual(addonCodes(c, first), ["extra_phone_number"]);
});

test("the same extra billed at two prices, and one from sign-up: every row has its own key", () => {
  const raw = structuredClone(RENEW_SCENARIOS.renew);
  raw.other_items = [["signup", 1500], ["extra", 1500], ["extra", 1200]].map(([source, amount]) => ({ code: "extra_phone_number", source, name: "Extra phone number", quantity: 1, amount_minor: amount }));
  const c = readCheckout(raw), lines = summaryOf(c, firstChoice(c)).lines;
  assert.equal(c.otherItems.length, 3);
  assert.equal(new Set(c.otherItems.map((i) => i.key)).size, 3, "the card's rows");
  assert.equal(new Set(lines.map((l) => l.code)).size, lines.length, "the summary's lines");
  assert.match(PAGE, /c\.otherItems\.map\(\(a\) => \(\s*<div key=\{a\.key\}>/);
});

test("one divider between the rows of the add-ons card, from the card itself", () => {
  const card = PAGE.slice(PAGE.indexOf('aria-labelledby="renew-addons"'), PAGE.indexOf('aria-labelledby="renew-packs"'));
  assert.match(card, /<Card className="[^"]*tw:divide-y/);
  assert.doesNotMatch(card, /<Separator|tw:border-t/);
});

test("the add-ons: a switch for what can be added, one line for what the plan includes", () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  const { paid, included } = addonRows(c, "nova");
  assert.ok(paid.every((a) => Number.isSafeInteger(a.monthly) && a.monthly > 0));
  assert.deepEqual(included.map((a) => a.code), ["call_recordings", "website_google_leads", "follow_up_plus_pack"]);
  assert.match(PAGE, /Included in \{summary\.plan\.name\}: \{included\.map\(\(a\) => a\.name\)\.join\(", "\)\}/);
  assert.match(PAGE, /<Switch id=\{id\} checked=\{on\} disabled=\{disabled\}/);
  // the price list's hyphens never reach the screen
  assert.equal(plainName("Follow-up Plus"), "Follow up Plus");
  assert.equal(plainName("Toll-free number"), "Toll free number");
});

test("when it starts, the credit and the next due date are the server's, for each choice", () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  assert.equal(changeOf(c, c.plans.find((p) => p.tier === "nova")), "same");
  assert.equal(changeOf(c, c.plans.find((p) => p.tier === "apex")), "upgrade");
  assert.equal(changeOf(c, c.plans.find((p) => p.tier === "core")), "downgrade");
  // an upgrade starts today, less the unused days of the current plan, and the due date moves
  const up = summaryOf(c, { tier: "apex", interval: "monthly", addons: [] });
  assert.deepEqual([up.starts, up.creditMinor, up.creditDays, up.dueAt, up.totalMinor, up.currentName], ["now", 6653, 4, "2027-01-23T17:00:00Z", 103247, "Nova"]);
  // the same plan renews, and a smaller one starts, on the renewal date
  const same = summaryOf(c, { tier: "nova", interval: "monthly", addons: [] });
  assert.deepEqual([same.starts, same.startsAt, same.creditMinor, same.dueAt], ["renewal_date", "2026-12-27T17:00:00Z", 0, "2027-01-27T17:00:00Z"]);
  const down = summaryOf(c, { tier: "core", interval: "monthly", addons: [] });
  assert.deepEqual([down.starts, down.creditMinor, down.totalMinor], ["renewal_date", 0, 23900]);
  // a choice the server didn't work out can't be paid: never a guessed date or credit
  const bare = readCheckout({ ...RENEW_SCENARIOS.renew, plans: RENEW_SCENARIOS.renew.plans.map(({ choices: _c, ...p }) => p) });
  assert.equal(summaryOf(bare, { tier: "nova", interval: "monthly", addons: [] }), null);
  // nothing about a change is worked out in the browser
  assert.doesNotMatch(MODEL + PAGE, /prorat|DAYS_LEFT|PERIOD_DAYS|new Date\(|setMonth|setFullYear|86400/i);
  assert.match(PAGE, /Unused time of \{currentName\}/);
});

// D-350 (owner, 21 Dec 2026, "Stripe's exact total"): an upgrade renewing early shows and charges Stripe's own figure
test("an upgrade renewing early is not exact until Stripe's quote is in; then the total is Stripe's to the cent", async () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  const apex = { tier: "apex", interval: "monthly", addons: ["extra_phone_number"] };
  const est = summaryOf(c, apex);
  assert.equal(est.exact, false);   // our whole days figure is only an estimate: Pay stays off
  // the same plan and a downgrade have no credit: exact at once, no quote needed
  assert.equal(summaryOf(c, { tier: "nova", interval: "monthly", addons: [] }).exact, true);
  assert.equal(summaryOf(c, { tier: "core", interval: "monthly", addons: [] }).exact, true);
  const fake = createRenewFake("renew");
  assert.equal(await fake.renewalQuote(null, "core", "monthly"), null);
  const q = await fake.renewalQuote(null, "apex", "monthly");
  const exact = summaryOf(c, apex, q);
  assert.deepEqual([exact.exact, exact.creditMinor, exact.totalMinor], [true, 6653 - 47, 109900 - 6653 + 47 + 1500]);
  // the words the owner agrees to name Stripe's total, not ours
  assert.match(renewalConsent(exact.totalMinor), /\$1,047\.94 today/);
  // a quote for another plan or interval, or one without whole cents, is never used
  for (const bad of [{ ...q, tier: "core" }, { ...q, interval: "yearly" }, { ...q, total_minor: 1.5 }, { ...q, total_minor: 0 }, null]) {
    assert.equal(summaryOf(c, apex, bad).exact, false, JSON.stringify(bad));
  }
  // the page asks for the quote, keeps Pay off without it, and goes back to the choice when the total moved
  assert.match(PAGE, /api\.renewalQuote\(businessId, quoteTier, quoteInterval\)/);
  assert.match(PAGE, /disabled=\{paying \|\| !c\.paymentsLive \|\| !summary\.exact\}/);
  assert.match(PAGE, /err\?\.code === "PRICE_CHANGED" && err\.quote/);
  assert.match(PAGE, /Getting the exact total from Stripe, the payment service\./);
});

test("the plan cards list the server's limits; a missing one is left out", () => {
  assert.deepEqual(limitLines({ minutes: 600, texts: 800, emails: 2500, users: 5, phone_numbers: 1, concurrent_calls: 5 }),
    ["600 AI minutes", "800 texts and 2,500 emails", "5 users, 1 phone number", "5 calls at the same time"]);
  assert.deepEqual(limitLines({ minutes: 1750, texts: 1750, emails: 5000, users: "unlimited", phone_numbers: 3, concurrent_calls: null }),
    ["1,750 AI minutes", "1,750 texts and 5,000 emails", "Unlimited users, 3 phone numbers"]);
  assert.deepEqual(limitLines({ minutes: null, texts: null }), []);
  assert.deepEqual(limitLines(null), []);
  assert.equal(readCheckout(RENEW_SCENARIOS.renew).plans.find((p) => p.tier === "nova").lines[0], "600 AI minutes");
});

test("D-331: add-ons that keep running start switched on and are charged in the renewal; switched off, they stop", () => {
  const c = readCheckout(RENEW_SCENARIOS.owned);
  const first = firstChoice(c);
  assert.deepEqual(first.addons, ["call_intelligence", "extra_location"]);
  const s = summaryOf(c, first);
  // both renew with Nova, at the server's prices, as their own lines in the one total
  assert.deepEqual(s.lines.map((l) => [l.code, l.minor]), [["call_intelligence", 2500], ["extra_location", 3900]]);
  assert.equal(s.totalMinor, 49900 + 2500 + 3900);
  assert.deepEqual(addonCodes(c, first), ["call_intelligence", "extra_location"]);
  assert.deepEqual(s.stops, []);
  // switched off: not charged, not sent, and it says when it stops
  const off = { ...first, addons: ["call_intelligence"] };
  const so = summaryOf(c, off);
  assert.equal(so.totalMinor, 49900 + 2500);
  assert.deepEqual(addonCodes(c, off), ["call_intelligence"]);
  assert.deepEqual(so.stops.map((x) => [x.code, x.stopsAt]), [["extra_location", "2026-12-27T17:00:00Z"]]);
  assert.match(PAGE, /Stops on \{day\(addon\.stopsAt\)\}/);
  // yearly: each line is twelve months
  assert.equal(summaryOf(c, { ...first, interval: "yearly" }).lines.find((l) => l.code === "extra_location").minor, 3900 * 12);
  // the old lock is gone: a running add-on can be switched off
  assert.doesNotMatch(PAGE, /You already have this/);
  assert.doesNotMatch(PAGE, /checked=\{on \|\| kept\}/);
});

test("D-331: on another plan a running add-on is renewed, now included, or ending, as the server says", () => {
  const c = readCheckout(RENEW_SCENARIOS.owned);
  assert.deepEqual(runningOn(c, "apex").included.map((a) => a.code), ["call_intelligence"]);
  assert.deepEqual(runningOn(c, "core").ending.map((a) => a.code), ["extra_location"]);
  const up = summaryOf(c, { tier: "apex", interval: "monthly", addons: ["call_intelligence", "extra_location"] });
  // Apex includes Call intelligence: not charged, not sent; Extra location renews
  assert.deepEqual(up.lines.map((l) => l.code), ["extra_location"]);
  assert.deepEqual(up.nowIncluded.map((a) => a.code), ["call_intelligence"]);
  assert.deepEqual(addonCodes(c, { tier: "apex", interval: "monthly", addons: ["call_intelligence", "extra_location"] }), ["extra_location"]);
  const down = summaryOf(c, { tier: "core", interval: "monthly", addons: ["call_intelligence", "extra_location"] });
  assert.deepEqual(down.ending.map((a) => a.code), ["extra_location"]);
  assert.deepEqual(addonCodes(c, { tier: "core", interval: "monthly", addons: ["call_intelligence", "extra_location"] }), ["call_intelligence"]);
  assert.match(PAGE, /Now included in \{summary\.plan\.name\}/);
  assert.match(PAGE, /isn&apos;t part of \{summary\.plan\.name\}, so it stops on/);
});

test("the I agree words are the server's own: the total today, nothing that recurs", () => {
  assert.equal(renewalConsent(52400), consentText({ kind: "plan", todayMinor: 52400, autopay: false }));
  // an upgrade's words name the total less the unused days, as the server's start does
  const c = readCheckout(RENEW_SCENARIOS.renew);
  assert.equal(renewalConsent(summaryOf(c, { tier: "apex", interval: "monthly", addons: [] }).totalMinor), "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge this card $1,032.47 today.");
  assert.equal(renewalConsent(52400), "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge this card $524 today.");
  assert.equal(renewalConsent(null), null);   // a missing total can't be agreed to, so nothing can start
  assert.match(PAGE, /consentHash: await consentHash\(consent\)/);
});

test("no price is written into the page or its rules: every figure is the server's", () => {
  for (const [name, text] of [["page", PAGE], ["model", MODEL]]) {
    // the code only: comments and regex replacement groups ("$1 $2") aside
    const code = text.split("\n").map((l) => l.replace(/\s\/\/ .*$/, "")).filter((l) => !/^\s*\/\//.test(l)).join("\n").replace(/"\$1 \$2"/g, "");
    assert.doesNotMatch(code, /\$\d/, `${name}: a dollar amount`);
    assert.doesNotMatch(code, /\b(23900|49900|109900|239000|499000|1099000|1900|2500|3900|1500|7000|3400)\b/, `${name}: a price in cents`);
  }
});

test("a Custom plan shows only its agreed amount, never a catalogue price or a plan picker", () => {
  const c = readCheckout(RENEW_SCENARIOS.custom);
  assert.equal(c.custom, true);
  assert.deepEqual(c.plans.map((p) => p.tier), ["custom"]);
  const choice = firstChoice(c);
  assert.deepEqual(choice, { tier: "custom", interval: "monthly", addons: [] });
  const s = summaryOf(c, choice);
  assert.equal(s.planMinor, 320000);
  assert.equal(s.plan.name, "Your Custom plan");
  // the yearly price it doesn't have is never made up
  assert.equal(summaryOf(c, { ...choice, interval: "yearly" }), null);
  // the Enterprise card has no price; the picker and the interval switch are off for Custom
  assert.match(PAGE, /\{!c\.custom && <EnterpriseCard/);
  assert.match(PAGE, /\{!c\.custom && yearlyOffered && monthlyOffered && !intervalNote\(c\) && \(/);
  assert.doesNotMatch(PAGE.slice(PAGE.indexOf("function EnterpriseCard"), PAGE.indexOf("// the compact add-on list")), /usd\(|Price/);
});

test("the yearly saving is the server's two prices, the smallest share", () => {
  assert.equal(yearlySaving(readCheckout(RENEW_SCENARIOS.renew).plans), 17);
  assert.equal(yearlySaving([{ monthly: 1000, yearly: null }]), null);
});

test("only the business owner renews and pays; anyone else reads a note and nothing is asked of the server", () => {
  assert.equal(canRenew("owner"), true);
  for (const role of ["admin", "manager", "staff", "agent", undefined, null, ""]) assert.equal(canRenew(role), false, String(role));
  assert.match(PAGE, /if \(!api \|\| !owner \|\| !businessId\) return undefined;/);
  assert.match(PAGE, /if \(!owner\) \{\s*return <Note icon="lock" title="Only the business owner can renew the plan"/);
});

test("changing automatic payment needs the tick on the exact words the server records (D-329)", async () => {
  // the words ticked are autopayConsentText(on), shown as they are
  assert.match(PAGE, /<span>\{autopayConsentText\(on\)\}<\/span>/);
  assert.match(autopayConsentText(true), /charge my saved card for my plan on each renewal date/);
  // the change button stays off until the box is ticked; the safe choice comes first and keeps focus
  assert.match(PAGE, /disabled=\{!ok \|\| busy\} onClick=\{go\}/);
  assert.match(PAGE, /onClick=\{\(\) => close\(false\)\} autoFocus/);
  assert.match(PAGE, /await api\.autopayChangeWithConsent\(businessId, \{ on, key: keys\.current\[kind\] \}\)/);
  assert.doesNotMatch(PAGE, /NOT_AVAILABLE_YET|isn't available yet/);
  // the client sends the sha256 of those same words with consent: true
  const api = src("../src/billing/billingApi.js");
  assert.match(api, /autopayChangeWithConsent: async \(businessId, \{ on, key \}\) => \(await billing\("autopay_set", \{ business_id: businessId, on, idempotency_key: key, consent: true,\s*consent_hash: await consentHash\(autopayConsentText\(on\)\) \}\)\)\.autopay/);
  // Pay now shows the same words once its automatic payment choice changes
  assert.match(src("../src/billing/PaymentsPanel.jsx"), /apOn !== apSaved \? \{ onText: autopayConsentText\(true\), offText: autopayConsentText\(false\) \}/);
  const fake = createRenewFake("autopay");
  assert.deepEqual(await fake.autopayChangeWithConsent("b", { on: false, key: "autopay-abcdefgh" }), { on: false, pending: true });
});

test("an earlier checkout being replaced: asked again a few times, then said in words with Try again", async () => {
  assert.match(PAGE, /const REPLACE_TRIES = 3;/);
  assert.match(PAGE, /err\?\.code !== "CHECKOUT_REPLACING"/);
  assert.match(PAGE, /label: "Replacing your earlier checkout…"/);
  assert.match(PAGE, /label: "Your earlier checkout is still closing", body: "Try again in a minute\. You weren't charged\.", action: "Try again"/);
  const fake = createRenewFake("replacing");
  assert.equal((await fake.renewalStart("b", {})).status, "replacing");
  assert.equal((await fake.renewalStart("b", {})).status, "processing");
  await assert.rejects(createRenewFake("stuck").renewalStart("b", {}), { code: "CHECKOUT_REPLACING" });
});

test("the payment's status from the server: paid, still confirming, or not taken (pay again)", () => {
  assert.deepEqual(renewalAsPayment({ status: "paid" }), { payment: { status: "confirmed" } });
  assert.deepEqual(renewalAsPayment({ status: "pending" }), { payment: { status: "waiting", reason: "processing" } });
  assert.deepEqual(renewalAsPayment(null), { payment: { status: "waiting", reason: "processing" } });
  assert.deepEqual(renewalAsPayment({ status: "failed" }), { payment: { status: "waiting", checkout_available: true }, stopped: "not_taken" });
  // a failed checkout is over: paying again starts a new one with a new key
  assert.match(PAGE, /if \(out\.stopped\) key\.current = \{ sig: null, value: newKey\(\) \};/);
});

test("the stand in answers like billing-api: codes only go out", async () => {
  const fake = createRenewFake("renew");
  const c = readCheckout(await fake.renewalCheckout("b"));
  await fake.renewalStart("b", { tier: "nova", interval: "monthly", addons: addonCodes(c, { tier: "nova", interval: "monthly", addons: ["call_intelligence"] }), key: "renew-abcdefgh", consentHash: "x" });
  assert.deepEqual(fake.lastStart.addons, ["call_intelligence"]);
  assert.equal("amount" in fake.lastStart || "amount_minor" in fake.lastStart, false);
});

test("the page opens at settings/billing/renew in the CRM, where the paused banner's Renew plan button leads", () => {
  const app = src("../src/BusinessApp.jsx");
  assert.match(app, /rest\[2\] === "renew"/);
  assert.match(app, /route\.renew && \(/);
  assert.match(src("../src/paymentStop.js"), /"settings\/billing\/renew"/);
});

test("the screen's words have no dashes", () => {
  const DASH = /[—–]|[A-Za-z]-[A-Za-z]/;
  const words = [...PAGE.matchAll(/>([^<>{}]+)</g)].map((m) => m[1]).filter((t) => t.trim() && !/^Add-ons$/.test(t.trim()));
  for (const t of words) assert.doesNotMatch(t, DASH, t);
});

// CodeAnt on #905
test("a new choice is a new checkout: the key changes with the tier, interval, add-ons or the server's answer", () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  const base = firstChoice(c);
  const sig = choiceSignature(c, base);
  assert.equal(choiceSignature(c, { ...base }), sig, "the same choice keeps its key");
  const other = c.plans.find((p) => p.tier !== base.tier);
  assert.notEqual(choiceSignature(c, { ...base, tier: other.tier }), sig);
  assert.notEqual(choiceSignature(c, { ...base, interval: base.interval === "monthly" ? "yearly" : "monthly" }), sig);
  const extra = addonRows(c, base.tier).paid.find((a) => !base.addons.includes(a.code));
  assert.notEqual(choiceSignature(c, { ...base, addons: [...base.addons, extra.code] }), sig);
  assert.notEqual(choiceSignature(readCheckout(RENEW_SCENARIOS.paused), base), sig, "another answer from the server (paused since): a new key");
  const page = src("../src/billing/RenewPlanPage.jsx");
  assert.match(page, /choiceSignature\(c, choice\)/, "the start reads the choice's signature");
  assert.match(page, /key\.current\.sig !== sig/, "the key turns when the choice changes");
  assert.doesNotMatch(page, /key: key\.current,/, "never one key for the whole visit");
});

test("an interval a plan isn't sold for: the choose step stays, with the problem in words", () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  const choice = firstChoice(c);
  const plan = c.plans.find((p) => p.tier === choice.tier);
  const cut = { ...c, plans: c.plans.map((p) => (p.tier === plan.tier ? { ...p, yearly: null, choices: { monthly: p.choices.monthly } } : p)) };
  assert.equal(offersInterval(cut, plan.tier, "yearly"), false);
  assert.equal(offersInterval(cut, plan.tier, "monthly"), true);
  assert.equal(summaryOf(cut, { ...choice, interval: "yearly" }), null);
  assert.equal(choiceProblem(cut, { ...choice, interval: "yearly" }), `${plan.name} isn't offered yearly. Choose monthly or another plan.`);
  assert.doesNotMatch(choiceProblem(cut, { ...choice, interval: "yearly" }), /[\u2010-\u2014-]/);
  const page = src("../src/billing/RenewPlanPage.jsx");
  assert.doesNotMatch(page, /if \(!summary\) return <Note/, "never a dead end page");
  assert.match(page, /choiceProblem\(c, choice\)/);
  assert.match(page, /disabled=\{!c\.paymentsLive \|\| !summary\?\.exact\}/, "Pay is off while the choice can't be priced, or isn't exact yet (D-350)");
});

test("the pay and paid steps take the focus to their heading", () => {
  const page = src("../src/billing/RenewPlanPage.jsx");
  assert.match(page, /if \(step !== "choose"\) stepHeading\.current\?\.focus\(\)/);
  assert.match(page, /<h1 ref=\{stepHeading\} tabIndex=\{-1\}/, "the pay step's heading");
  assert.match(page, /<h1 ref=\{headingRef\} tabIndex=\{-1\}/, "the paid step's heading");
});

test("the phone bar sits above the CRM's tab bar, its strip and the safe area", () => {
  const page = src("../src/billing/RenewPlanPage.jsx");
  assert.match(page, /bottom: "calc\(var\(--pn-bar-h, 0px\) \+ var\(--pn-safe, 0px\) \+ var\(--pn-strip-h, 0px\)\)"/);
  assert.match(page, /env\(safe-area-inset-bottom, 0px\)/);
  assert.doesNotMatch(page, /tw:fixed tw:inset-x-0 tw:bottom-0/);
});

test("Pay now shows the exact automatic payment words against what the server has from the page", () => {
  const panel = src("../src/billing/PaymentsPanel.jsx");
  assert.match(panel, /apSaved !== null && apOn !== apSaved \? \{ onText: autopayConsentText\(true\)/);
  // apSaved follows apSent at both places the page sets it: the loaded status and each change the server took
  assert.match(panel, /apSent\.current = a\.on; setApSaved\(a\.on\);/);
  assert.match(panel, /apSent\.current = apOn; setApSaved\(apOn\);/);
  assert.doesNotMatch(panel, /apOn !== ap\.on/);
});
