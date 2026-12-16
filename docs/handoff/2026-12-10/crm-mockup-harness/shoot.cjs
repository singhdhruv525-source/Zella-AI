// Scratch only: screenshots of the real CRM preview with sample data. node shoot.cjs <outdir> [widths] [industries] [pages]
const { chromium } = require("playwright");
const { setup } = require("./fake.cjs");
const out = process.argv[2];
const widths = (process.argv[3] ?? "390,1280").split(",").map(Number);
const industries = (process.argv[4] ?? "dental,hvac,restaurant,beauty-salon,legal").split(",");
const pages = (process.argv[5] ?? "today,inbox,customers,leads").split(",");
require("fs").mkdirSync(out, { recursive: true });
(async () => {
  const browser = await chromium.launch();
  const report = [];
  for (const w of widths) {
    const phone = w < 768;
    for (const ind of industries) {
      const ctx = await browser.newContext({ viewport: { width: w, height: phone ? 844 : 900 }, deviceScaleFactor: phone ? 2 : 1, hasTouch: phone, isMobile: phone, reducedMotion: "reduce", timezoneId: "America/New_York" });
      const page = await ctx.newPage();
      const errors = [];
      page.on("pageerror", (e) => errors.push(e.message));
      await setup(page, ind);
      for (const p of pages) {
        await page.goto(`http://localhost:5190/app/preview/${p}?industry=${ind}&menu=new`, { waitUntil: "networkidle" });
        await page.waitForTimeout(900);
        const scrollW = await page.evaluate(() => document.documentElement.scrollWidth);
        report.push(`${w} ${ind} ${p} scrollWidth=${scrollW}${scrollW > w ? " SIDEWAYS" : ""}${errors.length ? " errors=" + errors.join("|") : ""}`);
        await page.screenshot({ path: `${out}/${ind}-${p}-${w}.png`, fullPage: !phone });
        if (phone) {
          const list = await page.$(".crm-list, .ba-inbox-list");
          if (list) { await list.evaluate((el) => window.scrollTo(0, el.getBoundingClientRect().top + window.scrollY - 260)); await page.waitForTimeout(500); await page.screenshot({ path: `${out}/${ind}-${p}-${w}-list.png` }); await page.evaluate(() => window.scrollTo(0, 0)); }
        }
        if (phone && process.env.TAP) {
          const sel = { today: ".crm-row", inbox: ".crm-row, .ba-inbox-row", customers: ".crm-row", leads: ".crm-row" }[p];
          const el = sel && (await page.$(sel));
          if (el) { await el.click(); await page.waitForTimeout(700); await page.screenshot({ path: `${out}/${ind}-${p}-${w}-tap.png` }); await page.keyboard.press("Escape"); await page.waitForTimeout(400); }
        }
      }
      await ctx.close();
    }
  }
  await browser.close();
  console.log(report.join("\n"));
})();
