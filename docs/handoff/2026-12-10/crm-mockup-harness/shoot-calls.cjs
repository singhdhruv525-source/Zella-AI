// Scratch only: the Calls page at 1280 and 1440 (full page, and a call open in the right-side drawer) and at 390 (the
// list, and a call opened in the sheet).
const { chromium } = require("playwright");
const { setup } = require("./fake.cjs");
const out = process.argv[2];
const industries = (process.argv[3] ?? "dental,hvac,restaurant,beauty-salon,legal").split(",");
require("fs").mkdirSync(out, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const report = [];
  for (const ind of industries) {
    for (const w of [1280, 1440, 390]) {
      const phone = w < 768;
      const ctx = await browser.newContext({ viewport: { width: w, height: phone ? 844 : 900 }, deviceScaleFactor: phone ? 2 : 1, isMobile: phone, hasTouch: phone, reducedMotion: "reduce", timezoneId: "America/New_York" });
      const page = await ctx.newPage();
      const errors = [];
      page.on("pageerror", (e) => errors.push(e.message));
      await setup(page, ind);
      await page.goto(`http://localhost:5190/app/preview/calls?industry=${ind}&menu=new`, { waitUntil: "networkidle" });
      await page.waitForTimeout(900);
      await page.screenshot({ path: `${out}/${ind}-${w}.png`, fullPage: !phone });
      const opener = page.locator(phone ? ".crm-row" : ".td-row-open").first();
      if (await opener.count()) {
        await opener.click(); await page.waitForTimeout(900); await page.screenshot({ path: `${out}/${ind}-${w}-open.png` });
        const chip = page.locator('[role="dialog"] button[aria-haspopup="menu"][aria-label^="What happened?"]').first();
        if (await chip.count()) { await chip.scrollIntoViewIfNeeded(); await chip.click(); await page.waitForTimeout(700); await page.screenshot({ path: `${out}/${ind}-${w}-menu.png` }); }
      }
      const sw = await page.evaluate(() => document.documentElement.scrollWidth);
      report.push(`${w} ${ind} scrollWidth=${sw}${errors.length ? " errors=" + errors.join("|") : ""}`);
      await ctx.close();
    }
  }
  await browser.close();
  console.log(report.join("\n"));
})();
