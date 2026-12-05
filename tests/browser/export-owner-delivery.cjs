// D-88 (owner, 4 Dec 2026) in a browser, against the local stand-in and an ISOLATED test database (never production):
// the business owner's Data management card, the pop-up "Your export has been mailed." only once the email is really
// on its way, staff told only the owner can ask, and the Zella Voice admin panel with no request form and an approval
// that shows only who asked and when. Screenshots at 360 and 1280 px, scale 2. Nothing is sent: email_live is set in
// the isolated test database only, and no email sender runs.
//   ZDB=<isolated test db> APP=http://localhost:5199 BACKEND=http://localhost:54321 node tests/browser/export-owner-delivery.cjs <outDir>
// Needs sql/zella_export_owner_delivery.sql applied, tests/billing/ui_fixture.sql loaded and the export
// e5000000-0000-4000-8000-000000000001 seeded as the D-88 pull request describes.
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const { execFileSync } = require("child_process");
const fs = require("fs");
const APP = process.env.APP ?? "http://localhost:5199";
const BACKEND = process.env.BACKEND ?? "http://localhost:54321";
const DB = process.env.ZDB; const HOST = "/var/lib/postgresql/zella-sec"; const PORT = "55433";
if (!DB || !/^z[a-z0-9_]+$/.test(DB)) { console.error("ZDB must name an isolated test database"); process.exit(2); }
const sql = (q) => execFileSync("psql", ["-X", "-h", HOST, "-p", PORT, "-U", "postgres", "-d", DB, "-qtAc", q]).toString().trim();
const OUT = process.argv[2]; fs.mkdirSync(OUT, { recursive: true });
const JOB = "e5000000-0000-4000-8000-000000000001";
const out = []; const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x ? ": " + x : ""}`);

async function open(b, w, email) {
  const ctx = await b.newContext({ viewport: { width: w, height: w < 500 ? 812 : 900 }, deviceScaleFactor: 2, isMobile: w < 500, hasTouch: w < 500, reducedMotion: "reduce" });
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const rq = r.request(), u = new URL(rq.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try {
      const res = await fetch(t.href, { method: rq.method(), headers: rq.headers(), body: ["GET", "HEAD"].includes(rq.method()) ? undefined : rq.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
    } catch { await r.abort(); }
  });
  const p = await ctx.newPage(); p.setDefaultTimeout(15000);
  p.errors = []; p.on("pageerror", (e) => p.errors.push(e.message));
  // business people sign in to the business app at /app; Zella Voice admins at /
  await p.goto(APP + (email.endsWith("@zella.test") ? "/" : "/app")); await p.fill('input[type="email"]', email);
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1"); await p.click('button[type="submit"]'); await p.waitForTimeout(3000);
  return { ctx, p };
}
const noScroll = (p) => p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);
const popup = (p) => p.getByRole("dialog", { name: "Your export has been mailed." });

(async () => {
  const b = await chromium.launch();
  for (const w of [360, 1280]) {
    // 1. email off: the export is ready, but nothing went out, so no pop-up and the card says so
    sql("update platform_settings set value = 'false' where key = 'email_live'");
    sql(`update business_export_jobs set owner_notice_seen_at = null where id = '${JOB}'`);
    let { ctx, p } = await open(b, w, "owner@glow.test");
    await p.waitForTimeout(1500);
    check(`${w} owner, email off: no pop-up (a dry run is not mailed)`, (await popup(p).count()) === 0);
    await p.goto(`${APP}/app/settings/security/data`); await p.waitForTimeout(2500);
    const body = await p.locator("body").innerText();
    check(`${w} owner, email off: the card says email is off and no email went out`, body.includes("Email is switched off, so no email went out"));
    check(`${w} owner: the export can be opened here`, (await p.getByRole("button", { name: "Open files" }).count()) === 1);
    check(`${w} owner: asking again waits while one is open or not`, (await p.getByRole("button", { name: "Ask for an export" }).count()) === 1);
    check(`${w} owner, email off: no sideways scroll`, await noScroll(p));
    await p.getByText("Whole business export").first().scrollIntoViewIfNeeded();
    await p.screenshot({ path: `${OUT}/owner-card-email-off-${w}.png` });
    await ctx.close();

    // 2. email live and the email queued: the pop-up, once; closing it is kept on the server
    sql("update platform_settings set value = 'true' where key = 'email_live'");
    ({ ctx, p } = await open(b, w, "owner@glow.test"));
    await popup(p).waitFor({ timeout: 8000 }).catch(() => null);
    check(`${w} owner, email queued and live: the pop-up shows`, (await popup(p).count()) === 1);
    const text = (await popup(p).innerText().catch(() => ""));
    check(`${w} pop-up names where it went and how long it works`, text.includes("owner@glow.test") && /It downloads your export until/.test(text), text.replace(/\s+/g, " "));
    // touch targets of at least 44 px on a phone (UX-19); desktop keeps the design system's 36 px buttons
    if (w < 500) check(`${w} pop-up: one action of at least 44 px`, await p.getByRole("button", { name: "OK" }).evaluate((e) => e.getBoundingClientRect().height >= 44).catch(() => false));
    else check(`${w} pop-up: one action`, (await popup(p).getByRole("button").filter({ hasNotText: "close" }).count()) >= 1);
    check(`${w} pop-up: no sideways scroll`, await noScroll(p));
    await p.screenshot({ path: `${OUT}/owner-popup-${w}.png` });
    await p.getByRole("button", { name: "OK" }).click(); await p.waitForTimeout(1200);
    check(`${w} pop-up closes`, (await popup(p).count()) === 0);
    check(`${w} closing is kept on the server`, sql(`select owner_notice_seen_at is not null from business_export_jobs where id = '${JOB}'`) === "t");
    await p.reload(); await p.waitForTimeout(3000);
    check(`${w} the pop-up doesn't come back`, (await popup(p).count()) === 0);
    check(`${w} owner: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await ctx.close();
    sql("update platform_settings set value = 'false' where key = 'email_live'");

    // 3. staff: no pop-up, and told only the owner can ask
    ({ ctx, p } = await open(b, w, "staff@glow.test"));
    sql(`update business_export_jobs set owner_notice_seen_at = null where id = '${JOB}'`);
    await p.goto(`${APP}/app/settings/security/data`); await p.waitForTimeout(2500);
    check(`${w} staff: only the owner can ask`, (await p.locator("body").innerText()).includes("Only the owner can ask for a whole business export"));
    check(`${w} staff: no pop-up and no way to open the export`, (await popup(p).count()) === 0 && (await p.getByRole("button", { name: "Open files" }).count()) === 0);
    await ctx.close();

    // 4. the Zella Voice admin: no request form; the approval shows only who asked and when
    ({ ctx, p } = await open(b, w, "admin@zella.test"));
    await p.goto(`${APP}/settings/tenants/data`); await p.waitForTimeout(3000);
    const admin = await p.locator("body").innerText();
    check(`${w} admin: no request form`, (await p.getByRole("button", { name: "Request export" }).count()) === 0 && !admin.includes("Business to export"));
    check(`${w} admin: no download`, (await p.getByRole("button", { name: "Download" }).count()) === 0);
    check(`${w} admin: who asked is shown`, admin.includes("The business's owner"));
    await p.getByRole("button", { name: "Approve" }).first().click(); await p.waitForTimeout(800);
    const dlg = await p.getByRole("dialog").innerText().catch(() => "");
    check(`${w} admin approval: who asked and when, never the contents`, /Asked by the business's owner on/i.test(dlg) && !/Asked by the business owner\b(?! on)/.test(dlg.replace("Asked by the business's owner", "")), dlg.replace(/\s+/g, " ").slice(0, 200));
    // and never anything of the export itself: no file, table, path, row or download (CodeAnt, PR #269)
    check(`${w} admin approval: no export contents`, !/\.json|\.csv|manifest|tables\/|\/tables|business-exports|row(s)? of|download/i.test(dlg), dlg.replace(/\s+/g, " ").slice(0, 200));
    check(`${w} admin: no sideways scroll`, await noScroll(p));
    await p.screenshot({ path: `${OUT}/admin-approve-${w}.png` });
    await ctx.close();
  }
  sql("update platform_settings set value = 'false' where key = 'email_live'");
  await b.close();
  console.log(out.join("\n")); if (out.some((l) => l.startsWith("FAIL"))) process.exit(1);
})();
