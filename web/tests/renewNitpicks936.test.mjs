// CodeAnt on PR 936 (the Renew plan page nitpicks, D-350):
// - the price-changed alert takes focus once per price-changed episode, not again when the owner picks another plan
//   and comes back to the one whose total moved;
// - the Summary's unused-time line uses daysWords ("1 day");
// - the comments about which note is announced say what the code does: the failed compact bar note is the alert, the
//   phone page note has no live role.
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/renewNitpicks936.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { focusPriceAlert } from "../src/billing/renewalModel.js";

const PAGE = readFileSync(new URL("../src/billing/RenewPlanPage.jsx", import.meta.url), "utf8");
const T934 = readFileSync(new URL("./renewQuote934.test.mjs", import.meta.url), "utf8");
const T934B = readFileSync(new URL("./renewQuote934b.test.mjs", import.meta.url), "utf8");

test("the alert takes focus once per price-changed episode", () => {
  // shown for episode 1, nothing focused yet: focus
  assert.equal(focusPriceAlert({ shown: true, episode: 1, focused: null }), true);
  // the owner picked another plan and came back: still episode 1, already focused: no focus
  assert.equal(focusPriceAlert({ shown: true, episode: 1, focused: 1 }), false);
  // not on screen: never
  assert.equal(focusPriceAlert({ shown: false, episode: 2, focused: 1 }), false);
  // a new PRICE_CHANGED (episode 2), even for the same plan: focus again
  assert.equal(focusPriceAlert({ shown: true, episode: 2, focused: 1 }), true);
  // no episode yet
  assert.equal(focusPriceAlert({ shown: true, episode: 0, focused: null }), false);
});

test("the page counts episodes and remembers the one it focused", () => {
  assert.match(PAGE, /setPriceEpisode\(\(n\) => n \+ 1\)/, "each PRICE_CHANGED starts a new episode");
  assert.match(PAGE, /const priceFocused = useRef\(null\)/);
  assert.match(PAGE, /focusPriceAlert\(\{ shown: priceShown, episode: priceEpisode, focused: priceFocused\.current \}\)/);
  assert.match(PAGE, /priceFocused\.current = priceEpisode/);
});

test("the Summary's unused-time line uses daysWords", () => {
  assert.doesNotMatch(PAGE, /creditDays === 1 \? "day" : "days"/);
  assert.match(PAGE, /Unused time of \{currentName\}\{creditDays \? ` \(\$\{daysWords\(creditDays\)\}\)` : ""\}/);
});

test("the comments say what the code does: the failed bar note is the alert, the page note has no live role", () => {
  assert.doesNotMatch(PAGE, /the page note\s*\n?\s*(\/\/ )?above the bar has the long words and is the alert/);
  assert.doesNotMatch(T934, /the page and Summary notes are the alert; the compact bar note is a polite status/);
  assert.doesNotMatch(T934B, /the bar's note is a polite status \(the page note is the alert\)/);
});
