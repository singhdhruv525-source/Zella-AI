// Test only: the shared browser harness for the shadcn pages (docs/superpowers/plans/2026-12-13-shadcn-step0-foundation.md).
// Taken from the pattern in admin-top-tabs.cjs: every request to zlocal.supabase.co goes to the isolated local backend,
// localhost and fonts pass, and anything else gets an empty answer, so no real service is ever reached (QA-1).
//   APP     the app address (default http://localhost:5190)
//   BACKEND the isolated local backend (default http://localhost:54341)
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const fs = require("fs");
const path = require("path");

const APP = process.env.APP ?? "http://localhost:5190";
const BACKEND = process.env.BACKEND ?? "http://localhost:54341";
// Only this machine: the harness signs in with test passwords and forwards requests to BACKEND (QA-1).
for (const [name, value] of [["APP", APP], ["BACKEND", BACKEND]]) {
  let host = "";
  try { host = new URL(value).hostname; } catch { /* not a URL */ }
  if (!["localhost", "127.0.0.1"].includes(host)) throw new Error(`${name} ${value} is not local; browser tests run only against this machine`);
}
const PEOPLE = {
  admin: { email: "admin@zella.test", password: "Test-pass-1" },
};
const SHOTS = path.join(__dirname, "../../../docs/admin/screenshots");
const ALLOWED = ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"];

// There is one look, the Zella Voice look (D-283), so a page needs no look set up first. `stored` puts a person's saved
// appearance in this browser before the page loads, the way appearance.js keeps it (zella.appearance.<admin|crm>), for
// checks that an old saved value (a removed theme) still opens in the Zella Voice look.
async function open(browser, { width = 1280, height = 900, stored = null, signIn = null, reducedMotion = "no-preference" } = {}) {
  const ctx = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 1, colorScheme: "light", reducedMotion });
  if (stored) {
    await ctx.addInitScript((pref) => {
      try { for (const scope of ["admin", "crm"]) localStorage.setItem(`zella.appearance.${scope}`, JSON.stringify({ user: null, pref, unsynced: false })); } catch {}
    }, stored);
  }
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const req = r.request(), u = new URL(req.url());
    if (u.hostname !== "zlocal.supabase.co") return ALLOWED.includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try {
      const res = await fetch(t.href, { method: req.method(), headers: req.headers(), body: ["GET", "HEAD"].includes(req.method()) ? undefined : req.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) });
    } catch { await r.abort(); }
  });
  const page = await ctx.newPage(); page.setDefaultTimeout(15000);
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  if (signIn) {
    const who = PEOPLE[signIn];
    if (!who) throw new Error(`no test person called ${signIn}`);
    await page.goto(APP + "/"); await page.fill('input[type="email"]', who.email);
    if (!(await page.$('input[type="password"]'))) await page.click('button[type="submit"]');
    await page.fill('input[type="password"]', who.password); await page.click('button[type="submit"]');
    await page.waitForLoadState("networkidle");
  }
  return { ctx, page, errors };
}

async function shot(page, name) {
  const file = path.join(SHOTS, `${name}.png`);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  await page.screenshot({ path: file, fullPage: true });
  return file;
}

module.exports = { chromium, open, shot, APP, BACKEND };
