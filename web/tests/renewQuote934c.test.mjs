// CodeAnt on #934 at 5c3164300 (threads 5006435570 and 5006435582, and two nitpicks): Stripe's exact total (D-350).
// - When the total moved at Pay (PRICE_CHANGED), the choose step says so with the new total, and the owner agrees again.
// - A quote that doesn't pass the checks counts as a failure (Try again shows), never "Getting" forever.
// - A quote past its valid_until is no quote: it is asked for again, so Pay is never on with an old figure.
// - The phone bar's outer element holds a div, so it is a div itself.
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/renewQuote934c.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { quoteFor, quoteView, priceChangedWords } from "../src/billing/renewalModel.js";

const PAGE = readFileSync(new URL("../src/billing/RenewPlanPage.jsx", import.meta.url), "utf8");
const NOW = Date.parse("2026-12-21T18:00:00Z");
const choice = { tier: "apex", interval: "monthly" };
const k = "apex|monthly";
const good = { tier: "apex", interval: "monthly", total_minor: 10110, unused_credit_minor: 4790, valid_until: "2026-12-21T18:10:00Z" };

test("an invalid quote for this choice is a failure, with words and Try again, not Getting forever", () => {
  const bad = { ...good, total_minor: -1 };
  const v = quoteView({ exact: false }, { for: k, quote: bad }, k, NOW);
  assert.equal(v.failed, true);
  assert.equal(v.needsQuote, false);
  assert.match(v.words, /couldn't get the exact total/);
  // Try again on it asks again (retrying), keeping the failure shown
  const r = quoteView({ exact: false }, { for: k, quote: bad, retrying: true }, k, NOW);
  assert.deepEqual([r.failed, r.needsQuote, r.retrying], [true, true, true]);
  // a quote for another plan or interval is not this choice's failure: this choice asks
  assert.equal(quoteView({ exact: false }, { for: "nova|monthly", quote: bad }, k, NOW).needsQuote, true);
});

test("a quote past its valid_until is no quote: it is asked for again and the total is not exact", () => {
  assert.equal(quoteFor(good, choice, NOW), good);
  assert.equal(quoteFor(good, choice, Date.parse("2026-12-21T18:10:00Z")), null);
  const v = quoteView({ exact: false }, { for: k, quote: good }, k, Date.parse("2026-12-21T18:11:00Z"));
  assert.deepEqual([v.needsQuote, v.failed], [true, false]);
  // a valid one needs nothing more
  assert.deepEqual([quoteView({ exact: true }, { for: k, quote: good }, k, NOW).needsQuote], [false]);
});

test("the page re-renders when the quote runs out, so Pay turns off and the total is asked for again", () => {
  assert.match(PAGE, /valid_until/);
  assert.match(PAGE, /setClock\(/);
});

test("a moved total at Pay is explained on the choose step with the new total", () => {
  assert.equal(priceChangedWords(12345), "The total changed to $123.45. Please check it and agree again.");
  assert.equal(priceChangedWords(null), null);
  assert.match(PAGE, /setPriceChanged\(/);
  assert.match(PAGE, /priceChangedWords\(summary\.totalMinor\)/);
});

test("the phone bar's outer element is a div (it holds the note's div)", () => {
  assert.doesNotMatch(PAGE, /<span className="tw:grid tw:min-w-0 tw:gap-1">/);
  assert.match(PAGE, /<div className="tw:grid tw:min-w-0 tw:gap-1">/);
});
