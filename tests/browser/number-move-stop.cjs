// M8 "Stop the move" (D-93): an owner or admin of the business sees an open move of its own number on Settings > Phone
// system > Phone numbers and stops it; the page says it stopped only after the server did; the receiving business is
// never named; a manager sees no move. Real browser against the local stand in over an ISOLATED test database with
// sql/zella_number_moves.sql and sql/zella_business_number_moves.sql applied. Phone (360) and desktop (1280),
// deviceScaleFactor 2. Nothing is sent and no provider is called.
// Usage: ZDB=<test db> ZBIZ=<business> ZTO=<receiving business> ZNUMBER=<phone number id> ZOPS=<telephony admin id>
//        ZPARTNER=<partner id> OWNER=<email> ADMIN=<email> MANAGER=<email> APP_URL=... BACKEND_URL=... SHOTS=<folder>
//        node tests/browser/number-move-stop.cjs
const path = require("path");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "number-move-stop");
const { ZBIZ: BIZ, ZTO: TO, ZNUMBER: NUMBER, ZOPS: OPS, ZPARTNER: PARTNER, OWNER, ADMIN, MANAGER } = process.env;
const id = (v) => /^[0-9a-f-]{36}$/.test(v ?? "");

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
// a move prepared (and, when asked, approved) by Zella Voice on the isolated database, as the server. After the
// business stopped a move of the number, new consent counts only from the minute after the stop's minute (D-234), and
// a consent time ahead of now is refused (CONSENT_IN_FUTURE): so it waits until that minute has come, then records the
// consent at that minute (as the admin form would, to the minute)
async function move(approve) {
  const wait = Number(k.sql(`select coalesce(ceil(extract(epoch from date_trunc('minute', max(stopped_at)) + interval '1 minute' - now())), 0) from public.number_moves where phone_number_id = '${NUMBER}' and from_business = '${BIZ}' and stopped_at is not null`));
  if (wait > 0) await new Promise((r) => setTimeout(r, wait * 1000 + 500));
  const consent = `greatest(date_trunc('minute', now()), (select date_trunc('minute', max(stopped_at)) + interval '1 minute' from public.number_moves where phone_number_id = '${NUMBER}' and from_business = '${BIZ}' and stopped_at is not null))`;
  const m = k.sql(`set role service_role; select public.zella_number_move_prepare('${OPS}', '${NUMBER}', '${TO}', 'Owner Pat agreed by phone, ticket 2002', ${consent}, 'Business changed hands') ->> 'id'`).split("\n").pop();
  if (!/^[0-9a-f-]{36}$/.test(m)) throw new Error(`the move was not prepared: ${m}`);
  if (approve) k.sql(`set role service_role; select public.zella_number_move_decide('${PARTNER}', '${m}', true, 'Consent checked')`);
  return m;
}

(async () => {
  k.guard();
  if (![BIZ, TO, NUMBER, OPS, PARTNER].every(id) || !OWNER || !ADMIN || !MANAGER) throw new Error("set ZBIZ, ZTO, ZNUMBER, ZOPS, ZPARTNER, OWNER, ADMIN and MANAGER");
  require("fs").mkdirSync(SHOTS, { recursive: true });
  const toName = k.sql(`select name from public.businesses where id = '${TO}'`);
  const browser = await k.chromium.launch();
  for (const [width, who, approve] of [[360, OWNER, true], [1280, ADMIN, false]]) {
    const m = await move(approve);
    let ctx = await context(browser, width); let p = await k.page(ctx);
    await k.signIn(p, who);
    await p.goto(k.APP + "/app/settings/phone/numbers");
    await p.waitForSelector("button:has-text('Stop the move')");
    await p.waitForTimeout(300);
    await p.screenshot({ path: path.join(SHOTS, `${width}-1-move.png`), fullPage: true });
    k.check(`${width}: the move shows its stage as words`, await p.isVisible(approve ? "text=Approved: on hold" : "text=Waiting for Zella Voice to approve"));
    k.check(`${width}: the receiving business is never named on the page`, !(await p.content()).includes(toName));
    await p.click("button:has-text('Stop the move')");
    await p.waitForSelector("[role=dialog]");
    await p.waitForTimeout(600);   // the dialog has finished opening
    await p.screenshot({ path: path.join(SHOTS, `${width}-2-confirm.png`) });
    await p.locator("[role=dialog] button:has-text('Stop the move')").click();
    await p.waitForSelector("text=Move stopped.");
    await p.waitForTimeout(300);
    await p.screenshot({ path: path.join(SHOTS, `${width}-3-stopped.png`), fullPage: true });
    k.check(`${width}: the server stopped it, recorded as this person`, k.sql(`select m.status || '/' || u.email from public.number_moves m join auth.users u on u.id = m.stopped_by where m.id = '${m}'`) === `cancelled/${who}`);
    k.check(`${width}: the move card is gone after the stop`, !(await p.isVisible("button:has-text('Stop the move')")));
    k.check(`${width}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await ctx.close();

    await move(false);
    ctx = await context(browser, width); p = await k.page(ctx);
    await k.signIn(p, MANAGER);
    await p.goto(k.APP + "/app/settings/phone/numbers");
    await p.waitForSelector("text=Your numbers");
    k.check(`${width}: a manager sees no move and no Stop the move`, !(await p.isVisible("button:has-text('Stop the move')")));
    await p.screenshot({ path: path.join(SHOTS, `${width}-4-manager.png`), fullPage: true });
    await ctx.close();
    // the open move from the manager check is cancelled by Zella Voice before the next width (fixture only)
    k.sql(`set role service_role; select public.zella_number_move_cancel('${OPS}', id, 'Test clean up') from public.number_moves where phone_number_id = '${NUMBER}' and status in ('prepared', 'approved')`);
  }
  await browser.close();
  console.log(`${k.failures() ? "FAILED" : "ok"}: ${k.failures()} failed`);
  process.exit(k.failures() ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
