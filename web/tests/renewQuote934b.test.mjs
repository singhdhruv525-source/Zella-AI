// CodeAnt on #934 at 6497a1f00 (thread 5006248708 and its nitpicks): a failed Stripe exact total on phones and tablets.
// The bottom bar keeps a short status and Try again (the long words are in the page, above it), and the page reserves
// room for the taller bar, so it never covers content. Try again stays on screen, disabled, while asking again (focus
// is kept), and the summary's credit line says the exact amount is unavailable after a failure, not "getting".
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/renewQuote934b.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { quoteView } from "../src/billing/renewalModel.js";
// quoteView also returns fetchKey and auto (CodeAnt on #934, 5006536336); these checks are about the four below
const core = ({ needsQuote, failed, retrying, words }) => ({ needsQuote, failed, retrying, words });

const PAGE = readFileSync(new URL("../src/billing/RenewPlanPage.jsx", import.meta.url), "utf8");

test("asking again after a failure keeps the failure on screen (retrying), so Try again stays mounted", () => {
  const notExact = { exact: false };
  const k = "apex|monthly";
  assert.deepEqual(core(quoteView(notExact, { for: k, words: "No luck" }, k)), { needsQuote: false, failed: true, retrying: false, words: "No luck" });
  assert.deepEqual(core(quoteView(notExact, { for: k, words: "No luck", retrying: true }, k)), { needsQuote: true, failed: true, retrying: true, words: "No luck" });
  assert.deepEqual(core(quoteView(notExact, null, k)), { needsQuote: true, failed: false, retrying: false, words: null });
  assert.deepEqual(core(quoteView({ exact: true }, null, k)), { needsQuote: false, failed: false, retrying: false, words: null });
});

test("Try again marks the failure as retrying instead of clearing it, and is disabled (not removed) while asking", () => {
  assert.match(PAGE, /const retryQuote = useCallback\(\(\) => \{ setQuote\(\(q\) => \(q \? \{ \.\.\.q, retrying: true \} : q\)\); setQuoteTries\(\(t\) => t \+ 1\); \}, \[\]\)/);
  assert.match(PAGE, /disabled=\{summary\.quoteRetrying\}/);
  assert.match(PAGE, /quoteRetrying: qv\.retrying/);
});

test("after a failure the summary's credit line says the exact amount is unavailable", () => {
  assert.match(PAGE, /summary\.quoteFailed \? "Exact amount unavailable" : "Getting the exact amount"/);
});

test("phones and tablets: the bar has a short status, the long words are in the page, and the page leaves room", () => {
  // the bar's note is short on a failure (its long words are in the page note above the bar)
  assert.match(PAGE, /compact \? "Exact total unavailable\." : summary\.quoteWords/);
  // the page note: phones and tablets only (the Summary card has it on a computer); plain words, the bar's note is the alert
  assert.match(PAGE, /<div className="tw:lg:hidden">\{summary && !summary\.exact && summary\.quoteFailed && <QuoteNote id="renew-quote-page"/);
  // the bar's note is the alert when the exact total failed (a polite status while asking); the page note has no live
  // role, so one alert at a time
  assert.match(PAGE, /role=\{!live \? undefined : failed \? "alert" : "status"\}/);
  // room for the taller bar while the exact total isn't in
  assert.match(PAGE, /summary && !summary\.exact \? "tw:pb-44" : "tw:pb-28"/);
});
