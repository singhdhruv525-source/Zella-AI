// Test only: the setup wizard's Locations step after a lost save answer, in the development build (vite dev server),
// where React StrictMode runs each effect's cleanup and setup twice. The requests read must still show "Checking
// requests waiting for approval…" and then its answer, or "couldn't be loaded" when it fails. Sign in and every other
// read go to the local Supabase stand-in (localhost:54341, isolated test database, ZTEST_PASSWORD_AAL2=1); the add is
// answered by a dropped connection and the requests read by made up data, both inside the browser, so nothing is saved.
//   cd web && VITE_SUPABASE_URL=https://zlocal.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_local_test_only npx vite --port 5191
//   node tests/browser/wizard-locations-strict.cjs
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const APP = process.env.APP ?? "http://localhost:5191", BACKEND = process.env.BACKEND ?? "http://localhost:54341";
const BIZ = "920d95e4-b23c-41a5-8752-7814da1e5af4";   // the Apex pilot business in the isolated copy
const WAITING = { items: [{ id: "00000000-0000-0000-0000-0000000000a1", name: "Eastside", status: "requested", price_cents: 4900, currency: "USD" }] };
const out = [];
const DELAY_ALLOWANCE = 5000;   // the Locations read on the wizard load takes this long, so the waiting state can be checked
const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x !== "" ? ": " + x : ""}`);

async function lostSave(b, requestsFail) {
  const ctx = await b.newContext({ viewport: { width: 1280, height: 900 } });
  // Locations reads asked for while holdLoad is on (the wizard's own, at load, however long the load takes) are held, so
  // the waiting state is there to check on a slow machine too (a fixed 4 s window missed reads asked at 5 s)
  let lost = false, holdLoad = false;
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const req = r.request(), u = new URL(req.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    if (u.pathname.endsWith("/rpc/zella_location_add_with_number")) { lost = true; return r.abort("connectionreset"); }
    if (holdLoad && u.pathname.endsWith("/rpc/zella_location_allowance")) await new Promise((res) => setTimeout(res, DELAY_ALLOWANCE));
    if (lost && u.pathname.endsWith("/rpc/zella_location_requests")) {
      await new Promise((res) => setTimeout(res, 600));   // a read that takes a moment, so the checking state shows
      return requestsFail ? r.fulfill({ status: 500, contentType: "application/json", body: JSON.stringify({ message: "TEST_FAILURE", code: "XX000" }) })
        : r.fulfill({ status: 200, contentType: "application/json", body: JSON.stringify(WAITING) });
    }
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try { const res = await fetch(t.href, { method: req.method(), headers: req.headers(), body: ["GET", "HEAD"].includes(req.method()) ? undefined : req.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
    } catch { await r.abort(); }
  });
  const p = await ctx.newPage(); p.setDefaultTimeout(20000);
  const errors = []; p.on("pageerror", (e) => errors.push(e.message));
  await p.goto(APP + "/"); await p.fill('input[type="email"]', "admin@zella.test");
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1"); await p.click('button[type="submit"]'); await p.waitForTimeout(3000);
  check("development build runs in StrictMode", await p.evaluate(() => Boolean(document.querySelector("script[src*='@vite/client']"))));
  // the address names Locations: while its read runs the wizard says it is opening Locations, with no step form to edit
  holdLoad = true;
  await p.goto(`${APP}/businesses/${BIZ}/setup/locations`); await p.locator('nav[aria-label="Setup steps"]').waitFor(); await p.waitForTimeout(1500);
  const tagW = requestsFail ? "second" : "first";
  check(`${tagW} load: while the Locations read runs, the wizard says it is opening Locations`, (await p.locator('[role="status"]', { hasText: "Opening Locations…" }).count()) === 1);
  check(`${tagW} load: no editable step form while it waits`, (await p.locator(".wiz-main input:not([disabled]), .wiz-main select:not([disabled]), .wiz-main textarea:not([disabled])").count()) === 0,
    `${await p.locator(".wiz-main input:not([disabled])").count()} inputs`);
  holdLoad = false;   // reads asked from here on answer at once
  // then the wizard opens it (and stays on it), never its resume step, whichever read ends first
  await p.waitForTimeout(DELAY_ALLOWANCE + 1500);
  const opened = await p.locator('nav[aria-label="Setup steps"] [aria-current="step"]').textContent().catch(() => "");
  check(`${requestsFail ? "second" : "first"} load: the address opens the Locations step`, /Locations/.test(opened) && (await p.locator("#lc-wiz-h").count()) === 1, opened.trim());
  await p.locator("#lc-wiz-h").waitFor({ timeout: 3000 });
  await p.locator(".lc-slot").first().click();
  const form = p.locator(".lc-wform:not(.is-saved)").last();
  await form.locator("input").nth(0).fill("Eastside");
  await form.locator("input").nth(1).fill("12 Harbor Road");
  await form.locator("input").nth(2).fill("Springfield");
  await p.locator('textarea[placeholder="Who asked, and how"]').fill("Owner asked by phone");
  await p.locator("button", { hasText: "Save and continue" }).first().click();
  const box = p.locator('[aria-label="Waiting for approval"]');
  const checking = await box.locator("text=Checking requests waiting for approval…").waitFor({ timeout: 5000 }).then(() => true, () => false);
  const tag = requestsFail ? "requests read fails" : "requests read answers";
  check(`${tag}: the step says it is checking while the read runs`, checking);
  const answer = requestsFail ? box.locator("text=The requests waiting for approval couldn't be loaded.") : box.locator("text=Eastside, an extra location sent to the Zella Voice owner or partner for approval.");
  check(`${tag}: then shows the answer`, await answer.waitFor({ timeout: 8000 }).then(() => true, () => false));
  check(`${tag}: the form stays`, (await p.locator(".lc-wform:not(.is-saved)").count()) === 1);
  check(`${tag}: no page errors`, errors.length === 0, errors.slice(0, 2).join(" | "));
  await ctx.close();
}

(async () => {
  const b = await chromium.launch();
  process.on("unhandledRejection", (e) => { console.log(out.join("\n")); console.log("STOPPED:", e.message.split("\n")[0]); process.exit(1); });
  await lostSave(b, false);
  await lostSave(b, true);
  await b.close();
  console.log(out.join("\n"));
  const failed = out.filter((l) => l.startsWith("FAIL")).length;
  console.log(`${out.filter((l) => l.startsWith("PASS")).length} passed, ${failed} failed`);
  if (failed) process.exitCode = 1;
})();
