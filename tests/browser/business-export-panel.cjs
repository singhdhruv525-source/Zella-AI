// Settings > Data lifecycle > Whole business export (owner decision, 4 Dec 2026): Zella Voice staff never open or
// download a business's export. Browser check and screenshots at 360 and 1280 px, scale 2. Test only: sign in goes to
// the local Supabase stand-in (isolated test database); the export list is answered inside the browser from made up
// rows, and nothing is written anywhere.
//   node tests/browser/business-export-panel.cjs <outDir>
//   env APP (default http://localhost:5199), BACKEND (default http://localhost:54321)
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const fs = require("fs");
const APP = process.env.APP ?? "http://localhost:5199";
const BACKEND = process.env.BACKEND ?? "http://localhost:54321";
const OUT = process.argv[2]; fs.mkdirSync(OUT, { recursive: true });
const out = []; const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x ? ": " + x : ""}`);
const days = (d) => new Date(Date.now() + d * 86_400_000).toISOString();
const job = (n, o) => ({ id: `e3000000-0000-4000-8000-00000000000${n}`, business_id: `e1000000-0000-4000-8000-00000000000${n}`, business_name: "Glow Dental",
  status: "ready", requested_by: "b2300000-0000-4000-8000-000000000008", request_reason: "The owner asked for a copy", decided_by: null, decided_at: null,
  decision_reason: null, attempts: 1, started_at: days(-1), finished_at: days(-1), expires_at: days(6), last_error: null, created_at: days(-1),
  progress: { tables: 0, tablesTotal: null, files: 0, filesTotal: null }, mine: false, ...o });
const STATUS = { available: true, days: 7, canDecide: true, jobs: [
  job(1, {}), job(2, { business_name: "Harbor Plumbing", status: "requested", expires_at: null, finished_at: null, started_at: null }),
  job(3, { business_name: "Sunrise Salon", status: "ready", mine: true }) ] };

async function open(b, w) {
  const ctx = await b.newContext({ viewport: { width: w, height: w < 500 ? 812 : 900 }, deviceScaleFactor: 2, isMobile: w < 500, hasTouch: w < 500, reducedMotion: "reduce" });
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const rq = r.request(), u = new URL(rq.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    let args = {}; try { args = JSON.parse(rq.postData() ?? "{}") ?? {}; } catch { /* none */ }
    if (u.pathname.endsWith("/owner-provision-business") && args.action === "export_status") {
      return r.fulfill({ status: 200, contentType: "application/json", headers: { "access-control-allow-origin": "*" }, body: JSON.stringify(STATUS) });
    }
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try {
      const res = await fetch(t.href, { method: rq.method(), headers: rq.headers(), body: ["GET", "HEAD"].includes(rq.method()) ? undefined : rq.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
    } catch { await r.abort(); }
  });
  const p = await ctx.newPage(); p.setDefaultTimeout(15000);
  p.errors = []; p.on("pageerror", (e) => p.errors.push(e.message));
  await p.goto(APP + "/"); await p.fill('input[type="email"]', "admin@zella.test");
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1"); await p.click('button[type="submit"]'); await p.waitForTimeout(2500);
  return { ctx, p };
}

(async () => {
  const b = await chromium.launch();
  for (const w of [360, 1280]) {
    const { ctx, p } = await open(b, w);
    await p.goto(`${APP}/settings/tenants/data`); await p.waitForTimeout(3000);
    const card = p.locator("section, .zs-card, div").filter({ hasText: "Whole business export" }).last();
    const text = await p.locator("body").innerText();
    check(`${w}: the card is shown`, text.includes("Whole business export"));
    check(`${w}: it says Zella Voice can't open or download the export`, text.includes("Zella Voice can't open or download it"));
    check(`${w}: no Download button for a ready export (also not for the admin who asked)`, (await p.getByRole("button", { name: "Download" }).count()) === 0);
    check(`${w}: no state says download`, !/download/i.test((await card.innerText().catch(() => text)).replace("open or download it", "").replace("nobody can download an export", "")));
    check(`${w}: approving is still offered`, (await p.getByRole("button", { name: "Approve" }).count()) >= 1);
    check(`${w}: no sideways page scroll`, await p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1));
    check(`${w}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await card.scrollIntoViewIfNeeded().catch(() => {});
    await p.locator("text=Whole business export").first().scrollIntoViewIfNeeded();
    await p.screenshot({ path: `${OUT}/business-export-${w}.png`, fullPage: false });
    await ctx.close();
  }
  await b.close();
  console.log(out.join("\n")); if (out.some((l) => l.startsWith("FAIL"))) process.exit(1);
})();
