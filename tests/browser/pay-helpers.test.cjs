// The payment browser checks' axe helper (tests/browser/pay-helpers.cjs): axe runs only once the page's CSS
// transitions and finite animations have ended, so a button still fading in or out of its hover or focus color is never
// measured halfway (a flaky color-contrast finding on .ba-btn.sm, reviewer on #702). Local Chromium, no network.
//   AXE=/path/to/axe.min.js node --test tests/browser/pay-helpers.test.cjs
const test = require("node:test");
const assert = require("node:assert/strict");
const { chromium } = require("playwright");
const { loadAxe } = require("./axe.cjs");
const { axeCard } = require("./pay-helpers.cjs");

const PAGE = `<!doctype html><html lang="en"><head><title>t</title><style>
  body { background: #fff; }
  .ba-btn { color: #c8c8c8; background: #fff; border: 1px solid #333; transition: color 1500ms linear; }
  .ba-btn.on { color: #111; }
  .spin { width: 10px; height: 10px; animation: r 1s linear infinite; } @keyframes r { to { transform: rotate(1turn); } }
</style></head><body><main class="ba-content"><h1>Card</h1><span class="spin" aria-hidden="true"></span>
  <button type="button" class="ba-btn sm">Pay now</button></main></body></html>`;

test("axe waits for a button's color transition to end (and never for an endless spinner)", async () => {
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage();
    await page.setContent(PAGE);
    // the button starts its 1.5 second change from a faint color to a dark one: halfway it fails AA
    await page.evaluate(() => { document.querySelector(".ba-btn").getBoundingClientRect(); document.querySelector(".ba-btn").classList.add("on"); });
    const t0 = Date.now();
    const found = await axeCard(page, loadAxe());
    assert.deepEqual(found, [], "measured after the transition, never halfway");
    assert.ok(Date.now() - t0 < 6000, "the endless spinner is not waited for");
  } finally { await browser.close(); }
});
