// The three CodeAnt nitpicks left on #934 (merged), for the Renew plan page (D-350):
// - "1 day" is singular in the unused-time note;
// - on a phone the bar's short note (the one with Try again) is the live alert when the exact total failed, and the
//   long words above the bar are plain text, so it is announced once;
// - focus moves to the price-changed alert when it appears, also when Stripe's exact total arrives after the owner
//   was sent back to choose.
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/renewNitpicks934e.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { daysWords, priceAlertShown } from "../src/billing/renewalModel.js";

const PAGE = readFileSync(new URL("../src/billing/RenewPlanPage.jsx", import.meta.url), "utf8");

test("the unused time reads 1 day, never 1 days", () => {
  assert.equal(daysWords(1), "1 day");
  assert.equal(daysWords(2), "2 days");
  assert.equal(daysWords(30), "30 days");
  assert.doesNotMatch(PAGE, /\(\$\{creditDays\} days\)/);
  assert.match(PAGE, /daysWords\(creditDays\)/);
});

test("on a phone the bar's failed note is the live alert, and the words above it are not announced twice", () => {
  const note = PAGE.slice(PAGE.indexOf("function QuoteNote"), PAGE.indexOf("function Summary"));
  assert.match(note, /live = true/);
  assert.match(note, /role=\{!live \? undefined : failed \? "alert" : "status"\}/);
  assert.match(PAGE, /<QuoteNote id="renew-quote-page" summary=\{summary\} live=\{false\} \/>/);
});

test("focus goes to the price-changed alert once it is actually on screen", () => {
  const base = { step: "choose", priceChanged: "nova|yearly", quoteKey: "nova|yearly", exact: true };
  assert.equal(priceAlertShown(base), true);
  // still asking Stripe for the exact total: the alert isn't on screen yet, so there's nothing to focus
  assert.equal(priceAlertShown({ ...base, exact: false }), false);
  assert.equal(priceAlertShown({ ...base, step: "pay" }), false);
  assert.equal(priceAlertShown({ ...base, quoteKey: "apex|yearly" }), false);
  assert.equal(priceAlertShown({ ...base, priceChanged: null }), false);
  assert.match(PAGE, /priceAlertShown\(\{ step, priceChanged, quoteKey, exact: Boolean\(summary\?\.exact\) \}\)/);
  assert.doesNotMatch(PAGE, /const priceShown = step === "choose" && priceChanged != null;/);
});
