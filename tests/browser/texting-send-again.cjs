// M10 "Fix the registration" (D-93): an owner or admin sees what the carriers said on Settings > SMS, email and messages
// > Messaging setup and taps "Send it again"; the page says it was sent to Zella Voice only after the server recorded
// it, and never that it was resubmitted; a manager sees the state but no button. Real browser against the local stand
// in over an ISOLATED test database with sql/zella_texting_registration.sql and
// sql/zella_texting_registration_send_again.sql applied. Phone (360) and desktop (1280), deviceScaleFactor 2. Nothing
// is sent and no provider is called.
// Usage: ZDB=<test db> ZBIZ=<business id> OWNER=<email> ADMIN=<email> MANAGER=<email> APP_URL=... BACKEND_URL=...
//        SHOTS=<folder> node tests/browser/texting-send-again.cjs
const path = require("path");
const k = require("./real-kit.cjs");
const SHOTS = process.env.SHOTS ?? path.join(__dirname, "out", "texting-send-again");
const { ZBIZ: BIZ, OWNER, ADMIN, MANAGER } = process.env;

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
// the carriers asked for a change (fixture on the isolated database: what an admin records with the audited function)
function rejected() {
  k.sql(`insert into public.texting_registrations (business_id, status, submitted_at, rejected_at, rejection_reason, updated_at)
         values ('${BIZ}', 'rejected', now() - interval '3 days', now() - interval '1 hour', 'The sample messages must show how people opt out, for example Reply STOP to opt out.', now())
         on conflict (business_id) do update set status = 'rejected', rejected_at = now() - interval '1 hour', rejection_reason = excluded.rejection_reason, fix_requested_at = null, fix_requested_by = null, fix_note = null`);
}

(async () => {
  k.guard();
  if (!/^[0-9a-f-]{36}$/.test(BIZ ?? "") || !OWNER || !ADMIN || !MANAGER) throw new Error("set ZBIZ, OWNER, ADMIN and MANAGER");
  require("fs").mkdirSync(SHOTS, { recursive: true });
  const browser = await k.chromium.launch();
  for (const [width, who] of [[360, OWNER], [1280, ADMIN]]) {
    rejected();
    let ctx = await context(browser, width); let p = await k.page(ctx);
    await k.signIn(p, who);
    await p.goto(k.APP + "/app/settings/messages/config");
    await p.waitForSelector("button:has-text('Send it again')");
    await p.waitForTimeout(300);
    await p.screenshot({ path: path.join(SHOTS, `${width}-1-needs-change.png`), fullPage: true });
    k.check(`${width}: the state is a word and the carriers' words are shown`, await p.isVisible("text=Needs a change") && await p.isVisible("text=Reply STOP to opt out"));
    await p.click("button:has-text('Send it again')");
    await p.waitForSelector("[role=dialog]");
    await p.waitForTimeout(600);   // the dialog has finished opening
    await p.screenshot({ path: path.join(SHOTS, `${width}-2-confirm.png`) });
    await p.locator("[role=dialog] button:has-text('Send it again')").click();
    await p.waitForSelector("text=Sent to Zella Voice.");
    await p.waitForTimeout(300);
    await p.screenshot({ path: path.join(SHOTS, `${width}-3-sent.png`), fullPage: true });
    k.check(`${width}: the server recorded the request from this person; the status is still rejected (NN-11)`,
      k.sql(`select r.status || '/' || u.email from public.texting_registrations r join auth.users u on u.id = r.fix_requested_by where r.business_id = '${BIZ}'`) === `rejected/${who}`);
    k.check(`${width}: the page never says resubmitted or approved`, !/resubmitted|registration is approved/i.test(await p.innerText("body")));
    k.check(`${width}: the button is gone while the request is open`, !(await p.isVisible("button:has-text('Send it again')")) && await p.isVisible("text=An owner or admin asked Zella Voice to send it again"));
    k.check(`${width}: no page errors`, p.errors.length === 0, p.errors.join(" | "));
    await ctx.close();

    rejected();
    ctx = await context(browser, width); p = await k.page(ctx);
    await k.signIn(p, MANAGER);
    await p.goto(k.APP + "/app/settings/messages/config");
    await p.waitForSelector("text=Needs a change");
    k.check(`${width}: a manager sees the state but no Send it again`, !(await p.isVisible("button:has-text('Send it again')")) && await p.isVisible("text=An owner or admin can fix it"));
    await p.screenshot({ path: path.join(SHOTS, `${width}-4-manager.png`), fullPage: true });
    await ctx.close();
  }
  await browser.close();
  console.log(`${k.failures() ? "FAILED" : "ok"}: ${k.failures()} failed`);
  process.exit(k.failures() ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
