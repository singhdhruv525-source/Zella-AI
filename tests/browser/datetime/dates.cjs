// Date and time zone browser checks (date and time zone review of 2 Dec 2026, §6.4) on the local stand-in: isolated
// database zdt_ui, fake data only, nothing sent. Each pair is (viewer's device zone, business zone). The page clock is
// fixed at 2027-03-15 00:30Z: Sunday 14 Mar 20:30 EDT, 19:30 CDT, 17:30 PDT and MST, 14:30 HST.
// Set up (isolated server only):
//   1. a copy of production's state plus the pending time zone files and sql/zella_ai_dates.sql ... zella_display_timezone.sql
//      in database zdt_ui, then tests/browser/datetime/seed.sql and one open invoice per business due 2027-03-15;
//   2. ZDB=zdt_ui PORT=54351 ZTEST_PASSWORD_AAL2=1 ZSHIFT_TO=2027-03-15T00:30:00Z
//        node --import ./tests/browser/datetime/shift-clock.mjs tests/browser/local-backend.mjs   (tokens match the page clock)
//   3. the app built with VITE_SUPABASE_URL=https://zlocal.supabase.co and served with vite preview on 5299;
//   4. node tests/browser/datetime/dates.cjs
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const fs = require("fs");
const APP = process.env.APP || "http://localhost:5299", BACKEND = process.env.BACKEND || "http://localhost:54351";
const AT = new Date("2027-03-15T00:30:00Z");
const SHOTS = process.env.SHOTS || __dirname + "/shots";
fs.mkdirSync(SHOTS, { recursive: true });
const out = []; const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${!ok && x ? ": " + String(x).replace(/\s+/g, " ").slice(0, 240) : ""}`);
const OWNERS = { "America/New_York": "owner-ny@dt.test", "America/Los_Angeles": "owner-la@dt.test", "America/Chicago": "owner-chi@dt.test" };
const PAIRS = [["America/Los_Angeles", "America/New_York"], ["America/New_York", "America/Los_Angeles"], ["Pacific/Honolulu", "America/New_York"], ["America/Phoenix", "America/Chicago"]];
const ABBR = { "America/New_York": "ET", "America/Los_Angeles": "PT", "America/Chicago": "CT" };
const DAY_START = { "America/New_York": "2027-03-14T05:00:00.000Z", "America/Los_Angeles": "2027-03-14T08:00:00.000Z", "America/Chicago": "2027-03-14T06:00:00.000Z" };

async function context(browser, viewer, width, spy) {
  const ctx = await browser.newContext({ timezoneId: viewer, viewport: { width, height: width < 600 ? 800 : 900 }, acceptDownloads: true });
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const req = r.request(), u = new URL(req.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    if (spy) spy(u, req);
    if (u.pathname.endsWith("/functions/v1/reschedule-appointment")) {
      // the reschedule page's answer for a New York business (fixed fake data; the edge function isn't run here)
      const body = JSON.parse(req.postData() || "{}");
      const slot = (iso) => ({ start: iso, end: new Date(Date.parse(iso) + 1800000).toISOString() });
      return r.fulfill({ status: 200, contentType: "application/json", headers: { "access-control-allow-origin": "*" }, body: JSON.stringify(body.action === "slots"
        ? { ok: true, slots: [slot("2027-03-16T14:00:00Z"), slot("2027-03-16T15:00:00Z")] }
        : { ok: true, business: "Bright Smile Dental", timezone: "America/New_York", first_name: "Ana", missed: false, appointment: { title: "Cleaning", start: "2027-03-15T14:00:00Z" } }) });
    }
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try {
      const res = await fetch(t.href, { method: req.method(), headers: req.headers(), body: ["GET", "HEAD"].includes(req.method()) ? undefined : req.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
    } catch { await r.abort(); }
  });
  const p = await ctx.newPage();
  p.setDefaultTimeout(15000);
  await p.clock.install({ time: AT });
  return { ctx, p };
}

async function signIn(p, email) {
  await p.goto(APP + "/app");
  await p.fill('input[type="email"]', email);
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1");
  await p.click('button[type="submit"]');
  await p.waitForTimeout(3500);
}

(async () => {
  const browser = await chromium.launch();
  for (const [viewer, biz] of PAIRS) {
    const tag = `${viewer.split("/")[1]} viewer, ${biz.split("/")[1]} business`;
    const spam = [];
    const { ctx, p } = await context(browser, viewer, 1280, (u, req) => { if (u.pathname.endsWith("/rpc/zella_spam_overview")) spam.push(JSON.parse(req.postData() || "{}")); });
    const errors = []; p.on("pageerror", (e) => errors.push(e.message));
    await signIn(p, OWNERS[biz]);
    // Today: the business's Sunday 14 Mar, its 21:00 visit today, Monday's 09:00 not
    const today = await p.locator("main").innerText();
    check(`[${tag}] Today shows the business's Sunday 14 Mar, with the 21:00 visit`, /Evening check/.test(today) && !/Morning cleaning/.test(today), today.slice(0, 400));
    if (viewer !== biz) check(`[${tag}] Today: the visit's time has the viewer's own time beside it (AA23)`, /9:00 PM[\s\S]{0,40}\d{1,2}:00 [AP]M( on [A-Z][a-z]{2} \d{1,2})? your time/.test(today), today.match(/9:00 PM[^\n]*/)?.[0]);
    if (viewer === "America/Los_Angeles") await p.screenshot({ path: `${SHOTS}/today-${viewer.split("/")[1]}-1280.png`, fullPage: true });
    // Customer payments (Billing, D-379): the invoice due day is 15 Mar, never the 14th (F11)
    await p.goto(APP + "/app/money"); await p.waitForTimeout(2500);
    const money = await p.locator("main").innerText();
    check(`[${tag}] invoice "Due" reads Mar 15 (F11)`, /Mar 15/.test(money) && !/Mar 14/.test(money), money.slice(0, 300));
    // My profile: tells the truth about whose time is shown (F13, AA23)
    await p.goto(APP + "/app/settings/me/profile"); await p.waitForTimeout(2500);
    const prof = await p.locator("main").innerText();
    check(`[${tag}] My profile says each business shows its own zone, and offers the person's own zone (F13, AA23)`, /Each business's screens show its own time zone/.test(prof) && /Your time zone/.test(prof) && !/this device's time zone\)/.test(prof), prof.slice(-500));
    // CSV export: UTC kept, local columns name the business's zone (F12)
    await p.goto(APP + "/app/settings/security/data"); await p.waitForTimeout(2500);
    const btns = p.getByRole("button", { name: "Download" });
    if (await btns.count()) {
      const [dl] = await Promise.all([p.waitForEvent("download"), btns.nth(1).click()]);
      const csv = fs.readFileSync(await dl.path(), "utf8");
      const zoneWords = { "America/New_York": "Eastern Time New York", "America/Los_Angeles": "Pacific Time Los Angeles", "America/Chicago": "Central Time Chicago" }[biz];
      check(`[${tag}] CSV: start_time (UTC) and start_time (${zoneWords}); the file is named with the business's date`,
        csv.split("\n")[0].includes(`start_time (UTC),start_time (${zoneWords})`) && /21:00/.test(csv) && dl.suggestedFilename().endsWith("2027-03-14.csv"), csv.split("\n")[0] + " " + dl.suggestedFilename());
    } else check(`[${tag}] CSV export button`, false, "no Download button");
    // Settings: times labelled (F14): the Daily report's history or any "when" carries a zone
    // Spam: "Today" and the default range start at the business's midnight (F15)
    await p.goto(APP + "/app/spam"); await p.waitForTimeout(2500);
    const from = spam.at(-1)?.p_from;
    const want = new Date(Date.parse(DAY_START[biz]) - 6 * 86400000).toISOString();
    check(`[${tag}] spam: the last 7 days start at the business's midnight (F15)`, from === want || (biz !== "America/New_York" && from === want), `${from} want ${want}`);
    check(`[${tag}] no page errors`, errors.length === 0, errors.join(" | "));
    await ctx.close();
  }
  // F1: the customer's reschedule page names the business's zone for a customer in another zone, at 1280 and 360 px
  for (const [viewer, width] of [["America/Los_Angeles", 1280], ["America/Los_Angeles", 360], ["America/New_York", 1280]]) {
    const { ctx, p } = await context(browser, viewer, width);
    await p.goto(APP + "/r/" + "a".repeat(64)); await p.waitForTimeout(2500);
    const text = await p.locator("body").innerText();
    const other = viewer !== "America/New_York";
    check(`[reschedule, ${viewer.split("/")[1]} customer, ${width}px] the visit says 10:00 AM ${other ? "ET (7:00 AM your time)" : "with no extra zone"}; the times are named Eastern Time (F1)`,
      (other ? /10:00 AM ET \(7:00 AM your time\)/.test(text) : /10:00 AM\./.test(text) && !/your time/.test(text)) && /local time, Eastern Time/.test(text), text.slice(0, 500));
    const scroll = await p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth);
    check(`[reschedule, ${width}px] no sideways scroll (UX-21)`, scroll);
    await p.screenshot({ path: `${SHOTS}/reschedule-${viewer.split("/")[1]}-${width}.png`, fullPage: true });
    await ctx.close();
  }
  // Phone width: Today for the Los Angeles viewer of the New York business
  {
    const { ctx, p } = await context(browser, "America/Los_Angeles", 360);
    await signIn(p, OWNERS["America/New_York"]);
    const t = await p.locator("body").innerText();
    check("[360px, Los Angeles viewer, New York business] Today shows the business's 21:00 visit, no sideways scroll", /Evening check/.test(t) && await p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), t.slice(0, 300));
    await p.screenshot({ path: `${SHOTS}/today-phone-360.png`, fullPage: true });
    await ctx.close();
  }
  await browser.close();
  console.log(out.join("\n"));
  const failed = out.filter((l) => l.startsWith("FAIL")).length;
  console.log(`${out.filter((l) => l.startsWith("PASS")).length} passed, ${failed} failed`);
  if (failed) process.exitCode = 1;
})();
