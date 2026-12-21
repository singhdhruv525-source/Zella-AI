// The Renew plan page (settings/billing/renew; owner approved the screen 21 Dec 2026): the server's answer read into
// each state, the total the server will charge, the "I agree" words, Custom at its agreed amount only, owner only, and
// consent before automatic payment changes. Pure, local: nothing calls a server.
//   cd web && node --test tests/renewPlanPage.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { consentText } from "../supabase/functions/_shared/paymentConsent.js";
import { addonCodes, addonRows, canRenew, changeOf, firstChoice, plainName, readCheckout, renewalAsPayment, renewalConsent, summaryOf, usd, yearlySaving } from "../src/billing/renewalModel.js";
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
  assert.equal(summaryOf(c, apex).totalMinor, 109900 + 3900);
  assert.deepEqual(addonCodes(c, apex), ["extra_location"]);
});

test("the add-ons: a switch for what can be added, one line for what the plan includes", () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  const { paid, included } = addonRows(c, "nova");
  assert.ok(paid.every((a) => Number.isSafeInteger(a.monthly) && a.monthly > 0));
  assert.deepEqual(included.map((a) => a.code), ["call_recordings", "website_google_leads", "follow_up_plus_pack"]);
  assert.match(PAGE, /Included in \{summary\.plan\.name\}: \{included\.map\(\(a\) => a\.name\)\.join\(", "\)\}/);
  assert.match(PAGE, /<Switch id=\{id\} checked=\{on\}/);
  // the price list's hyphens never reach the screen
  assert.equal(plainName("Follow-up Plus"), "Follow up Plus");
  assert.equal(plainName("Toll-free number"), "Toll free number");
});

test("the words when it starts come from the server's dates; a bigger or smaller plan is named as such", () => {
  const c = readCheckout(RENEW_SCENARIOS.renew);
  assert.equal(changeOf(c, c.plans.find((p) => p.tier === "nova")), "same");
  assert.equal(changeOf(c, c.plans.find((p) => p.tier === "apex")), "upgrade");
  assert.equal(changeOf(c, c.plans.find((p) => p.tier === "core")), "downgrade");
  assert.equal(c.periodStart, RENEW_SCENARIOS.renew.period_start);
  // no credit or proration is worked out in the browser: the server alone prices a change
  assert.doesNotMatch(MODEL + PAGE, /prorat|DAYS_LEFT|PERIOD_DAYS|credit_minor/i);
});

test("the I agree words are the server's own: the total today, nothing that recurs", () => {
  assert.equal(renewalConsent(52400), consentText({ kind: "plan", todayMinor: 52400, autopay: false }));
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
  assert.match(PAGE, /\{!c\.custom && yearlyOffered && monthlyOffered && \(/);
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

test("changing automatic payment needs the tick, and says honestly it isn't available yet", () => {
  // the change button stays off until the box is ticked; the safe choice comes first and keeps focus
  assert.match(PAGE, /disabled=\{!ok \|\| busy\} onClick=\{go\}/);
  assert.match(PAGE, /onClick=\{\(\) => close\(false\)\} autoFocus/);
  assert.match(PAGE, /Changing automatic payment here isn't available yet\. Nothing was changed\./);
  // the client says so too until the server records the consent (D-329): never a pretend success
  const api = src("../src/billing/billingApi.js");
  assert.match(api, /autopayChangeWithConsent: async \(\) => \{ throw Object\.assign\(new Error\("NOT_AVAILABLE_YET"\)/);
});

test("the payment's status from the server: paid, still confirming, or not taken (pay again)", () => {
  assert.deepEqual(renewalAsPayment({ status: "paid" }), { payment: { status: "confirmed" } });
  assert.deepEqual(renewalAsPayment({ status: "pending" }), { payment: { status: "waiting", reason: "processing" } });
  assert.deepEqual(renewalAsPayment(null), { payment: { status: "waiting", reason: "processing" } });
  assert.deepEqual(renewalAsPayment({ status: "failed" }), { payment: { status: "waiting", checkout_available: true }, stopped: "not_taken" });
  // a failed checkout is over: paying again starts a new one with a new key
  assert.match(PAGE, /if \(out\.stopped\) key\.current = newKey\(\);/);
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
