// Scratch only: the redesigned Inbox at 1280 and 1440 (a conversation open in the pane, and the New callback dialog)
// and at 390 (the list, and a conversation opened).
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
      await page.goto(`http://localhost:5190/app/preview/inbox?industry=${ind}&menu=new`, { waitUntil: "networkidle" });
      await page.waitForTimeout(900);
      if (phone) {
        await page.screenshot({ path: `${out}/${ind}-390.png` });
        await page.locator(".crm-row").first().click(); await page.waitForTimeout(700);
        await page.screenshot({ path: `${out}/${ind}-390-open.png` });
        await page.locator('button[aria-haspopup="menu"][aria-label^="Priority"]').click(); await page.waitForTimeout(600);
        await page.screenshot({ path: `${out}/${ind}-390-menu.png` }); await page.keyboard.press("Escape"); await page.waitForTimeout(300);
      } else {
        await page.locator(".ba-inbox-row").first().click(); await page.waitForTimeout(800);
        await page.screenshot({ path: `${out}/${ind}-${w}.png`, fullPage: true });
        if (w === 1280) {
          await page.locator('button[aria-haspopup="menu"][aria-label^="Assigned to"]').click(); await page.waitForTimeout(400);
          await page.screenshot({ path: `${out}/${ind}-1280-menu.png` }); await page.keyboard.press("Escape"); await page.waitForTimeout(200);
        }
        if (w === 1280) { await page.locator(".zt-acts .owner-primary-button").click(); await page.waitForTimeout(700); await page.screenshot({ path: `${out}/${ind}-1280-dialog.png` }); }
      }
      const sw = await page.evaluate(() => document.documentElement.scrollWidth);
      report.push(`${w} ${ind} scrollWidth=${sw}${errors.length ? " errors=" + errors.join("|") : ""}`);
      await ctx.close();
    }
  }
  await browser.close();
  console.log(report.join("\n"));
})();
