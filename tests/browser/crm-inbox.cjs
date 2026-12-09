// Test only: the redesigned CRM Inbox (batch 1) in a real browser, in the CRM page system, against the development
// preview (/app/preview/inbox?industry=<slug>&menu=new) with every Supabase read answered by invented sample data
// (crm-today-fake.cjs). Nothing reaches a database and nothing is sent.
//
// Run the web app's dev server with web/.env.local pointing VITE_SUPABASE_URL at https://zzpreviewonly00.supabase.co,
// then:  APP_URL=http://localhost:5190 node tests/browser/crm-inbox.cjs
//
// Checks, at 1280 and 390: the band with one primary action (New callback); the filters (texts and email only, D-274)
// as the band's tab row in the family's order (WAI-ARIA tabs, arrows select, only Unread carries a count); the toolbar's links to the Inbox's other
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

// texts and email only (owner, 9 Dec 2026, D-274): All (the server's messages filter), then the family's order
const ORDER = {
  hvac: ["All", "Unread", "Needs a person", "Texts", "Email"], dental: ["All", "Needs a person", "Unread", "Texts", "Email"],
  restaurant: ["All", "Unread", "Texts", "Email", "Needs a person"], legal: ["All", "Unread", "Email", "Texts", "Needs a person"],
};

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
      check(`${name}: All, then the family's order`, labels.join(",") === ORDER[industry].join(","), labels.join(", "));
      check(`${name}: no call filters in the Inbox`, !labels.some((l) => /call/i.test(l)), labels.join(", "));
      check(`${name}: opens on All`, (await list.locator('[role="tab"][aria-selected="true"] .zt-pill').evaluate((e) => e.childNodes[0]?.textContent?.trim())) === "All");
      check(`${name}: only Unread carries a count`, (await list.locator(".zt-badge").count()) <= 1);
      const tabs = list.locator('[role="tab"]');
      await tabs.first().focus();
      await page.keyboard.press("ArrowRight");
      check(`${name}: Arrow Right selects the next filter`, (await tabs.nth(1).getAttribute("aria-selected")) === "true");
      await page.keyboard.press("Home");
      await page.waitForTimeout(400);
      if (width > 768) {
        check(`${name}: one primary action in the band`, (await page.locator(".zt-acts .owner-primary-button").count()) === 1);
        check(`${name}: the toolbar links the Inbox's other pages`, (await page.locator(".crm-toolbar").getByText("Callbacks").count()) === 1
          && (await page.locator(".crm-toolbar button").evaluateAll((els) => els.filter((e) => e.textContent.trim().endsWith("Calls")).length)) === 1);
        await page.locator(".ba-inbox-row").first().click();
        await page.waitForTimeout(500);
        check(`${name}: a conversation opens in the pane`, (await page.locator(".ba-inbox-detail .ba-inbox-pane").count()) === 1);
        // the conversation's settings: picker chips, not plain selects (owner, 9 Dec 2026)
        check(`${name}: no plain selects in the settings row`, (await page.locator(".ba-inbox-controls select").count()) === 0);
        const chip = page.locator('button[aria-haspopup="menu"][aria-label^="Priority"]');
        check(`${name}: Priority is a menu button`, (await chip.count()) === 1);
        await chip.focus(); await page.keyboard.press("Enter"); await page.waitForTimeout(250);
        const menu = page.locator('[role="menu"][aria-label="Priority"]');
        check(`${name}: Enter opens the menu`, (await menu.count()) === 1 && (await chip.getAttribute("aria-expanded")) === "true");
        check(`${name}: three choices, the chosen one checked`, (await menu.locator('[role="menuitemradio"]').count()) === 3 && (await menu.locator('[aria-checked="true"]').count()) === 1);
        check(`${name}: focus starts on the chosen choice`, await page.evaluate(() => document.activeElement?.getAttribute("aria-checked") === "true"));
        await page.keyboard.press("ArrowDown");
        check(`${name}: Arrow Down moves to the next choice`, await page.evaluate(() => document.activeElement?.getAttribute("role") === "menuitemradio" && document.activeElement?.getAttribute("aria-checked") === "false"));
        await page.keyboard.press("Escape"); await page.waitForTimeout(200);
        check(`${name}: Escape closes the menu`, (await menu.count()) === 0);
        check(`${name}: focus goes back to the chip`, await chip.evaluate((el) => el === document.activeElement));
        check(`${name}: Mark unread is a quiet icon button with a name`, (await page.locator('.zpk-row button[aria-label="Mark unread"][title="Mark unread"]').count()) === 1);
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
        const chip = page.locator('button[aria-haspopup="menu"][aria-label^="Status"]');
        await chip.click(); await page.waitForTimeout(500);
        check(`${name}: on a phone the menu opens in the bottom sheet`, (await page.locator('.zp[role="dialog"] [role="menu"][aria-label="Status"]').count()) === 1);
        await page.keyboard.press("Escape"); await page.waitForTimeout(400);
        check(`${name}: Escape closes the sheet`, (await page.locator('.zp[role="dialog"]').count()) === 0);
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
