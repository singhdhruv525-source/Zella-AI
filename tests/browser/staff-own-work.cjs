// Who assigns work and whose work it is (D-91, D-231; finding R1-1), as a manager and as a staff member, at 360 and 1280 wide,
// against an ISOLATED database with tests/browser/record-assign-fixture.sql, tests/browser/staff-own-work-fixture.sql,
// sql/zella_private_record_access.sql and sql/zella_staff_own_work.sql, served by local-backend.mjs. Nothing is sent anywhere.
// Run: [APP=http://localhost:5199 BACKEND=http://localhost:54321] node tests/browser/staff-own-work.cjs [screenshot dir]
const APP = process.env.APP ?? "http://localhost:5199", BACKEND = process.env.BACKEND ?? "http://localhost:54321", OUT = process.argv[2];
// QA-1: test sign-ins and writes go only to this machine, never to a hosted project
for (const [name, url] of [["APP", APP], ["BACKEND", BACKEND]]) {
  let host = ""; try { host = new URL(url).hostname; } catch { /* not a URL: refused below */ }
  if (!["localhost", "127.0.0.1", "[::1]"].includes(host)) { console.error(`Refusing to run: ${name} must be on this machine, not ${url}`); process.exit(2); }
}
const { chromium } = require("playwright");
const BIZ = "d9100000-0000-0000-0000-0000000000a1", JOB = "d9100000-0000-0000-0000-0000000001a1", OPEN = "d9100000-0000-0000-0000-0000000001a2";
let pass = 0, fail = 0;
const check = (ok, name, extra = "") => { if (ok) { pass++; console.log("PASS " + name); } else { fail++; console.log("FAIL " + name + (extra ? ` (${extra})` : "")); } };

async function login(b, email, width) {
  const ctx = await b.newContext({ viewport: { width, height: width < 600 ? 780 : 900 }, deviceScaleFactor: 2, isMobile: width < 600, hasTouch: width < 600 });
  await ctx.addInitScript((id) => localStorage.setItem("zella.lastBusiness", id), BIZ);
  const tokens = {};
  await ctx.route("https://zlocal.supabase.co/**", async (route) => {
    const q = route.request();
    if (q.headers().authorization) tokens.auth = q.headers().authorization;
    const r = await fetch(q.url().replace("https://zlocal.supabase.co", BACKEND), { method: q.method(), headers: q.headers(), body: ["GET", "HEAD"].includes(q.method()) ? undefined : q.postDataBuffer() });
    await route.fulfill({ status: r.status, headers: Object.fromEntries(r.headers.entries()), body: Buffer.from(await r.arrayBuffer()) });
  });
  const p = await ctx.newPage(); const errors = []; p.on("pageerror", (e) => errors.push(String(e)));
  await p.goto(APP + "/app"); await p.fill('input[type="email"]', email);
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1"); await p.click('button[type="submit"]');
  await p.waitForTimeout(3000);
  return { ctx, p, errors, tokens };
}

const noSideScroll = (p) => p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);

(async () => {
  const b = await chromium.launch();
  const openCb = async (p, name) => { await p.goto(APP + "/app/callbacks"); await p.waitForTimeout(2500); await p.locator(".zv").getByText(name).first().click(); await p.getByRole("button", { name: /^(Update|Details)$/ }).first().click(); await p.waitForSelector('[role="dialog"]'); await p.waitForTimeout(900); return p.locator('[role="dialog"]').last(); };
  for (const width of [360, 1280]) {
    let s = await login(b, "manager@d91.test", width);
    let d = await openCb(s.p, "Lee Mine");
    check(await d.locator('select[aria-label="Assigned to"]').count() === 1, width + ": the manager gets the callback's picker");
    await s.ctx.close();
    s = await login(b, "staff@d91.test", width);
    d = await openCb(s.p, "Pat Theirs");
    let t = await d.innerText();
    check(/assigned to Maya Manager/.test(t) && !/No answer|Cancel callback|Move callback/.test(t), width + ": staff see whose callback it is and no way to change it", t.slice(0, 300));
    check(await d.locator("select").count() === 0, width + ": staff get no picker");
    if (OUT) await s.p.screenshot({ path: OUT + "/callback-theirs-" + width + ".png" });
    d = await openCb(s.p, "Lee Mine"); t = await d.innerText();
    check(/No answer/.test(t) && await d.locator('select[aria-label="Assigned to"]').count() === 0, width + ": staff work their own callback, without a picker");
    if (OUT) await s.p.screenshot({ path: OUT + "/callback-mine-" + width + ".png" });
    await d.getByRole("button", { name: "Waiting on them" }).click(); await s.p.waitForTimeout(1500);
    check(/Waiting on the customer/.test(await s.p.locator("body").innerText()), width + ": and it saves");
    await s.p.goto(APP + "/app/leads"); await s.p.waitForTimeout(2500);
    await s.p.getByText("Pat Theirs").first().click(); await s.p.waitForSelector('[role="dialog"]'); await s.p.waitForTimeout(900);
    d = s.p.locator('[role="dialog"]').last(); t = await d.innerText();
    check(!/Mark lost|Mark converted/.test(t) && /An owner, admin or manager assigns leads/.test(t), width + ": staff can't close or assign someone's lead", t.slice(0, 400));
    if (OUT) await s.p.screenshot({ path: OUT + "/lead-theirs-" + width + ".png" });
    check(await noSideScroll(s.p), width + ": no sideways scroll");
    const refused = await fetch(BACKEND + "/rest/v1/rpc/zella_reassign_callback", { method: "POST", headers: { "content-type": "application/json", apikey: "sb_publishable_local_test_only", authorization: s.tokens.auth ?? "" }, body: JSON.stringify({ p_callback_id: "d9100000-0000-0000-0000-0000000003a2", p_to_user: "d9100000-0000-0000-0000-00000000000c" }) }).then((r) => r.text());
    check(/ASSIGN_NOT_ALLOWED/.test(refused), width + ": the server refuses taking the callback anyway", refused.slice(0, 150));
    check(s.errors.length === 0, width + ": no page errors", s.errors.join("; "));
    await s.ctx.close();
  }
  await b.close(); console.log(pass + " passed, " + fail + " failed"); process.exit(fail ? 1 : 0);
})();
