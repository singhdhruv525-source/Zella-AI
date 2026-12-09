// D-92 (owner, 4 Dec 2026) in a browser, against the local stand-in and an ISOLATED test database (never production):
// the export email's link opens /export#j=&t= with no sign in; opening it asks the server for nothing (a mail scanner
// gets nothing); the button hands out the files and the download is audited without the code; an expired, a wrong
// and a malformed link fail in words. Screenshots at 360 and 1280 px, scale 2. Nothing is sent.
//   ZDB=<isolated test db> APP=http://localhost:5199 BACKEND=http://localhost:54321 node tests/browser/export-link.cjs <outDir>
// Needs sql/zella_export_owner_delivery.sql applied, the export e6000000-0000-4000-8000-000000000001 seeded with a
// link whose code is "11" x 32 and an expired one whose code is "22" x 32 (hashes only), and export-link running.
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const { execFileSync } = require("child_process");
const fs = require("fs");
const APP = process.env.APP ?? "http://localhost:5199";
const BACKEND = process.env.BACKEND ?? "http://localhost:54321";
const DB = process.env.ZDB;
if (!DB || !/^z[a-z0-9_]+$/.test(DB)) { console.error("ZDB must name an isolated test database"); process.exit(2); }
const sql = (q) => execFileSync("psql", ["-X", "-h", "/var/lib/postgresql/zella-sec", "-p", "55433", "-U", "postgres", "-d", DB, "-qtAc", q]).toString().trim();
const OUT = process.argv[2]; fs.mkdirSync(OUT, { recursive: true });
const JOB = "e6000000-0000-4000-8000-000000000001";
const GOOD = "11".repeat(32), EXPIRED = "22".repeat(32), WRONG = "33".repeat(32);
const out = []; const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x ? ": " + x : ""}`);

async function page(b, w) {
  const ctx = await b.newContext({ viewport: { width: w, height: w < 500 ? 812 : 900 }, deviceScaleFactor: 2, isMobile: w < 500, hasTouch: w < 500, reducedMotion: "reduce" });
  const calls = [];
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const rq = r.request(), u = new URL(rq.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    if (u.pathname.includes("/functions/v1/export-link")) calls.push(rq.method());
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try {
      const res = await fetch(t.href, { method: rq.method(), headers: rq.headers(), body: ["GET", "HEAD"].includes(rq.method()) ? undefined : rq.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
    } catch { await r.abort(); }
  });
  const p = await ctx.newPage(); p.setDefaultTimeout(15000);
  p.errors = []; p.on("pageerror", (e) => p.errors.push(e.message));
  return { ctx, p, calls };
}
const noScroll = (p) => p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);

(async () => {
  // the export's two files, held by the stand in (test only)
  for (const f of ["manifest.json", "tables/calls/0001.json"]) {
    await fetch(`${BACKEND}/storage/v1/object/business-exports/${JOB}/${f}`, { method: "POST", headers: { "Content-Type": "application/json" }, body: "{}" });
  }
  const b = await chromium.launch();
  for (const w of [360, 1280]) {
    const before = Number(sql(`select count(*) from audit_logs where entity_id = '${JOB}' and action = 'export.downloaded'`));
    let { ctx, p, calls } = await page(b, w);
    await p.goto(`${APP}/export#j=${JOB}&t=${GOOD}`); await p.waitForTimeout(2500);
    check(`${w} the link opens with no sign in, on one button`, (await p.getByRole("button", { name: "Download your export" }).count()) === 1
      && !(await p.locator("body").innerText()).includes("Password"));
    check(`${w} opening the page asks the server for nothing (a mail scanner gets nothing)`, calls.length === 0, calls.join(","));
    check(`${w} the code leaves the address bar`, !p.url().includes(GOOD) && new URL(p.url()).search === "", p.url());
    check(`${w} nothing is audited before the button`, Number(sql(`select count(*) from audit_logs where entity_id = '${JOB}' and action = 'export.downloaded'`)) === before);
    check(`${w} button at least 44 px on a phone`, w > 500 || await p.getByRole("button", { name: "Download your export" }).evaluate((e) => e.getBoundingClientRect().height >= 44));
    check(`${w} no sideways scroll`, await noScroll(p));
    await p.screenshot({ path: `${OUT}/export-link-before-${w}.png` });
    await p.getByRole("button", { name: "Download your export" }).click(); await p.waitForTimeout(2500);
    const after = await p.locator("body").innerText();
    check(`${w} after the button: the files`, after.includes("Your export is ready") && after.includes("manifest.json") && after.includes("tables/calls/0001.json"), after.replace(/\s+/g, " ").slice(0, 200));
    check(`${w} one POST, only on the press`, calls.length === 1 && calls[0] === "POST", calls.join(","));
    const audit = sql(`select count(*) || '|' || bool_and(new_data ->> 'via' = 'email_link' and new_data::text !~ '[0-9a-f]{64}') from audit_logs where entity_id = '${JOB}' and action = 'export.downloaded' and created_at > now() - interval '1 minute'`);
    check(`${w} the download is audited with its time, never the code`, Number(audit.split("|")[0]) >= 1 && /\|(t|true)$/.test(audit), audit);
    check(`${w} no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await p.screenshot({ path: `${OUT}/export-link-after-${w}.png` });
    await ctx.close();

    for (const [name, code, words] of [["expired", EXPIRED, "This link has expired"], ["wrong", WRONG, "This link doesn't open an export"]]) {
      ({ ctx, p, calls } = await page(b, w));
      await p.goto(`${APP}/export#j=${JOB}&t=${code}`); await p.waitForTimeout(2000);
      await p.getByRole("button", { name: "Download your export" }).click(); await p.waitForTimeout(2000);
      const t = await p.locator("body").innerText();
      check(`${w} a ${name} link fails in words, with no files`, t.includes(words) && !t.includes("manifest.json"), t.replace(/\s+/g, " ").slice(0, 160));
      if (name === "expired") await p.screenshot({ path: `${OUT}/export-link-expired-${w}.png` });
      await ctx.close();
    }
    ({ ctx, p, calls } = await page(b, w));
    await p.goto(`${APP}/export#j=${JOB}&t=nothex`); await p.waitForTimeout(2000);
    check(`${w} a malformed link says so and offers no button`, (await p.locator("body").innerText()).includes("This link doesn't open an export")
      && (await p.getByRole("button", { name: "Download your export" }).count()) === 0 && calls.length === 0);
    await ctx.close();
  }
  await b.close();
  console.log(out.join("\n")); if (out.some((l) => l.startsWith("FAIL"))) process.exit(1);
})();
