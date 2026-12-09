// Test only: the CRM's Calls page, its own page again (owner, 9 Dec 2026, D-274), in the page system, in a real browser
// against the development preview (/app/preview/calls?industry=<slug>&menu=new) with every Supabase read answered by
// invented sample data (crm-today-fake.cjs). Nothing reaches a database and nothing is sent.
//
// Run the web app's dev server with web/.env.local pointing VITE_SUPABASE_URL at https://zzpreviewonly00.supabase.co,
// then:  APP_URL=http://localhost:5190 node tests/browser/crm-calls.cjs
//
// Checks: the band and its filter tabs in the family's order (field service opens on Missed); WAI-ARIA tabs; a call opens
// in the right-side drawer with its summary and transcript, Escape closes it and focus goes back to the row; on a phone
// the list rows and the sheet; Today's Missed calls figure opens Calls on Missed; no sideways scroll.
const { chromium } = require(process.env.PLAYWRIGHT ?? "/opt/node22/lib/node_modules/playwright");
const { setup } = require("./crm-today-fake.cjs");
const APP = process.env.APP_URL ?? "http://localhost:5190";
let pass = 0, fail = 0;
const check = (name, ok, detail = "") => { console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ": " + detail : ""}`); if (ok) pass++; else fail++; };

async function open(browser, industry, width, path = "calls") {
  const phone = width < 768;
  const ctx = await browser.newContext({ viewport: { width, height: phone ? 844 : 900 }, isMobile: phone, hasTouch: phone, reducedMotion: "reduce", timezoneId: "America/New_York" });
  const page = await ctx.newPage();
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await setup(page, industry);
  await page.goto(`${APP}/app/preview/${path}?industry=${industry}&menu=new`, { waitUntil: "networkidle" });
  await page.waitForTimeout(800);
  return { ctx, page, errors };
}
const selectedTab = (page) => page.locator('[role="tablist"][aria-label="Call filter"] [role="tab"][aria-selected="true"] .zt-pill').evaluate((e) => e.childNodes[0]?.textContent?.trim());

(async () => {
  const browser = await chromium.launch();
  for (const [industry, first] of [["hvac", "Missed"], ["dental", "All"], ["legal", "All"]]) {
    for (const width of [1280, 390]) {
      const { ctx, page, errors } = await open(browser, industry, width);
      const name = `${industry} ${width}`;
      check(`${name}: the header is the band`, (await page.locator(".zt-band").count()) === 1);
      check(`${name}: Calls opens on the family's first tab`, (await selectedTab(page)) === first, await selectedTab(page));
      const tabs = page.locator('[role="tablist"][aria-label="Call filter"] [role="tab"]');
      check(`${name}: six filters`, (await tabs.count()) === 6);
      await tabs.first().focus(); await page.keyboard.press("ArrowRight"); await page.waitForTimeout(300);
      check(`${name}: Arrow Right selects the next filter`, (await tabs.nth(1).getAttribute("aria-selected")) === "true");
      await page.keyboard.press("Home"); await page.waitForTimeout(500);
      const opener = page.locator(width > 768 ? ".td-row-open" : ".crm-row").first();
      check(`${name}: the calls are listed`, (await opener.count()) === 1);
      await opener.focus(); await page.keyboard.press("Enter"); await page.waitForTimeout(700);
      const dialog = page.locator('[role="dialog"][aria-modal="true"]').filter({ hasText: "Transcript" });
      check(`${name}: a call opens with its transcript`, (await dialog.count()) === 1);
      if (width > 768) check(`${name}: on desktop it is the right-side drawer`, (await page.locator(".zp.zp-side.crm-drawer").count()) === 1);
      // the owner, 9 Dec 2026: no plain selects; the outcome and the owner are picker chips (menu buttons)
      check(`${name}: no plain selects in the call`, (await dialog.locator("select").count()) === 0, String(await dialog.locator("select").count()));
      check(`${name}: What happened? and Assigned to are picker chips`, (await dialog.locator('button[aria-haspopup="menu"][aria-label^="What happened?"]').count()) === 1
        && (await dialog.locator('button[aria-haspopup="menu"][aria-label^="Assigned to"]').count()) === 1);
      if (width < 768) {
        // on a phone the chip's choices open in a sheet above the call's own sheet, on top
        await dialog.locator('button[aria-haspopup="menu"][aria-label^="What happened?"]').click(); await page.waitForTimeout(500);
        const onTop = await page.evaluate(() => { const m = document.querySelector('.zpk-sheet [role="menuitemradio"]'); if (!m) return false;
          const r = m.getBoundingClientRect(); const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2); return Boolean(hit && m.contains(hit)); });
        check(`${name}: the outcome choices open on top of the call`, onTop);
        await page.keyboard.press("Escape"); await page.waitForTimeout(400);
      }
      await page.keyboard.press("Escape"); await page.waitForTimeout(500);
      check(`${name}: Escape closes it`, (await dialog.count()) === 0);
      check(`${name}: focus goes back to the row`, await opener.evaluate((el) => el === document.activeElement));
      const side = await page.evaluate(() => document.documentElement.scrollWidth);
      check(`${name}: no sideways scroll`, side <= width, String(side));
      check(`${name}: no page errors`, errors.length === 0, errors.join(" | "));
      await ctx.close();
    }
  }
  // Today's Missed calls figure opens Calls on Missed
  {
    const { ctx, page } = await open(browser, "dental", 1280, "today");
    await page.locator('.crm-figures button[aria-label^="Missed calls"]').click(); await page.waitForTimeout(900);
    check("dental: Today's Missed calls opens Calls", page.url().includes("/calls"), page.url());
    check("dental: on the Missed tab", (await selectedTab(page)) === "Missed", await selectedTab(page).catch(() => "none"));
    await ctx.close();
  }
  await browser.close();
  console.log(`${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})();
