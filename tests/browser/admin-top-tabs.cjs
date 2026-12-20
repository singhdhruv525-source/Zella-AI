// Test only: browser checks and screenshots of the top tabs shell (owner decision MA6) on the local stand-in: an isolated
// copy of the locations UI database with the billing reads applied, backend PORT=54341, the app built for zlocal.supabase.co
// and served on 5190. No real service is reached. Usage: node tests/browser/admin-top-tabs.cjs [shots]
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const fs = require("fs");
const path = require("path");
const APP = "http://localhost:5190", BACKEND = "http://localhost:54341";
const BIZ = "920d95e4-b23c-41a5-8752-7814da1e5af4";
const SUSPENDED = "9b219193-9a94-47fe-afc5-6059e7407a1b";   // suspended for an overdue payment in the isolated copy
// screenshots go to OUT (default tests/browser/out/toptabs), never into docs/ (screenshot folders removed 9 Dec 2026)
const SHOTS = process.env.OUT || require("path").join(__dirname, "out/toptabs");
const out = [];
const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x !== "" ? ": " + x : ""}`);

async function open(b, w, h) {
  const ctx = await b.newContext({ viewport: { width: w, height: h }, deviceScaleFactor: 2, colorScheme: "light" });
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const req = r.request(), u = new URL(req.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try {
      const res = await fetch(t.href, { method: req.method(), headers: req.headers(), body: ["GET", "HEAD"].includes(req.method()) ? undefined : req.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
    } catch { await r.abort(); }
  });
  const p = await ctx.newPage(); p.setDefaultTimeout(15000);
  const errors = []; p.on("pageerror", (e) => errors.push(e.message));
  await p.goto(APP + "/"); await p.fill('input[type="email"]', "admin@zella.test");
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1"); await p.click('button[type="submit"]'); await p.waitForTimeout(2500);
  return { ctx, p, errors };
}
const go = async (p, path, sel) => { await p.goto(APP + path); if (sel) await p.locator(sel).first().waitFor(); await p.waitForTimeout(1500); };
const noSideScroll = (p) => p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);
const focusedId = (p) => p.evaluate(() => document.activeElement?.id ?? "");
const selectedIn = (p, list) => p.evaluate((l) => document.querySelector(`[role=tablist][aria-label="${l}"] [aria-selected="true"]`)?.id ?? "", list);
async function scrollTo(p, y) { await p.evaluate((v) => window.scrollTo(0, v), y); await p.waitForTimeout(450); }
const compact = (p) => p.evaluate(() => document.querySelector(".zt")?.classList.contains("is-compact") ?? null);
const minTarget = (p, sel) => p.evaluate((s) => Math.min(...[...document.querySelectorAll(s)].filter((e) => e.offsetParent).map((e) => e.getBoundingClientRect().height)), sel);

async function keyboard(p, list, name) {
  const tabs = p.locator(`[role=tablist][aria-label="${list}"] [role=tab]`);
  const n = await tabs.count();
  const ids = await tabs.evaluateAll((els) => els.map((e) => e.id));
  await p.locator(`[role=tablist][aria-label="${list}"] [aria-selected="true"]`).focus();
  await p.keyboard.press("Home"); await p.waitForTimeout(500);
  check(`${name}: Home opens the first tab and keeps focus on it`, (await selectedIn(p, list)) === ids[0] && (await focusedId(p)) === ids[0]);
  await p.keyboard.press("ArrowRight"); await p.waitForTimeout(500);
  check(`${name}: Right opens the next tab (automatic activation)`, (await selectedIn(p, list)) === ids[1] && (await focusedId(p)) === ids[1]);
  await p.keyboard.press("End"); await p.waitForTimeout(500);
  check(`${name}: End opens the last tab`, (await selectedIn(p, list)) === ids[n - 1] && (await focusedId(p)) === ids[n - 1]);
  await p.keyboard.press("ArrowRight"); await p.waitForTimeout(500);
  check(`${name}: Right wraps from the last tab to the first, across the groups`, (await selectedIn(p, list)) === ids[0]);
  await p.keyboard.press("ArrowLeft"); await p.waitForTimeout(500);
  check(`${name}: Left wraps from the first tab to the last`, (await selectedIn(p, list)) === ids[n - 1]);
  const before = await selectedIn(p, list);
  await p.keyboard.press("ArrowDown"); await p.waitForTimeout(300);
  check(`${name}: Down is left to the page (no tab change)`, (await selectedIn(p, list)) === before);
  check(`${name}: one tab stop`, (await tabs.evaluateAll((els) => els.filter((e) => e.tabIndex === 0).length)) === 1);
  return n;
}

// Waits for the real state, never a fixed time: the scroll position the check asked for (or the page's end) and the
// header's class settled for 600 ms. Returns how many times the class changed in the second after the scroll (a header
// that loops between full and compact changes it dozens of times). A header that never settles within 8 s rejects, so a
// loop fails the run instead of hanging it.
async function scrollSettled(p, y) {
  return p.evaluate((v) => new Promise((res, rej) => {
    const zt = document.querySelector(".zt"); let flips = 0, last = performance.now();
    const mo = new MutationObserver(() => { flips++; last = performance.now(); });
    mo.observe(zt, { attributes: true, attributeFilter: ["class"] });
    window.scrollTo(0, v);
    const start = performance.now();
    const tick = () => {
      const now = performance.now();
      if (now - start >= 1000 && now - last >= 600) { mo.disconnect(); res(flips); }
      else if (now - start >= 8000) { mo.disconnect(); rej(new Error(`header did not settle within 8 s (${flips} class changes)`)); }
      else requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
  }), y);
}
async function stickyChecks(p, name) {
  // the page must be long enough to compact: wait for its content (the loaded section), not a timeout
  await p.waitForFunction(() => document.documentElement.scrollHeight - innerHeight > 600);
  await scrollSettled(p, 0);
  check(`${name}: full header at the top`, (await compact(p)) === false);
  const contentTop = () => p.evaluate(() => Math.round(document.querySelector(".zt").nextElementSibling.getBoundingClientRect().top + scrollY));
  const before = await contentTop();
  const flips = await scrollSettled(p, 120);
  const dbg = await p.evaluate(() => [Math.round(window.scrollY), document.documentElement.scrollHeight - innerHeight, Math.round(document.querySelector(".zt").getBoundingClientRect().top), getComputedStyle(document.querySelector(".zt")).top].join(" "));
  const pinned = await p.evaluate(() => { const r = document.querySelector(".zt").getBoundingClientRect(); const top = parseFloat(getComputedStyle(document.querySelector(".zt")).top) || 0; return Math.abs(r.top - top) < 2; });
  check(`${name}: past 48 px the header compacts and pins`, (await compact(p)) === true && pinned, dbg);
  check(`${name}: compacting changes the header once, never back and forth`, flips === 1, `${flips} changes`);
  check(`${name}: compacting doesn't move the content or the scroll`, (await contentTop()) === before && (await p.evaluate(() => Math.round(scrollY))) === 120, `${before} to ${await contentTop()}`);
  const stay = await scrollSettled(p, 30);
  check(`${name}: between 8 and 48 px it stays compact (no flicker)`, (await compact(p)) === true && stay === 0, `${stay} changes`);
  const back = await scrollSettled(p, 0);
  check(`${name}: under 8 px the full header returns`, (await compact(p)) === false && back === 1, `${back} changes`);
}

const views = [];   // [file, path-or-fn] for screenshots
(async () => {
  const b = await chromium.launch();
  process.on("unhandledRejection", (e) => { console.log(out.join("\n")); console.log("STOPPED:", e.message.split("\n")[0]); process.exit(1); });
  const shots = process.argv[2] === "shots";

  // ---------------------------------------------------------------- 1440
  {
    const { ctx, p, errors } = await open(b, 1440, 900);
    // business page
    await go(p, `/businesses/${BIZ}/locations`, ".zt");
    check("business page: no side rail left", (await p.locator(".sp-brail").count()) === 0);
    const groups = await p.locator('[role=tablist][aria-label="Business sections"] .zt-group').count();
    const labels = await p.locator('[role=tablist][aria-label="Business sections"] .zt-group-name').allTextContents();
    check("business page: three groups with their names", groups === 3 && labels.join("|") === "Run it|Set up|Money and support", labels.join("|"));
    const tabNames = await p.locator('[role=tablist][aria-label="Business sections"] [role=tab]').evaluateAll((els) => els.map((e) => e.firstElementChild.firstChild.textContent));
    check("business page: tab names unchanged", tabNames.join("|").includes("Phone and integrations") && tabNames.includes("Locations"), `${tabNames.length} tabs: ${tabNames.join(", ")}`);
    check("business page: the tabs run across", (await p.locator('[role=tablist][aria-label="Business sections"]').getAttribute("aria-orientation")) === "horizontal");
    const width = await p.evaluate(() => { const t = document.querySelector('[role="tabpanel"]:not([hidden])').getBoundingClientRect().width; const c = document.querySelector(".owner-content").getBoundingClientRect().width; return [Math.round(t), Math.round(c)]; });
    check("business page: the section gets the full content width", width[0] >= width[1] - 70, `${width[0]} of ${width[1]} px`);
    check("business page: each panel is labelled by its tab", (await p.locator("#bd-panel-locations").getAttribute("aria-labelledby")) === "bd-tab-locations");
    await keyboard(p, "Business sections", "business page");
    await p.locator("#bd-tab-overview").click(); await p.waitForTimeout(1200);
    check("business page: a click opens the section at its address", /\/businesses\/[0-9a-f-]{36}$|\/overview$/.test(p.url()), p.url());
    // the Billing badge and the Billing tab say the same thing (UX-1): one read, zella_admin_business_billing
    const badge = (await p.locator("#bd-tab-billing .zt-badge").count()) ? (await p.locator("#bd-tab-billing .zt-badge").textContent()) : "";
    await p.locator("#bd-tab-billing").click(); await p.locator(".bt-hero").first().waitFor().catch(() => {}); await p.waitForTimeout(1500);
    const heroText = (await p.locator(".bt-hero").first().textContent().catch(() => "")) || "";
    const bad = ["Payment failed", "Read only", "Paused", "Suspended"].find((w) => heroText.includes(w)) ?? "";
    // the tab must have shown a standing it knows: a hero that never loaded (or no standing in it) fails here, so the
    // badge is never "agreed" with an empty tab; a healthy standing may still rightly have no badge
    const good = (heroText.match(/Paid up|New business|Canceled|Waiting for the first payment/) ?? [""])[0];
    check("business page: the Billing tab loaded a standing", Boolean(bad || good), heroText ? heroText.slice(0, 80) : "no Billing hero");
    check("business page: the Billing badge agrees with the Billing tab's standing", Boolean(bad || good) && badge === bad, `badge "${badge}", tab standing "${bad || good || "?"}"`);
    await p.locator("#bd-tab-overview").click(); await p.waitForTimeout(800);
    await go(p, `/businesses/${SUSPENDED}`, "#bd-tab-billing .zt-badge");
    check("business page: a suspended business shows Suspended on Billing in the danger tone",
      (await p.locator("#bd-tab-billing .zt-badge").textContent()) === "Suspended" && (await p.locator("#bd-tab-billing .zt-badge.is-danger").count()) === 1
      && (await p.locator("#bd-tab-billing").getAttribute("aria-label")) === "Billing, Suspended");
    await p.locator("#bd-tab-billing").click(); await p.waitForTimeout(2000);
    check("business page: the Billing tab says the same Suspended", ((await p.locator(".bt-hero").first().textContent()) || "").includes("Suspended"));
    await go(p, `/businesses/${BIZ}`, ".zt");
    await stickyChecks(p, "business page");
    await scrollTo(p, 200);
    const menuBtn = p.locator(".zt-band .bd-manage-menu > button");
    await menuBtn.click(); await p.waitForTimeout(300);
    const items = await p.locator(".zt-band [role=menuitem] strong").allTextContents();
    check("business page compact: Edit setup moves into Manage", items.some((t) => /Edit setup|Continue setup/.test(t)) && (await p.locator('.zt-band .zt-act button:has-text("setup")').count()) === 0, items.join(", "));
    await p.keyboard.press("Escape"); await p.waitForTimeout(200);
    check("business page: Escape closes Manage and returns focus to it", (await p.locator(".zt-band [role=menu]").count()) === 0 && (await p.evaluate(() => document.activeElement?.closest(".bd-manage-menu") !== null)));
    check("business page: still compact after Escape (Escape closes Manage only)", (await compact(p)) === true);
    await scrollTo(p, 0);
    check("business page 1440: no sideways page scroll", await noSideScroll(p));
    check("business page: every tab at least 44 px", (await minTarget(p, ".zt-tab")) >= 44, String(await minTarget(p, ".zt-tab")));

    // setup wizard
    await go(p, `/businesses/${BIZ}/setup`, '[aria-label="Setup steps"]');
    const steps = p.locator('nav[aria-label="Setup steps"] ol > li > button');
    const nSteps = await steps.count();
    check("wizard: the steps across the top in an ordered list", nSteps >= 10 && (await p.locator('nav[aria-label="Setup steps"] ol').count()) === 5, `${nSteps} steps in ${await p.locator('nav[aria-label="Setup steps"] ol').count()} groups`);
    check("wizard: exactly one aria-current=step", (await p.locator('nav[aria-label="Setup steps"] [aria-current="step"]').count()) === 1);
    const words = await p.locator(".zt-step-word").allTextContents();
    check("wizard: each step says its saved state in words", words.length === nSteps && words.every((w) => ["Done", "Optional", "Not yet", "Needs attention"].includes(w)), [...new Set(words)].join(", "));
    const lbl = await steps.first().getAttribute("aria-label");
    check("wizard: a step reads its number and state", new RegExp(`^Step 1 of ${nSteps}, `).test(lbl), lbl);
    const side = await p.evaluate(() => { const m = document.querySelector(".wiz-main").getBoundingClientRect(), a = document.querySelector(".wiz-live").getBoundingClientRect(); return a.left >= m.right; });
    check("wizard: the live preview stays on the right", side);
    await scrollTo(p, 400);
    const prevTop = await p.evaluate(() => { const a = document.querySelector(".wiz-live").getBoundingClientRect(), z = document.querySelector(".zt").getBoundingClientRect(); return [Math.round(a.top), Math.round(z.bottom)]; });
    check("wizard: scrolled, the header compacts and the preview stays in view under it", (await compact(p)) === true && prevTop[0] >= prevTop[1] && prevTop[0] < 300, `preview top ${prevTop[0]}, header bottom ${prevTop[1]}`);
    check("wizard compact: numbered dots, only the open step keeps its name", (await p.locator(".zt-step-name:visible").count()) === 1);
    await scrollTo(p, 0);
    const second = steps.nth(1);
    if (!(await second.isDisabled())) { await second.click(); await p.waitForTimeout(1500);
      check("wizard: a step opens and becomes aria-current", (await second.getAttribute("aria-current")) === "step"); }
    check("wizard 1440: no sideways page scroll", await noSideScroll(p));

    // price list
    await go(p, "/plans#limits", '[role=tablist][aria-label="Price list sections"]');
    const prTabs = await p.locator('[role=tablist][aria-label="Price list sections"] [role=tab]').count();
    check("price list: 7 sections as tabs in 4 groups", prTabs === 7 && (await p.locator('[role=tablist][aria-label="Price list sections"] .zt-group').count()) === 4);
    check("price list: the plan picker is a radio group in the header band", (await p.locator('.zt-band [role=radiogroup][aria-label="Plan"] [role=radio]').count()) >= 4);
    check("price list: the band shows the plan in its tint", await p.locator(".zt-band.zt-t-core").count() === 1);
    await p.locator('.zt-band [role=radio]:has-text("Apex")').click(); await p.waitForTimeout(500);
    check("price list: picking Apex re-tints the band and names it", (await p.locator(".zt-band.zt-t-apex").count()) === 1 && (await p.locator(".zt-title").textContent()) === "Apex");
    await p.locator('.zt-band [role=radio][aria-checked="true"]').focus(); await p.keyboard.press("ArrowRight"); await p.waitForTimeout(400);
    check("price list: the plan picker keeps its arrow keys", (await p.locator('.zt-band [role=radio][aria-checked="true"]').textContent()).includes("Custom"));
    await keyboard(p, "Price list sections", "price list");
    check("price list: the panel is labelled by its tab", (await p.locator("#pr-panel").getAttribute("aria-labelledby")) === (await selectedIn(p, "Price list sections")));
    check("price list 1440: no sideways page scroll", await noSideScroll(p));

    // plan detail
    await go(p, "/plans", ".po-pcard");
    await p.locator(".po-pcard").first().click(); await p.waitForTimeout(1200);
    const poList = await p.locator(".zt [role=tablist]").getAttribute("aria-label");
    check("plan detail: four tabs, back to all plans", (await p.locator(".zt [role=tab]").count()) === 4 && (await p.locator('.zt-back[aria-label="Back to All plans"]').count()) === 1, poList);
    check("plan detail: the plan's name has focus when it opens", await p.evaluate(() => document.activeElement?.classList.contains("zt-title")));
    await keyboard(p, poList, "plan detail");
    await p.locator(".zt-back").click(); await p.waitForTimeout(800);
    check("plan detail: back returns to the plan cards", (await p.locator(".po-pcard").count()) >= 4);

    // settings
    await go(p, "/settings", '[role=tablist][aria-label="Settings categories"]');
    const cats = p.locator('[role=tablist][aria-label="Settings categories"] [role=tab]');
    const nCats = await cats.count();
    let pages = 0;
    for (let i = 0; i < nCats; i++) {
      await cats.nth(i).click(); await p.waitForTimeout(350);
      const row = await p.locator(".zt-sub a").count();
      pages += row || 1;
    }
    check("settings: 14 categories as tabs, 53 pages in the page rows", nCats === 14 && pages === 53, `${nCats} categories, ${pages} pages`);
    check("settings: the open page is aria-current in its row", (await p.locator('.zt-sub a[aria-current="page"]').count()) === 1);
    await p.locator('.zt-band input[aria-label="Search settings"]').fill("password");
    await p.waitForTimeout(300);
    check("settings: the search in the header still finds pages", (await p.locator(".zs-results-box .zs-results button").count()) >= 1);
    await p.locator('.zt-band input[aria-label="Search settings"]').fill("");
    await keyboard(p, "Settings categories", "settings");
    check("settings 1440: no sideways page scroll", await noSideScroll(p));

    // industries
    await go(p, "/industries", ".zt");
    check("industries: no list column left", (await p.locator("aside.ic-list").count()) === 0);
    await p.locator('.ic-picker > button').click(); await p.waitForTimeout(300);
    const nInd = await p.locator(".ic-picker-panel li button").count();
    check("industries: the picker opens on its filter with every industry", nInd >= 6 && (await p.evaluate(() => document.activeElement?.getAttribute("aria-label"))) === "Filter industries", `${nInd} industries`);
    await p.keyboard.type("den"); await p.waitForTimeout(200);
    const filtered = await p.locator(".ic-picker-panel li button").count();
    check("industries: the filter narrows the list", filtered >= 1 && filtered < nInd, String(filtered));
    await p.keyboard.press("Escape"); await p.waitForTimeout(200);
    check("industries: Escape closes the picker and returns focus to it", (await p.locator(".ic-picker-panel").count()) === 0 && (await p.evaluate(() => document.activeElement?.closest(".ic-picker") !== null)));
    await p.locator('.ic-picker > button').click(); await p.waitForTimeout(200);
    await p.locator('.ic-picker-panel input').fill("");
    const target = p.locator(".ic-picker-panel li button").nth(2);
    const targetName = (await target.locator("strong").textContent()).replace(/Inactive$/, "").trim();
    await target.click(); await p.waitForTimeout(800);
    check("industries: choosing one opens it in the header band", (await p.locator(".zt-title").textContent()) === targetName, targetName);
    check("industries 1440: no sideways page scroll", await noSideScroll(p));

    // restyled rows
    await go(p, "/ai-phone/today", 'nav[aria-label="AI and phone views"]');
    check("AI and phone: seven views as pills, one current", (await p.locator('nav[aria-label="AI and phone views"] a.zt-tab').count()) === 7 && (await p.locator('nav[aria-label="AI and phone views"] [aria-current="page"]').count()) === 1);
    await p.locator('nav[aria-label="AI and phone views"] a:has-text("Numbers")').click(); await p.waitForTimeout(800);
    check("AI and phone: a view is still its own address", /\/ai-phone\/numbers$/.test(p.url()), p.url());
    await go(p, "/security-abuse", ".owner-page");
    const sa = await p.locator('[role=tablist][aria-label="Security and abuse sections"] [role=tab]').count();
    check("security: its tabs on the pills (when the server has security)", sa === 6 || (await p.locator(".owner-page").textContent()).includes("isn't set up"), String(sa));
    if (sa) await keyboard(p, "Security and abuse sections", "security");
    for (const [path, list] of [["/automations", "Automations sections"], ["/messaging", "Messaging sections"]]) {
      await go(p, path, ".owner-page");
      const n = await p.locator(`[role=tablist][aria-label="${list}"] [role=tab]`).count();
      check(`${list}: on the pills`, n >= 2, String(n));
      if (n) await keyboard(p, list, list);
    }
    await go(p, "/plans", "#pd-view-home");
    await p.locator("#pd-view-businesses").click(); await p.waitForTimeout(1200);
    await p.locator(".pd-payments-records > summary").click(); await p.waitForTimeout(1200);
    const br = await p.locator('[role=tablist][aria-label="Billing records sections"] [role=tab]').count();
    check("Billing records: on the pills", br >= 2, String(br));
    check("1440: no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
    await ctx.close();
  }

  // ---------------------------------------------------------------- 375
  {
    const { ctx, p, errors } = await open(b, 375, 812);
    await go(p, `/businesses/${BIZ}/locations`, ".zt");
    check("phone: no sideways page scroll on the business page", await noSideScroll(p));
    check("phone: Edit setup and Refresh are not in the band", (await p.locator('.zt-band .zt-act button:has-text("setup"), .zt-band .zt-act button:has-text("Refresh")').count()) === 0);
    await p.locator(".zt-band .bd-manage-menu > button").click(); await p.waitForTimeout(300);
    const items = await p.locator(".zt-band [role=menuitem] strong").allTextContents();
    check("phone: Manage holds Edit setup and Refresh", items.some((t) => /setup/.test(t)) && items.includes("Refresh"), items.join(", "));
    await p.keyboard.press("Escape");
    const row = await p.evaluate(() => {
      const r = document.querySelector('[role=tablist][aria-label="Business sections"]'), s = r.querySelector('[aria-selected="true"]');
      const a = r.getBoundingClientRect(), c = s.getBoundingClientRect();
      return { scrolls: r.scrollWidth > r.clientWidth, inView: c.left >= a.left - 1 && c.right <= a.right + 1, fade: r.parentElement.className };
    });
    check("phone: the tab row scrolls sideways with the current tab in view", row.scrolls && row.inView, row.fade);
    check("phone: a fade on the edge that has more", /has-(start|end)/.test(row.fade), row.fade);
    check("phone: tabs and band buttons are at least 44 px", (await minTarget(p, ".zt-tab")) >= 44 && (await minTarget(p, ".zt-band button")) >= 44,
      `${await minTarget(p, ".zt-tab")} / ${await minTarget(p, ".zt-band button")}`);
    await stickyChecks(p, "phone business page");
    await p.locator("#bd-tab-billing").click(); await p.waitForTimeout(1200);
    const rowAfter = await p.evaluate(() => { const r = document.querySelector('[role=tablist][aria-label="Business sections"]'), s = r.querySelector('[aria-selected="true"]'); const a = r.getBoundingClientRect(), c = s.getBoundingClientRect(); return c.left >= a.left - 1 && c.right <= a.right + 1; });
    check("phone: a tab near the end is scrolled into view when opened", rowAfter);
    await go(p, `/businesses/${BIZ}/setup`, '[aria-label="Setup steps"]');
    const below = await p.evaluate(() => { const m = document.querySelector(".wiz-main").getBoundingClientRect(), a = document.querySelector(".wiz-live").getBoundingClientRect(); return a.top >= m.bottom - 1; });
    check("phone wizard: the preview sits under the form", below);
    const curIn = await p.evaluate(() => { const r = document.querySelector(".zt-steps"), s = r.querySelector('[aria-current="step"]'); const a = r.getBoundingClientRect(), c = s.getBoundingClientRect(); return c.left >= a.left - 1 && c.right <= a.right + 1; });
    check("phone wizard: the open step is scrolled into the stepper", curIn);
    check("phone wizard: no sideways page scroll", await noSideScroll(p));
    for (const path of ["/plans#limits", "/settings", "/industries", "/ai-phone/today"]) {
      await go(p, path, ".owner-page, .zs");
      check(`phone ${path}: no sideways page scroll`, await noSideScroll(p));
    }
    check("375: no page errors", errors.length === 0, errors.slice(0, 3).join(" | "));
    await ctx.close();
  }

  // ---------------------------------------------------------------- reduce motion
  {
    const ctx = await b.newContext({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    const p = await ctx.newPage();
    await p.goto(APP + "/");
    const t = await p.evaluate(() => {
      const el = document.createElement("div"); el.className = "zt"; el.innerHTML = '<section class="zt-band"><span class="zt-mark"></span></section>'; document.body.appendChild(el);
      return [getComputedStyle(el).transitionDuration, getComputedStyle(el.querySelector(".zt-band")).transitionDuration, getComputedStyle(el.querySelector(".zt-mark")).transitionDuration];
    });
    check("reduce motion: no transitions on the header", t.every((d) => d.split(",").every((x) => parseFloat(x) <= 0.001)), t.join(" | "));
    await ctx.close();
  }

  // ---------------------------------------------------------------- screenshots
  if (shots) {
    fs.mkdirSync(SHOTS, { recursive: true });
    const screens = [
      ["1-business-page", `/businesses/${BIZ}/locations`, ".zt", true],
      ["1b-business-billing-badge", `/businesses/${SUSPENDED}/billing`, "#bd-tab-billing .zt-badge", false],
      ["2-setup-wizard", `/businesses/${BIZ}/setup`, '[aria-label="Setup steps"]', true],
      ["3-price-list", "/plans#limits", '[aria-label="Price list sections"]', true],
      ["4-plan-detail", "/plans", ".po-pcard", true, async (p) => { await p.locator(".po-pcard").nth(2).click(); await p.waitForTimeout(1200); }],
      ["5-settings", "/settings/plans", '[aria-label="Settings categories"]', true],
      ["6-industries", "/industries", ".zt", true],
      ["7-ai-and-phone", "/ai-phone/today", 'nav[aria-label="AI and phone views"]', false],
      ["8-security", "/security-abuse", ".owner-page", false],
      ["9-automations", "/automations", ".owner-page", false],
      ["10-messaging", "/messaging", ".owner-page", false],
      ["11-billing-records", "/plans", "#pd-view-home", false, async (p) => { await p.locator("#pd-view-businesses").click(); await p.waitForTimeout(1200); await p.locator(".pd-payments-records > summary").click(); await p.waitForTimeout(1200); await p.locator(".pd-payments-records").scrollIntoViewIfNeeded(); }],
    ];
    let count = 0;
    // the Glass "dark" look is gone (D-283): captures of it from earlier runs are removed, never left looking current
    fs.mkdirSync(SHOTS, { recursive: true });
    for (const f of fs.readdirSync(SHOTS)) if (f.endsWith("-dark.png")) fs.unlinkSync(path.join(SHOTS, f));
    for (const [w, h] of [[1440, 900], [375, 812]]) {
      const { ctx, p } = await open(b, w, h);
      for (const theme of ["light"]) {   // the Zella Voice look only (the Glass "dark" look was removed, D-283)
        for (const [name, path, sel, scrolled, then] of screens) {
          await go(p, path, sel);
          if (then) await then(p);
          if (name !== "11-billing-records") await scrollTo(p, 0);
          await p.screenshot({ path: `${SHOTS}/${name}-${w}-top-${theme}.png` }); count++;
          if (scrolled) { await scrollTo(p, w === 375 ? 520 : 420); await p.screenshot({ path: `${SHOTS}/${name}-${w}-scrolled-${theme}.png` }); count++; }
        }
      }
      await ctx.close();
    }
    out.push(`screenshots: ${count}`);
  }

  console.log(out.join("\n"));
  const failed = out.filter((l) => l.startsWith("FAIL")).length;
  console.log(`${out.filter((l) => l.startsWith("PASS")).length} passed, ${failed} failed`);
  await b.close();
  if (failed > 0) process.exitCode = 1;
})();
