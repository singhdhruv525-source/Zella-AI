// CodeAnt on #934 (threads 5005962713, 5005953712, 5005953728 and the effect deps nitpick): the Renew plan page's
// Stripe exact total. A failed quote can be tried again, says so assertively, and the getting / failed words are shown on
// phones and tablets too, tied to the disabled Pay. Pure and source checks: nothing calls a server.
//   cd web && node --test tests/renewQuote934.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { quoteView } from "../src/billing/renewalModel.js";
// quoteView also returns fetchKey and auto (CodeAnt on #934, 5006536336); these checks are about the four below
const core = ({ needsQuote, failed, retrying, words }) => ({ needsQuote, failed, retrying, words });

const PAGE = readFileSync(new URL("../src/billing/RenewPlanPage.jsx", import.meta.url), "utf8");

test("the quote's state: asking, failed (with its words), or in hand; a failure never blocks asking again", () => {
  const notExact = { exact: false };
  assert.deepEqual(core(quoteView(notExact, null, "apex|monthly")), { needsQuote: true, failed: false, retrying: false, words: null });
  assert.deepEqual(core(quoteView(notExact, { for: "apex|monthly", words: "No luck" }, "apex|monthly")), { needsQuote: false, failed: true, retrying: false, words: "No luck" });
  // a failure for another choice is not this choice's: ask
  assert.deepEqual(core(quoteView(notExact, { for: "apex|yearly", words: "No luck" }, "apex|monthly")), { needsQuote: true, failed: false, retrying: false, words: null });
  // exact (no credit, or the quote is in): nothing to ask
  assert.deepEqual(core(quoteView({ exact: true }, null, "core|monthly")), { needsQuote: false, failed: false, retrying: false, words: null });
  assert.deepEqual(core(quoteView(null, null, null)), { needsQuote: false, failed: false, retrying: false, words: null });
});

test("a failed quote has Try again, which asks Stripe again", () => {
  // 934b: Try again keeps the failure shown (retrying) instead of clearing it
  assert.match(PAGE, /const retryQuote = useCallback\(\(\) => \{ setQuote\(\(q\) => \(q \? \{ \.\.\.q, retrying: true \} : q\)\); setQuoteTries\(\(t\) => t \+ 1\); \}, \[\]\)/);
  assert.match(PAGE, /quoteTries\]\);/, "the quote effect runs again on each try");
  assert.match(PAGE, /onRetryQuote=\{retryQuote\}/);
});

test("the failure is said assertively (role alert); while asking it is a polite status", () => {
  // the failed Summary note and the failed compact bar note are the alert, a polite status while asking; the phone page
  // note has no live role (live false)
  assert.match(PAGE, /role=\{!live \? undefined : failed \? "alert" : "status"\}/);
  assert.match(PAGE, /<QuoteNote[^>]*id="renew-quote-summary"/);
});

test("phones and tablets: the getting / failed words are in the bottom bar, tied to the disabled Pay", () => {
  assert.match(PAGE, /<QuoteNote[^>]*id="renew-quote-bar"/);
  assert.match(PAGE, /aria-describedby=\{summary && !summary\.exact \? "renew-quote-bar" : undefined\}/);
  assert.match(PAGE, /aria-describedby=\{summary\.exact \? undefined : "renew-quote-summary"\}/);
  // the bar never shows a total that isn't Stripe's yet
  assert.match(PAGE, /summary\.exact \? usd\(summary\.totalMinor\) : "–"/);
});

test("the quote effect depends on the tier and interval, not the choice object", () => {
  const effect = PAGE.slice(PAGE.indexOf("api.renewalQuote(") - 400, PAGE.indexOf("api.renewalQuote(") + 600);
  assert.match(effect, /api\.renewalQuote\(businessId, quoteTier, quoteInterval\)/);
  assert.match(effect, /\[needsQuote, quoteFetchKey, quoteAuto, api, businessId, quoteKey, quoteTier, quoteInterval, quoteTries\]\);/);
  assert.doesNotMatch(effect, /, choice\]\);/);
});
