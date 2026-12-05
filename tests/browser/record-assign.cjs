// Owner decision D-91: only owners, admins and managers assign records. Against an ISOLATED database with
// tests/browser/record-assign-fixture.sql and sql/zella_private_record_access.sql, served by local-backend.mjs (real
// row security and functions; nothing is sent anywhere). At 360 and 1280 wide (deviceScaleFactor 2):
// - the manager gets the Assigned to picker; the staff member sees who has the job as text, with no picker;
// - the staff member still edits and saves their own job;
// - the server refuses the staff member's direct assignment call anyway (UX-3).
// Run: [APP=http://localhost:5199 BACKEND=http://localhost:54321] node tests/browser/record-assign.cjs [screenshot dir]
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

async function openJob(p) {
  await p.goto(APP + "/app/records/d91jobs"); await p.waitForTimeout(2500);
  await p.locator("tr", { hasText: "Fix the kitchen tap" }).first().click();
  await p.waitForSelector("#ba-record-form", { timeout: 8000 });
  await p.waitForTimeout(800);
}
const assignField = (p) => p.locator("#ba-record-form .ba-field", { has: p.locator("span", { hasText: /^Assigned to$/ }) }).first();
const noSideScroll = (p) => p.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1);

(async () => {
  const b = await chromium.launch();
  for (const width of [360, 1280]) {
    // manager: the picker
    let s = await login(b, "manager@d91.test", width);
    await openJob(s.p);
    check(await assignField(s.p).locator("select").count() === 1, `${width}: the manager gets the Assigned to picker`);
    check(await noSideScroll(s.p), `${width}: manager view, no sideways page scroll`);
    if (OUT) await s.p.screenshot({ path: `${OUT}/record-assign-manager-${width}.png` });
    check(s.errors.length === 0, `${width}: manager view, no page errors`, s.errors.join("; "));
    await s.ctx.close();

    // staff: text, no picker; saves their own job; the server refuses a direct assignment
    s = await login(b, "staff@d91.test", width);
    await openJob(s.p);
    const field = assignField(s.p);
    check(await field.locator("select").count() === 0, `${width}: staff get no Assigned to picker`);
    check(/Sam Staff/.test(await field.innerText()) && /An owner, admin or manager assigns work\./.test(await field.innerText()),
      `${width}: staff see who has the job and who assigns work`, await field.innerText());
    check(await noSideScroll(s.p), `${width}: staff view, no sideways page scroll`);
    if (OUT) await s.p.screenshot({ path: `${OUT}/record-assign-staff-${width}.png` });
    await s.p.locator("#ba-record-form input").first().fill(`Fix the kitchen tap (${width})`);
    await s.p.click('button[type="submit"][form="ba-record-form"]');
    await s.p.waitForTimeout(2000);
    const body = await s.p.locator("body").innerText();
    check(/Job saved\./.test(body), `${width}: staff save an edit to their own job`, body.slice(0, 200));
    const refused = await fetch(`${BACKEND}/rest/v1/rpc/zella_save_record`, {
      method: "POST", headers: { "content-type": "application/json", apikey: "sb_publishable_local_test_only", authorization: s.tokens.auth ?? "" },
      body: JSON.stringify({ p_business_id: BIZ, p_type_key: "d91jobs", p_id: OPEN, p_title: "Quote a new boiler", p_status: null, p_assigned_to: "d9100000-0000-0000-0000-00000000000c", p_due_at: null, p_data: {} }),
    }).then((r) => r.text());
    check(/ASSIGN_NOT_ALLOWED/.test(refused), `${width}: the server refuses staff claiming the unassigned job anyway (UX-3)`, refused.slice(0, 200));
    check(s.errors.length === 0, `${width}: staff view, no page errors`, s.errors.join("; "));
    await s.ctx.close();
  }
  await b.close();
  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})();
