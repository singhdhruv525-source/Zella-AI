// What a person typed survives the sign in being checked again, and the screen still locks when it must. A real browser,
// a STUBBED backend (made up answers; no database, nothing sent). The CRM and the admin dashboard are the real ones.
//   cd web && VITE_SUPABASE_URL=https://example.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_stub npx vite build --outDir /tmp/keep-forms
//   npx vite preview --outDir /tmp/keep-forms --port 5199 &        then:  node tests/browser/keep-forms.cjs
// The token refresh is the sign in library's own: the stored session is made to have ended (a tab asleep for an hour), or
// to end within a minute (the hourly refresh while working), and the tab "comes back", so the library asks for a new
// token and announces it.
const { chromium } = require("playwright");
const BASE = process.env.APP_URL ?? "http://localhost:5199";
const A = "5e000000-0000-4000-8000-0000000000aa", B = "5e000000-0000-4000-8000-0000000000bb";
const B1 = "b0000000-0000-4000-8000-000000000001", B2 = "b0000000-0000-4000-8000-000000000002";
const KEY = "sb-example-auth-token";
let fails = 0, passes = 0;
const check = (name, ok, detail = "") => { if (ok) passes++; else fails++; console.log(`${ok ? "PASS" : "FAIL"} ${name}${ok || !detail ? "" : ` - ${String(detail).replace(/\s*\n\s*/g, " | ").slice(0, 300)}`}`); };

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
let minted = 0;
function session({ id = A, aal = "aal1", factors = [], life = 3600 } = {}) {
  const exp = Math.floor(Date.now() / 1000) + life;
  const user = { id, aud: "authenticated", role: "authenticated", email: id === A ? "sam@example.com" : "kim@example.com", app_metadata: {}, user_metadata: {}, factors };
  return { access_token: `${b64({ alg: "HS256", typ: "JWT" })}.${b64({ sub: id, role: "authenticated", aal, exp, n: ++minted, amr: [{ method: aal === "aal2" ? "totp" : "password", timestamp: exp - life }] })}.c2ln`, refresh_token: `r${minted}`, token_type: "bearer", expires_in: life, expires_at: exp, user };
}
const FACTOR = [{ id: "f1", factor_type: "totp", status: "verified", friendly_name: "Phone" }];
const ws = (id, name, more = {}) => ({ id, name, timezone: "America/New_York", industry: "Hair salon", role: "owner", is_active: true, onboarding_status: "active", suspended_at: null, cancel_at: null, cancelled_at: null, terminology: {}, modules: ["calendar", "calls"], receptionist: { name: "Ava", status: "active" }, phone_connected: true, voice_connected: true, ...more });
const nav = (id) => ({ business_id: id, role: "owner", configured: true, industry: { slug: "beauty-salon", name: "Beauty salon" }, operations_label: null, terminology: {}, modules: ["calendar", "calls"].map((slug) => ({ slug, name: slug, enabled: true, available: true })), record_types: [] });

// `now` is what the server would say at this moment; a test changes it while the page is open.
async function open(browser, path, now, start = session()) {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 } });
  await ctx.addInitScript(([k, s]) => { if (!sessionStorage.getItem("seeded")) { localStorage.setItem(k, s); sessionStorage.setItem("seeded", "1"); } }, [KEY, JSON.stringify(start)]);
  const p = await ctx.newPage(); p.setDefaultTimeout(15000);
  p.on("dialog", (d) => d.accept());   // leaving a half typed form asks first
  const errors = []; p.on("pageerror", (e) => errors.push(e.message)); p.reads = [];
  await p.route("https://example.supabase.co/**", async (r) => {
    const u = r.request().url(), cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "*", "access-control-allow-methods": "*" };
    if (r.request().method() === "OPTIONS") return r.fulfill({ status: 200, headers: cors });
    const answer = (json, status = 200) => r.fulfill({ status, json, headers: cors });
    if (u.includes("/auth/v1/token")) { p.reads.push("token"); if (now.slow) await new Promise((done) => setTimeout(done, now.slow)); return now.refresh ? answer(now.refresh()) : answer({ code: "refresh_token_not_found", message: "Invalid Refresh Token: Refresh Token Not Found" }, 400); }
    if (u.includes("/auth/v1/user")) return answer(now.user ?? start.user);
    if (u.includes("/auth/v1/")) return answer({});
    const k = u.includes("/rpc/") ? u.split("/rpc/")[1].split("?")[0] : u.includes("/functions/v1/") ? u.split("/functions/v1/")[1].split("?")[0] : null;
    if (!k) return r.request().method() === "HEAD" ? r.fulfill({ status: 200, headers: { ...cors, "access-control-expose-headers": "content-range", "content-range": "*/0" } }) : answer([]);
    p.reads.push(k);
    const body = JSON.parse(r.request().postData() || "{}");
    const v = now[k];
    if (v !== undefined) { const x = typeof v === "function" ? await v(body) : v; return x?.fail ? answer({ message: x.message ?? "Server error", code: x.code ?? "" }, x.fail) : answer(x); }
    if (k === "zella_workspace_navigation") return answer(nav(body.p_business_id));
    if (k === "zella_web_crm") return answer({ web_crm: true });
    if (k.startsWith("zella_accept")) return answer(k.endsWith("v2") ? { accepted: 0, needs_email_link: 0, errors: [] } : 0);
    return answer(null);
  });
  await p.goto(BASE + path);
  return { ctx, p, errors };
}
// the tab comes back: with `due`, the token has ended ("soon": is about to), so the library also asks for a new one
async function comeBack(p, { due = false, as = null } = {}) {
  p.reads.length = 0;
  await p.evaluate(([k, due, as]) => {
    if (as) localStorage.setItem(k, as);
    if (due) { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) + (due === "soon" ? 20 : -30); localStorage.setItem(k, JSON.stringify(s)); }
    window.dispatchEvent(new Event("visibilitychange")); document.dispatchEvent(new Event("visibilitychange"));
  }, [KEY, due, as && JSON.stringify(as)]);
  await p.waitForTimeout(2500);
}
const menu = async (p) => (await p.locator("nav").getByText("Calendar", { exact: true }).filter({ visible: true }).count()) > 0;   // the CRM's menu is on screen
const text = (p) => p.locator("body").innerText();

(async () => {
  const browser = await chromium.launch();
  const list = [ws(B1, "Glow Salon"), ws(B2, "Glow Downtown")];
  // the booking form of the CRM, half typed
  async function crm(now) {
    const o = await open(browser, "/app/calendar", now);
    await o.p.getByRole("button", { name: /^(add )?New appointment/i }).first().click();
    o.title = o.p.getByRole("dialog").getByLabel("Title");
    await o.title.fill("Half typed");
    o.typed = () => o.title.inputValue({ timeout: 1500 }).catch(() => null);
    o.locked = async () => (await o.typed()) === null && !(await menu(o.p));
    return o;
  }
  const base = (more = {}) => ({ zella_my_workspaces: list, refresh: () => session(), ...more });
  const NOTICE = /couldn't check your access/i;   // the sign in, the businesses or the plan: true for each

  // ---- 1. the CRM keeps what was typed
  {
    const now = base(), o = await crm(now);
    await comeBack(o.p);
    check("CRM: coming back to the tab keeps the typed text", (await o.typed()) === "Half typed", await text(o.p));
    await comeBack(o.p, { due: true });
    check("CRM: a token refresh happened", o.p.reads.includes("token"), o.p.reads);
    check("CRM: a token refresh keeps the typed text", (await o.typed()) === "Half typed", await text(o.p));
    await comeBack(o.p, { due: "soon" });
    check("CRM: the hourly refresh while working keeps the typed text", (await o.typed()) === "Half typed" && o.p.reads.includes("token"), await text(o.p));
    check("CRM: and the businesses are read again", o.p.reads.includes("zella_my_workspaces"), o.p.reads);
    check("CRM: nothing is said when the check passes, no page errors", !NOTICE.test(await text(o.p)) && !o.errors.length, o.errors);
    await o.ctx.close();
  }
  {   // the check itself takes a while: another tab announces the session while this one still has to ask for its token
    const now = base({ slow: 1500 }), o = await crm(now);
    await o.p.evaluate(([k, next]) => {
      const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 30; localStorage.setItem(k, JSON.stringify(s));
      new BroadcastChannel(k).postMessage({ event: "TOKEN_REFRESHED", session: JSON.parse(next) });
    }, [KEY, JSON.stringify(session())]);
    await o.p.waitForTimeout(700);
    const during = await o.typed();
    await o.p.waitForTimeout(3000);
    check("CRM: a slow check keeps the typed text while it runs and after", during === "Half typed" && (await o.typed()) === "Half typed", `${during} ${await text(o.p)}`);
    await o.ctx.close();
  }
  {   // the list of businesses can't be read: kept, retried, said when it goes on, gone when it answers
    const now = base(), o = await crm(now);
    now.zella_my_workspaces = { fail: 503 };
    await comeBack(o.p, { due: true });
    check("CRM: a failed read keeps the typed text", (await o.typed()) === "Half typed", await text(o.p));
    check("CRM: one failure isn't announced yet", !NOTICE.test(await text(o.p)));
    await o.p.waitForTimeout(6000);
    check("CRM: it is tried again by itself, and said when it goes on", NOTICE.test(await text(o.p)) && (await o.typed()) === "Half typed", await text(o.p));
    now.zella_my_workspaces = list;
    await o.p.getByRole("dialog").getByRole("button", { name: "Cancel" }).click({ timeout: 3000 }).catch(() => {}); await o.p.waitForTimeout(300);
    const discard = o.p.getByRole("button", { name: /discard|leave|close without/i }).first(); if (await discard.count()) await discard.click();
    await o.p.locator("[data-sign-in-check]").getByRole("button", { name: "Try again" }).click({ timeout: 3000 }).catch(() => {}); await o.p.waitForTimeout(1500);
    check("CRM: Try again clears the message once it answers", !NOTICE.test(await text(o.p)) && await menu(o.p), await text(o.p));
    await o.ctx.close();
  }
  {   // the plan can't be read: kept, as for the businesses; only a refusal closes it (the locks below)
    const now = base(), o = await crm(now);
    now.zella_web_crm = { fail: 503 }; await comeBack(o.p, { due: true });
    check("CRM: a plan check that couldn't be made keeps the typed text", (await o.typed()) === "Half typed" && o.p.reads.includes("zella_web_crm"), await text(o.p));
    await o.ctx.close();
  }
  {   // the sign in level itself can't be read
    const now = base({ refresh: () => session({ aal: "aal9" }) }), o = await crm(now);
    await comeBack(o.p, { due: true });
    check("CRM: a sign in check that can't be read keeps the typed text", (await o.typed()) === "Half typed", await text(o.p));
    await o.p.waitForTimeout(6000);
    check("CRM: and isn't treated as passed: it says so", NOTICE.test(await text(o.p)), await text(o.p));
    await o.ctx.close();
  }

  // ---- 2. the CRM still locks
  const locks = [
    ["a different person", base({ zella_my_workspaces: () => list }), { as: session({ id: B }) }, (now) => { now.user = session({ id: B }).user; now.zella_my_workspaces = [ws(B2, "Kim's Bakery")]; }, async (o) => !/Glow Salon/.test(await text(o.p)) && /Kim's Bakery/.test(await text(o.p))],
    ["signed out (the refresh is refused)", base(), { due: true }, (now) => { now.refresh = null; }, async (o) => (await o.locked()) && (await o.p.locator('input[type="email"]').count()) > 0],
    ["a code is now needed", base(), { due: true }, (now) => { now.refresh = () => session({ factors: FACTOR }); }, async (o) => (await o.locked()) && /code/i.test(await text(o.p))],
    ["removed from every business", base(), { due: true }, (now) => { now.zella_my_workspaces = []; }, async (o) => (await o.locked()) && /No workspace yet/.test(await text(o.p))],
    ["removed from this business only", base(), { due: true }, (now) => { now.zella_my_workspaces = [list[1]]; }, async (o) => !/Glow Salon/.test(await text(o.p)) && /Glow Downtown/.test(await text(o.p))],
    ["the business is suspended", base(), { due: true }, (now) => { now.zella_my_workspaces = [ws(B1, "Glow Salon", { suspended_at: new Date().toISOString() })]; }, async (o) => (await o.locked()) && /This workspace is paused/.test(await text(o.p))],
    ["the server refuses the read", base(), { due: true }, (now) => { now.zella_my_workspaces = { fail: 403, code: "42501", message: "MFA_REQUIRED" }; }, async (o) => o.locked()],
    ["the plan check refuses this person", base(), { due: true }, (now) => { now.zella_web_crm = { fail: 400, code: "P0001", message: "NOT_ALLOWED" }; }, async (o) => (await o.locked()) && /This sign in can't open the business/.test(await text(o.p)) && (await o.p.getByRole("button", { name: "Try again" }).count()) === 1],
    ["the plan no longer has the web CRM", base(), { due: true }, (now) => { now.zella_web_crm = { web_crm: false }; }, async (o) => (await o.locked()) && /Zella Voice app/.test(await text(o.p))],
  ];
  for (const [name, now, how, change, ok] of locks) {
    const o = await crm(now);
    check(`lock, ${name}: the form and the menu were open before`, (await o.typed()) === "Half typed" && await menu(o.p));
    change(now); await comeBack(o.p, how);
    check(`lock, ${name}: the form is gone and the right screen shows`, (await o.typed()) === null && await ok(o), await text(o.p));
    await o.ctx.close();
  }

  // ---- 3. sign-up: one failed status read keeps the step
  {
    const status = { available: true, next: "business", application: { status: "draft", business: null, locations: "one" } };
    const now = { refresh: () => session(), zella_signup_status: status, zella_signup_draft_marks: [], "signup-check": { ok: true, available: true, industries: [{ id: "i1", name: "Hair salon", open: true }], voices: [], plans: [], consents: {} } };
    const { ctx, p, errors } = await open(browser, "/signup/business", now);
    const f = p.getByLabel(/business name/i).first(); await f.fill("Half typed");
    const typed = () => f.inputValue({ timeout: 1500 }).catch(() => null);
    await comeBack(p, { due: true });
    check("signup: a token refresh keeps the typed text", (await typed()) === "Half typed" && p.reads.includes("token"), await text(p));
    now.zella_signup_status = { fail: 503 };
    await comeBack(p, { due: true });
    check("signup: a failed status read keeps the step and the typed text", (await typed()) === "Half typed", await text(p));
    const note = p.locator("[data-signup-check]");
    check("signup: and says so in a small message with Try again", await note.isVisible() && (await note.getByRole("button", { name: "Try again" }).count()) === 1, await text(p));
    now.zella_signup_status = status;
    await note.getByRole("button", { name: "Try again" }).click({ timeout: 3000 }).catch(() => {}); await p.waitForTimeout(1200);
    check("signup: Try again clears the message, the text is still there", (await note.count()) === 0 && (await typed()) === "Half typed", await text(p));
    now.refresh = null; await comeBack(p, { due: true });
    check("signup, lock: signed out leaves the step", (await typed()) === null, await text(p));
    check("signup: no page errors", !errors.length, errors);
    await ctx.close();
  }
  {
    const now = { refresh: () => session(), zella_signup_status: { fail: 503 }, zella_signup_draft_marks: [] };
    const { ctx, p } = await open(browser, "/signup/business", now); await p.waitForTimeout(1500);
    check("signup: a first read that fails still says it on the whole page", /We couldn't load your signup/.test(await text(p)), await text(p));
    now.zella_signup_status = { available: true, next: "business", application: { status: "draft", business: { name: "Sam's Salon" }, locations: "one" } };
    now["signup-check"] = { ok: true, available: true, industries: [], voices: [], plans: [], consents: {} };
    await p.getByRole("button", { name: "Try again" }).click();
    const f = p.getByLabel(/business name/i).first(); await f.waitFor();
    now.zella_signup_status = { fail: 503 }; now.user = session({ id: B }).user;
    await comeBack(p, { as: session({ id: B }) });
    check("signup, lock: another person never sees the first one's answers when their own read fails", !(await p.getByText("Sam's Salon").count()) && (await f.count()) === 0, await text(p));
    await ctx.close();
  }

  {   // signups were closed when last read: a read that fails since then says so there too, and Try again opens the step
    const status = { available: true, next: "business", application: { status: "draft", business: null, locations: "one" } };
    const now = { refresh: () => session(), zella_signup_status: { available: false, next: null, application: null }, zella_signup_draft_marks: [], "signup-check": { ok: true, available: true, industries: [], voices: [], plans: [], consents: {} } };
    const { ctx, p, errors } = await open(browser, "/signup/business", now);
    await p.getByText("Signups open soon").waitFor(); const note = p.locator("[data-signup-check]");
    check("signup, closed: nothing is said while the read works", (await note.count()) === 0);
    now.zella_signup_status = { fail: 503 }; await comeBack(p, { due: true });
    check("signup, closed: a failed read says it couldn't be checked, with Try again", /couldn't check your signup just now\./.test(await note.innerText().catch(() => "")) && !/you typed/.test(await text(p)) && (await note.getByRole("button", { name: "Try again" }).count()) === 1, await text(p));
    now.zella_signup_status = status; await note.getByRole("button", { name: "Try again" }).click({ timeout: 3000 }).catch(() => {});
    const f = p.getByLabel(/business name/i).first(); await f.waitFor({ timeout: 4000 }).catch(() => {});
    check("signup, closed: Try again opens the step once signups are open", (await f.count()) === 1 && (await note.count()) === 0, await text(p));
    now.zella_signup_status = { fail: 403, code: "42501", message: "MFA_REQUIRED" }; await comeBack(p, { due: true });
    check("signup, lock: a refused read closes the step", (await f.count()) === 0 && /This sign in can't open your signup right now/.test(await text(p)) && !errors.length, `${errors} ${await text(p)}`);
    now.zella_signup_status = { fail: 503 }; await p.getByRole("button", { name: "Try again" }).click({ timeout: 3000 }).catch(() => {}); await p.waitForTimeout(1200);
    check("signup, lock: and one that can't be made after it doesn't bring the step back", (await f.count()) === 0 && /We couldn't load your signup/.test(await text(p)), await text(p));
    await ctx.close();
  }

  // another person signs in: nothing of the first one is on screen while the second one's own read is still going, and an
  // answer to the first one that arrives later is dropped (CodeAnt on #960)
  {
    const sams = { available: true, next: "business", application: { status: "draft", business: { name: "Sam's Salon" }, locations: "one" } };
    const kims = { available: true, next: "business", application: { status: "draft", business: { name: "Kim's Bakery" }, locations: "one" } };
    const catalog = { ok: true, available: true, industries: [{ id: "i1", name: "Hair salon", open: true }], voices: [], plans: [], consents: {} };
    const gate = () => { let open; const shut = new Promise((r) => { open = r; }); return { shut, open }; };
    const asKim = async (p, now) => { now.user = session({ id: B }).user; now.refresh = () => session({ id: B }); await comeBack(p, { as: session({ id: B }) }); };
    const sees = async (p) => { const v = await p.locator("input:visible").evaluateAll((all) => all.map((x) => x.value)); return `${v.join(" ")} ${await text(p)}`; };
    const start = async () => { const now = { refresh: () => session(), zella_signup_status: sams, zella_signup_draft_marks: [], "signup-check": catalog }; const o = await open(browser, "/signup/business", now); await o.p.getByLabel(/business name/i).first().waitFor(); return { now, ...o }; };
    {
      const { now, ctx, p, errors } = await start(), g = gate();
      check("signup, another person: the first one's answers were on screen before", /Sam's Salon/.test(await sees(p)));
      now.zella_signup_status = () => g.shut.then(() => kims);
      await asKim(p, now);
      check("signup, another person: nothing of the first one while their own read is going", !/Sam's Salon/.test(await sees(p)) && !(await p.getByLabel(/business name/i).count()), await sees(p));
      g.open(); await p.getByLabel(/business name/i).first().waitFor({ timeout: 4000 }).catch(() => {});
      check("signup, another person: then their own", /Kim's Bakery/.test(await sees(p)) && !/Sam's Salon/.test(await sees(p)) && !errors.length, `${errors} ${await sees(p)}`);
      await ctx.close();
    }
    {   // the first one's own save is still being answered when the second one signs in
      const { now, ctx, p } = await start(), g = gate(); let reads = 0;
      now.zella_signup_status = () => { reads++; return reads === 1 ? g.shut.then(() => ({ ...sams, next: "teach" })) : kims; };
      await p.evaluate(() => { document.dispatchEvent(new Event("visibilitychange")); });
      await comeBack(p, { due: true });
      const waiting = reads;
      await asKim(p, now);
      await p.getByLabel(/business name/i).first().waitFor({ timeout: 4000 }).catch(() => {});
      g.open(); await p.waitForTimeout(800);
      check("signup, another person: a late answer to the first one is dropped", waiting === 1 && /Kim's Bakery/.test(await sees(p)) && !/Sam's Salon/.test(await sees(p)), `${waiting} ${reads} ${await sees(p)}`);
      await ctx.close();
    }
    {   // signed out: the first one's status goes too
      const { now, ctx, p } = await start(), g = gate();
      now["signup-check"] = (b) => (b.action === "available" ? g.shut.then(() => ({ ok: true, available: true })) : catalog);
      now.refresh = null; await comeBack(p, { due: true });
      check("signup, signed out: nothing of the first one while it is read whether signups are open", !/Sam's Salon/.test(await sees(p)) && !(await p.getByLabel(/business name/i).count()), await sees(p));
      g.open(); await p.waitForTimeout(800);
      check("signup, signed out: then the account step", p.url().endsWith("/signup/account") && !/Sam's Salon/.test(await sees(p)), `${p.url()} ${await sees(p)}`);
      await ctx.close();
    }
  }

  // ---- 4. the admin dashboard, a half typed field
  {
    const start = session({ aal: "aal2", factors: FACTOR });
    const me = { user_id: A, email: "sam@example.com", role: "zella_owner", permissions: ["businesses.view", "businesses.manage", "billing.view", "security.view", "audit.view", "support.manage", "analytics.view"], mfa: true, aal: "aal2" };
    const now = { user: start.user, refresh: () => session({ aal: "aal2", factors: FACTOR }), zella_admin_role: "zella_owner", is_platform_admin: true,
      "owner-provision-business": (b) => b.action === "me_admin" ? me : b.action === "businesses_list" ? { rows: [], total: 0, counts: {} } : {} };
    const { ctx, p } = await open(browser, "/businesses", now, start); await p.waitForTimeout(3000);
    const box = p.locator('input[type="search"]:visible, input[type="text"]:visible, input:not([type]):visible').first();
    await box.fill("Half typed").catch(async () => console.log((await text(p)).slice(0, 300)));
    const typed = () => box.inputValue({ timeout: 1500 }).catch(() => null);
    await comeBack(p);
    check("admin: coming back to the tab keeps the typed text", (await typed()) === "Half typed", await text(p));
    await comeBack(p, { due: true });
    check("admin: a token refresh keeps the typed text", (await typed()) === "Half typed" && p.reads.includes("token"), `${p.reads} ${await text(p)}`);
    now.refresh = null; await comeBack(p, { due: true });
    check("admin, lock: signed out closes the dashboard", (await typed()) === null || /Sign in/i.test(await text(p)), await text(p));
    await ctx.close();
  }

  await browser.close();
  console.log(`\n${passes} passed, ${fails} failed`);
  process.exit(fails ? 1 : 0);
})();
