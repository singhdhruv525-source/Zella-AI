// Test only: the redesigned CRM Today (batch 1) in a real browser, through the page system's tabs and pop-ups, against
// the development preview (/app/preview?industry=<slug>&menu=new) with every Supabase read answered by invented sample
// data (crm-today-fake.cjs). Nothing reaches a database and nothing is sent.
//
// Run the web app's dev server with web/.env.local pointing VITE_SUPABASE_URL at https://zzpreviewonly00.supabase.co,
// then:  APP_URL=http://localhost:5190 node tests/browser/crm-today.cjs
//
// Checks, at 1280 and 390: one header band with one primary action and the overflow menu; the bookings filter is the
// pill tab row (WAI-ARIA tabs: one selected, arrows move and select, counts as badges) and never wraps; a booking or a
// job opens its details in the pop-up, Escape closes it and focus goes back to what opened it; on a phone the sticky
// action and the live strip share one dock, the work tab uses the job word and the page never scrolls sideways.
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
  await page.goto(`${APP}/app/preview/today?industry=${industry}&menu=new`, { waitUntil: "networkidle" });
  await page.waitForTimeout(800);
  return { ctx, page, errors };
}

async function tabRow(page, name, label) {
  const list = page.locator(`[role="tablist"][aria-label="${label}"]`);
  check(`${name}: the filter is a tab list`, (await list.count()) === 1, label);
  if (!(await list.count())) return;
  const tabs = list.locator('[role="tab"]');
  const n = await tabs.count();
  const selected = await list.locator('[role="tab"][aria-selected="true"]').count();
  check(`${name}: exactly one tab selected`, selected === 1, String(selected));
  const tops = await tabs.evaluateAll((els) => [...new Set(els.map((e) => Math.round(e.getBoundingClientRect().top)))]);
  check(`${name}: the tabs never wrap`, tops.length === 1, JSON.stringify(tops));
  const badges = await list.locator(".zt-badge").count();
  check(`${name}: every tab shows its count the same way`, badges === n, `${badges} of ${n}`);
  const first = tabs.first();
  await first.focus();
  await page.keyboard.press("ArrowRight");
  const now = await page.evaluate(() => ({ sel: document.activeElement?.getAttribute("aria-selected"), role: document.activeElement?.getAttribute("role") }));
  check(`${name}: Arrow Right moves to the next tab and selects it`, now.role === "tab" && now.sel === "true");
  await page.keyboard.press("Home");
  check(`${name}: Home goes back to the first tab`, (await first.getAttribute("aria-selected")) === "true");
}

async function popupReturnsFocus(page, name, opener) {
  const target = page.locator(opener).first();
  if (!(await target.count())) { check(`${name}: a row opens its details`, false, `no ${opener}`); return; }
  await target.focus();
  await page.keyboard.press("Enter");
  await page.waitForTimeout(400);
  const dialog = page.locator('.zp[role="dialog"][aria-modal="true"]');   // the page system's pop-up
  check(`${name}: a row opens its details in the pop-up`, (await dialog.count()) === 1);
  const inside = await page.evaluate(() => Boolean(document.activeElement?.closest('[role="dialog"]')));
  check(`${name}: focus moves into the pop-up`, inside);
  await page.keyboard.press("Tab"); await page.keyboard.press("Tab"); await page.keyboard.press("Tab"); await page.keyboard.press("Tab");
  const still = await page.evaluate(() => Boolean(document.activeElement?.closest('[role="dialog"]')));
  check(`${name}: Tab stays inside the pop-up`, still);
  await page.keyboard.press("Escape");
  await page.waitForTimeout(400);
  check(`${name}: Escape closes it`, (await dialog.count()) === 0);
  const back = await target.evaluate((el) => el === document.activeElement);
  check(`${name}: focus goes back to the row that opened it`, back);
}

(async () => {
  const browser = await chromium.launch();
  for (const [industry, label, rowSel] of [["dental", "Appointments by status", ".td-row-open"], ["hvac", "HVAC jobs by status", ".td-row-open"]]) {
    // desktop
    {
      const { ctx, page, errors } = await open(browser, industry, 1280);
      const name = `${industry} 1280`;
      check(`${name}: the header is the band`, (await page.locator(".zt-band").count()) === 1);
      check(`${name}: one primary action in the band`, (await page.locator(".zt-acts :is(.owner-primary-button, .ba-btn.primary)").count()) === 1);
      check(`${name}: the other actions are in the overflow menu`, (await page.locator('.zt-acts button[aria-haspopup="menu"], .zt-acts [aria-label="More actions"]').count()) === 1);
      check(`${name}: no old tab style left`, (await page.locator(".td-tabs").count()) === 0);
      await tabRow(page, name, label);
      await popupReturnsFocus(page, name, rowSel);
      const side = await page.evaluate(() => document.documentElement.scrollWidth);
      check(`${name}: no sideways scroll`, side <= 1280, String(side));
      check(`${name}: no page errors`, errors.length === 0, errors.join(" | "));
      await ctx.close();
    }
    // phone
    {
      const { ctx, page, errors } = await open(browser, industry, 390);
      const name = `${industry} 390`;
      await tabRow(page, name, label);
      const dock = await page.locator(".pn-dock").count();
      check(`${name}: the sticky action and the live strip share one dock`, dock === 1 && (await page.locator(".pn-bottom > .pn-strip").count()) === 0);
      if (industry === "hvac") check(`${name}: the work tab says the job word`, (await page.locator(".pn-tabbar").getByText("HVAC jobs", { exact: true }).count()) === 1);
      await popupReturnsFocus(page, name, ".crm-row");
      const side = await page.evaluate(() => document.documentElement.scrollWidth);
      check(`${name}: no sideways scroll`, side <= 390, String(side));
      check(`${name}: no page errors`, errors.length === 0, errors.join(" | "));
      await ctx.close();
    }
  }
  await browser.close();
  console.log(`${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})();
