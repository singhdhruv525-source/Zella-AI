// Scratch only: desktop shots of the redesigned Today (1280 and 1440), with the drawer, the dialog and More open.
const { chromium } = require("playwright");
const { setup } = require("./fake.cjs");
const out = process.argv[2];
const industries = (process.argv[3] ?? "dental,hvac,restaurant,beauty-salon,legal").split(",");
require("fs").mkdirSync(out, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const report = [];
  for (const ind of industries) {
    for (const w of [1280, 1440]) {
      const ctx = await browser.newContext({ viewport: { width: w, height: 900 }, reducedMotion: "reduce", timezoneId: "America/New_York" });
      const page = await ctx.newPage();
      const errors = [];
      page.on("pageerror", (e) => errors.push(e.message));
      await setup(page, ind);
      await page.goto(`http://localhost:5190/app/preview/today?industry=${ind}&menu=new`, { waitUntil: "networkidle" });
      await page.waitForTimeout(900);
      const sw = await page.evaluate(() => document.documentElement.scrollWidth);
      report.push(`${w} ${ind} scrollWidth=${sw}${errors.length ? " errors=" + errors.join("|") : ""}`);
      await page.screenshot({ path: `${out}/${ind}-${w}.png`, fullPage: true });
      if (w === 1280) {
        const row = page.locator(".td-row-open").first();
        if (await row.count()) { await row.click(); await page.waitForTimeout(600); await page.screenshot({ path: `${out}/${ind}-${w}-drawer.png` }); await page.keyboard.press("Escape"); await page.waitForTimeout(300); }
        const more = page.locator(".crm-band .bd-manage-menu > button");
        if (await more.count()) { await more.click(); await page.waitForTimeout(300); await page.screenshot({ path: `${out}/${ind}-${w}-more.png`, clip: { x: 240, y: 60, width: 1040, height: 380 } }); await page.keyboard.press("Escape"); }
        const prim = page.locator(".crm-band .owner-primary-button");
        if (await prim.count()) { await prim.click(); await page.waitForTimeout(700); await page.screenshot({ path: `${out}/${ind}-${w}-dialog.png` }); await page.keyboard.press("Escape"); }
      }
      await ctx.close();
    }
  }
  await browser.close();
  console.log(report.join("\n"));
})();
