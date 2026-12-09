// Test only: the redesigned CRM Inbox (batch 1) in a real browser, in the CRM page system, against the development
// preview (/app/preview/inbox?industry=<slug>&menu=new) with every Supabase read answered by invented sample data
// (crm-today-fake.cjs). Nothing reaches a database and nothing is sent.
//
// Run the web app's dev server with web/.env.local pointing VITE_SUPABASE_URL at https://zzpreviewonly00.supabase.co,
// then:  APP_URL=http://localhost:5190 node tests/browser/crm-inbox.cjs
//
// Checks, at 1280 and 390: the band with one primary action (New callback); the filters as the band's tab row in the
// family's order (WAI-ARIA tabs, arrows select, only Unread carries a count); the toolbar's links to the Inbox's other
// pages; a conversation opens in the pane (desktop) or on its own (phone); New callback opens the pop-up dialog, Escape
// closes it and focus goes back to the button; no sideways scroll.
const { chromium } = require(process.env.PLAYWRIGHT ?? "/opt/node22/lib/node_modules/playwright");
const { setup } = require("./crm-today-fake.cjs");
const APP = process.env.APP_URL ?? "http://localhost:5190";
let pass = 0, fail = 0;
const check = (name, ok, detail = "") => { console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? ": " + detail : ""}`); if (ok) pass++; else fail++; };

async function open(browser, industry, width) {
  const phone = width < 768;
  const ctx = await browser.newContext({ viewport: { width, height: phone ? 844 : 900 }, isMobile: phone, hasTouch: phone, reducedMotion: "reduce", timezoneId: "America/New_York" });
  const page = await ctx.newPage();
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await setup(page, industry);
  await page.goto(`${APP}/app/preview/inbox?industry=${industry}&menu=new`, { waitUntil: "networkidle" });
  await page.waitForTimeout(800);
  return { ctx, page, errors };
}

const FIRST = { hvac: "Missed calls", dental: "Needs a person", restaurant: "Texts", legal: "Email" };

(async () => {
  const browser = await chromium.launch();
  for (const industry of ["hvac", "dental", "restaurant", "legal"]) {
    for (const width of [1280, 390]) {
      const { ctx, page, errors } = await open(browser, industry, width);
      const name = `${industry} ${width}`;
      check(`${name}: the header is the band`, (await page.locator(".zt-band").count()) === 1);
      const list = page.locator('[role="tablist"][aria-label="Inbox filter"]');
      check(`${name}: the filters are a tab list`, (await list.count()) === 1);
      const labels = await list.locator('[role="tab"] .zt-pill').evaluateAll((els) => els.map((e) => e.childNodes[0]?.textContent?.trim()));
      check(`${name}: All, Unread, then the family's first channel`, labels[0] === "All" && labels[1] === "Unread" && labels[2] === FIRST[industry], labels.join(", "));
      check(`${name}: only Unread carries a count`, (await list.locator(".zt-badge").count()) <= 1);
      const tabs = list.locator('[role="tab"]');
      await tabs.first().focus();
      await page.keyboard.press("ArrowRight");
      check(`${name}: Arrow Right selects the next filter`, (await tabs.nth(1).getAttribute("aria-selected")) === "true");
      await page.keyboard.press("Home");
      await page.waitForTimeout(400);
      if (width > 768) {
        check(`${name}: one primary action in the band`, (await page.locator(".zt-acts .owner-primary-button").count()) === 1);
        check(`${name}: the toolbar links the Inbox's other pages`, (await page.locator(".crm-toolbar").getByText("Callbacks").count()) === 1);
        await page.locator(".ba-inbox-row").first().click();
        await page.waitForTimeout(500);
        check(`${name}: a conversation opens in the pane`, (await page.locator(".ba-inbox-detail .ba-inbox-pane").count()) === 1);
        const btn = page.locator(".zt-acts .owner-primary-button");
        await btn.focus(); await page.keyboard.press("Enter"); await page.waitForTimeout(500);
        check(`${name}: New callback opens the pop-up dialog`, (await page.locator('.zp[role="dialog"]').count()) === 1);
        await page.keyboard.press("Escape"); await page.waitForTimeout(400);
        check(`${name}: Escape closes it`, (await page.locator('.zp[role="dialog"]').count()) === 0);
        check(`${name}: focus goes back to New callback`, await btn.evaluate((el) => el === document.activeElement));
      } else {
        await page.locator(".crm-row").first().click();
        await page.waitForTimeout(500);
        check(`${name}: a tap opens the conversation`, (await page.locator(".ba-inbox-pane").count()) === 1);
      }
      const side = await page.evaluate(() => document.documentElement.scrollWidth);
      check(`${name}: no sideways scroll`, side <= width, String(side));
      check(`${name}: no page errors`, errors.length === 0, errors.join(" | "));
      await ctx.close();
    }
  }
  await browser.close();
  console.log(`${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})();
