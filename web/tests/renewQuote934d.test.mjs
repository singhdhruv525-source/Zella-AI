// CodeAnt on #934 at 36c692045 (thread 5006536336 and two nitpicks): Stripe's exact total (D-350).
// - A quote that arrives already past its valid_until (or runs out while the page still needs one) is asked for again:
//   the fetch is keyed on the expiry, not only on the needsQuote boolean, so it fires again.
// - Only one automatic ask per expiry: a quote that comes back already expired again is a failure, with Try again.
// - After PRICE_CHANGED sends the owner back, focus moves to the changed-total alert.
// - On a phone only one Try again shows (in the bar; the page note above it has the words only).
// Pure and source checks with a fixed clock: nothing calls a server.
//   cd web && node --test tests/renewQuote934d.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { quoteView } from "../src/billing/renewalModel.js";

const PAGE = readFileSync(new URL("../src/billing/RenewPlanPage.jsx", import.meta.url), "utf8");
const NOW = Date.parse("2026-12-21T18:00:00Z");
const k = "apex|monthly";
const expired = { tier: "apex", interval: "monthly", total_minor: 10110, unused_credit_minor: 4790, valid_until: "2026-12-21T17:59:00Z" };
const fresh = { ...expired, valid_until: "2026-12-21T18:10:00Z" };

test("an expired quote asks again once, with a fetch key that differs from the first ask", () => {
  const first = quoteView({ exact: false }, null, k, NOW);
  assert.equal(first.needsQuote, true);
  const again = quoteView({ exact: false }, { for: k, quote: expired }, k, NOW);
  assert.deepEqual([again.needsQuote, again.failed], [true, false]);
  assert.ok(again.fetchKey, "an expired quote carries a fetch key");
  assert.notEqual(again.fetchKey, first.fetchKey, "so the fetch effect fires again");
  assert.equal(again.auto, 1, "the next quote is marked as the automatic ask");
});

test("a quote that is already expired after the automatic ask is a failure with Try again, not Getting forever", () => {
  const v = quoteView({ exact: false }, { for: k, quote: expired, auto: 1 }, k, NOW);
  assert.deepEqual([v.needsQuote, v.failed], [false, true]);
  assert.match(v.words, /You weren't charged/);
  // Try again asks again (a person's ask: the automatic count starts over)
  const r = quoteView({ exact: false }, { for: k, quote: expired, auto: 1, retrying: true }, k, NOW);
  assert.deepEqual([r.needsQuote, r.failed, r.retrying, r.auto], [true, true, true, 0]);
});

test("a quote that runs out later asks again, keyed on that expiry", () => {
  const later = Date.parse("2026-12-21T18:11:00Z");
  const v = quoteView({ exact: false }, { for: k, quote: fresh }, k, later);
  assert.deepEqual([v.needsQuote, v.failed, v.auto], [true, false, 1]);
  assert.match(v.fetchKey, /2026-12-21T18:10:00Z/);
});

test("the fetch effect depends on the fetch key and stores the automatic count", () => {
  assert.match(PAGE, /qv\.fetchKey|quoteFetchKey/);
  assert.match(PAGE, /auto: *quoteAuto|auto: qv\.auto/);
});

test("after PRICE_CHANGED, focus moves to the changed-total alert", () => {
  assert.match(PAGE, /priceAlert/);
  assert.match(PAGE, /priceAlert\.current\?\.focus\(\)/);
  assert.match(PAGE, /ref=\{priceAlert\}[^>]*tabIndex=\{-1\}|tabIndex=\{-1\}[^>]*ref=\{priceAlert\}/);
});

test("on a phone only the bar has Try again; the page note has the words only", () => {
  const page = PAGE.match(/<QuoteNote id="renew-quote-page"[^>]*\/>/);
  assert.ok(page, "the page note is there");
  assert.doesNotMatch(page[0], /onRetry/);
  assert.match(PAGE, /<QuoteNote id="renew-quote-bar"[^>]*onRetry=\{retryQuote\}/);
});
