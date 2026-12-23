// M14 "End it now" (D-93): an admin of the business sees Zella Voice support access on Settings > Security and privacy >
// Audit history and ends an open grant; the page says it ended only after the server did; a manager can't open the
// page. Real browser against the local stand in over an ISOLATED test database with sql/zella_support_access.sql and
// sql/zella_support_access_admin_end.sql applied and one open grant on business ZBIZ. Phone (360) and desktop (1280),
// deviceScaleFactor 2. Nothing is sent.
// Usage: ZDB=<test db> ZBIZ=<business id> ADMIN=<admin email> MANAGER=<manager email> APP_URL=... BACKEND_URL=...
//        SHOTS=<folder> node tests/browser/support-access-end.cjs
const path = require("path");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "support-access-end");
const BIZ = process.env.ZBIZ, ADMIN = process.env.ADMIN, MANAGER = process.env.MANAGER;

async function context(browser, width) {
  const ctx = await browser.newContext({ viewport: { width, height: 900 }, deviceScaleFactor: 2 });
  await ctx.route((url) => ["http:", "https:"].includes(url.protocol), async (route) => {
    const req = route.request(); const url = new URL(req.url());
    if (url.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"].includes(url.hostname) ? route.continue() : route.fulfill({ status: 200, body: "" });
    const target = new URL(k.BACKEND); target.pathname = url.pathname; target.search = url.search;
    const r = await fetch(target.href, { method: req.method(), headers: req.headers(), body: ["GET", "HEAD"].includes(req.method()) ? undefined : req.postDataBuffer(), redirect: "error" });
    await route.fulfill({ status: r.status, headers: Object.fromEntries(r.headers.entries()), body: Buffer.from(await r.arrayBuffer()) });
  });
  return ctx;
}

(async () => {
  k.guard();
  if (!/^[0-9a-f-]{36}$/.test(BIZ ?? "") || !ADMIN || !MANAGER) throw new Error("set ZBIZ, ADMIN and MANAGER");
  require("fs").mkdirSync(SHOTS, { recursive: true });
  const openCount = () => Number(k.sql(`select count(*) from public.support_access_grants where business_id = '${BIZ}' and closed_at is null and expires_at > now()`));
  const browser = await k.chromium.launch();
  const WIDTHS = [360, 1280];
  for (const width of WIDTHS) {
    k.check(`${width}: the business has an open grant to start from`, openCount() >= 1);
    let ctx = await context(browser, width); let p = await k.page(ctx);
    await k.signIn(p, ADMIN);
    await p.goto(k.APP + "/app/settings/security/audit");
    await p.waitForSelector("text=Support access");
    await p.waitForSelector("button:has-text('End it now')");
    await p.screenshot({ path: path.join(SHOTS, `${width}-1-open.png`), fullPage: true });
    k.check(`${width}: the open grant shows its state as a word`, await p.isVisible("text=Open now"));
    const before = openCount();
    await p.locator(".zs-access.is-open button:has-text('End it now')").first().click();
    await p.waitForSelector("[role=dialog]");
    await p.waitForTimeout(600);   // the dialog has finished opening (reduced motion off)
    await p.screenshot({ path: path.join(SHOTS, `${width}-2-confirm.png`) });
    k.check(`${width}: the confirm says what ending it does`, await p.isVisible("text=can no longer use this access for ticket")
      && await p.isVisible("text=A page they were already loading may still finish"));
    await p.locator("[role=dialog] button:has-text('End it now')").click();
    await p.waitForSelector("text=/Support access for ticket ZV [0-9A-F]{8} ended\\./");   // endedMessage names the ticket (CodeAnt on #274)
    await p.screenshot({ path: path.join(SHOTS, `${width}-3-ended.png`), fullPage: true });
    k.check(`${width}: the server ended exactly one grant, recorded as the admin`, openCount() === before - 1
      && k.sql(`select new_data ->> 'by' from public.audit_logs where action = 'support.access_closed' and business_id = '${BIZ}' order by created_at desc limit 1`) === "admin");
    k.check(`${width}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await ctx.close();

    ctx = await context(browser, width); p = await k.page(ctx);
    await k.signIn(p, MANAGER);
    await p.goto(k.APP + "/app/settings/security/audit");
    await p.waitForSelector("text=Your role can't open this");
    k.check(`${width}: a manager can't open the page and sees no End it now`, !(await p.isVisible("button:has-text('End it now')")));
    await p.screenshot({ path: path.join(SHOTS, `${width}-4-manager.png`), fullPage: true });
    await ctx.close();
    // another open grant for the next width only (fixture, on the isolated database); none is left after the last one
    if (width !== WIDTHS[WIDTHS.length - 1]) k.sql(`insert into public.support_access_grants (business_id, ticket_id, areas, reason, opened_by, opened_at, expires_at)
           select business_id, ticket_id, areas, reason, opened_by, now() - interval '10 minutes', now() + interval '110 minutes'
           from public.support_access_grants where business_id = '${BIZ}' order by opened_at desc limit 1`);
  }
  await browser.close();
  console.log(`${k.failures() ? "FAILED" : "ok"}: ${k.failures()} failed`);
  process.exit(k.failures() ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
