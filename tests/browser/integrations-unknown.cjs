// The Integrations page while a status is loading, failed or read (CodeAnt on #976): no action and no "Not set up" before
// it is known, so a live Google leads key is never replaced by mistake. A real browser, a STUBBED backend (made up answers;
// no database, nothing sent). Build and serve as keep-forms.cjs does, then:
//   APP_URL=http://localhost:5199 node tests/browser/integrations-unknown.cjs
const { chromium } = require("playwright");
const BASE = process.env.APP_URL ?? "http://localhost:5199", SHOTS = process.env.SHOTS;
const A = "5e000000-0000-4000-8000-0000000000aa", B1 = "b0000000-0000-4000-8000-000000000001";
let fails = 0, passes = 0;
const check = (name, ok, detail = "") => { if (ok) passes++; else fails++; console.log(`${ok ? "PASS" : "FAIL"} ${name}${ok || !detail ? "" : ` - ${String(detail).replace(/\s*\n\s*/g, " | ").slice(0, 300)}`}`); };
const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
const exp = Math.floor(Date.now() / 1000) + 3600;
const user = { id: A, aud: "authenticated", role: "authenticated", email: "sam@example.com", app_metadata: {}, user_metadata: {}, factors: [] };
const session = { access_token: `${b64({ alg: "HS256", typ: "JWT" })}.${b64({ sub: A, role: "authenticated", aal: "aal1", exp, amr: [] })}.c2ln`, refresh_token: "r1", token_type: "bearer", expires_in: 3600, expires_at: exp, user };
const business = { id: B1, name: "Glow Salon", timezone: "America/New_York", industry: "Hair salon", role: "owner", is_active: true, onboarding_status: "active", suspended_at: null, cancel_at: null, cancelled_at: null, terminology: {}, modules: ["calendar", "calls"], receptionist: { name: "Ava", status: "active" }, phone_connected: true, voice_connected: true };
const KEY = { has_key: true, enabled: true, hint: "ab12", created_at: "2026-12-01T10:00:00.123456+00:00", last_lead_at: "2026-12-20T10:00:00Z", test_received_at: null, leads_30d: 4 };
const FAIL = { fail: 503 };

(async () => {
  const browser = await chromium.launch();
  for (const [width, tag] of [[1280, "desktop"], [390, "phone"]]) {
    const ctx = await browser.newContext({ viewport: { width, height: 900 } });
    await ctx.addInitScript((s) => localStorage.setItem("sb-example-auth-token", s), JSON.stringify(session));
    const p = await ctx.newPage(); p.setDefaultTimeout(8000);
    const errors = [], asked = []; p.on("pageerror", (e) => errors.push(e.message));
    let yes = false; p.on("dialog", (d) => { asked.push(d.message()); return yes ? d.accept() : d.dismiss(); });
    const now = { google: FAIL, store: FAIL, list: FAIL, caps: { orders: { state: "on" } }, create: FAIL, replace: null }; let made = 0, hold = null; const named = [];
    await p.route("https://example.supabase.co/**", async (r) => {
      const u = r.request().url(), cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "*", "access-control-allow-methods": "*" };
      if (r.request().method() === "OPTIONS") return r.fulfill({ status: 200, headers: cors });
      const answer = (x) => (x?.fail ? r.fulfill({ status: x.fail, json: { message: x.message ?? "Server error", code: x.code ?? "" }, headers: cors }) : r.fulfill({ status: 200, json: x, headers: cors }));
      if (u.includes("/auth/v1/user")) return answer(user);
      const k = u.includes("/rpc/") ? u.split("/rpc/")[1].split("?")[0] : null;
      if (k === "zella_my_workspaces") return answer([business]);
      if (k === "zella_workspace_navigation") return answer({ business_id: B1, role: "owner", configured: true, industry: { slug: "beauty-salon", name: "Beauty salon" }, operations_label: null, terminology: {}, modules: [], record_types: [] });
      if (k === "zella_web_crm") return answer({ web_crm: true });
      if (k?.startsWith("zella_accept")) return answer(k.endsWith("v2") ? { accepted: 0, needs_email_link: 0, errors: [] } : 0);
      if (k === "zella_capabilities") return answer(now.caps);
      if (k === "zella_google_lead_status") { if (hold) await hold; return answer(now.google); }
      if (k === "zella_google_lead_key_create") { made++; return answer(now.create); }
      if (k === "zella_google_lead_key_replace") { named.push(JSON.parse(r.request().postData()).p_created_at); return answer(now.replace); }
      if (u.includes("/rest/v1/integrations?")) return answer(u.includes("integration_type=eq.store") ? now.store : now.list);
      return k ? answer(null) : r.request().method() === "HEAD" ? r.fulfill({ status: 200, headers: { ...cors, "content-range": "*/0" } }) : answer([]);
    });
    const card = (name) => p.locator("section.ba-integration", { hasText: name }).first();
    const google = card("Google Ads lead forms"), store = card("Shopify store"), forms = card("Website forms");
    const buttons = (c) => c.getByRole("button").allInnerTexts();

    // still loading
    let go; hold = new Promise((r) => { go = r; });
    await p.goto(`${BASE}/app/integrations`); await google.waitFor(); await p.waitForTimeout(500);
    check(`${tag}: Google leads, loading: no action, nothing claimed`, !(await buttons(google)).length && !/Not set up/.test(await google.innerText()), await google.innerText());
    go(); hold = null; await google.getByRole("alert").waitFor(); await store.getByRole("alert").waitFor();
    // failed
    check(`${tag}: Google leads, failed: said in words, only Try again`, (await buttons(google)).join() === "Try again" && /Couldn't check/.test(await google.innerText()) && !/Not set up/.test(await google.innerText()), await google.innerText());
    check(`${tag}: the store, failed: only Try again, not "Not connected"`, (await buttons(store)).join() === "Try again" && !/Not connected/.test(await store.innerText()) && !(await store.locator("input").count()), await store.innerText());
    check(`${tag}: another service, failed: not "Not connected"`, !/Not connected/.test(await forms.innerText()), await forms.innerText());
    if (SHOTS) await p.screenshot({ path: `${SHOTS}/integrations-failed-${tag}.png`, fullPage: true });
    // read again: there was a live key all along
    now.google = KEY; now.store = null; now.list = [];
    await google.getByRole("button", { name: "Try again" }).click(); await google.getByRole("button", { name: "Make a new key" }).waitFor();
    await store.getByRole("button", { name: "Try again" }).click(); await store.getByRole("button", { name: "Connect" }).waitFor();
    check(`${tag}: once read, the actions are there`, (await buttons(google)).join() === "Make a new key,Stop" && /Receiving/.test(await google.innerText()), await google.innerText());
    await google.getByRole("button", { name: "Make a new key" }).click(); await p.waitForTimeout(300);
    check(`${tag}: a live key is replaced only after the question`, asked.length === 1 && /Make a new key\?/.test(asked[0]) && made === 0, `${asked} ${made}`);
    // none yet, and the answer to making one is lost: it is read again, and now there is one
    now.google = { has_key: false, enabled: false }; await p.reload(); await google.getByRole("button", { name: "Set up Google leads" }).waitFor();
    now.google = KEY; await google.getByRole("button", { name: "Set up Google leads" }).click(); await p.waitForTimeout(700);
    check(`${tag}: a lost answer to Set up is read again, never offered as Set up twice`, made === 1 && (await buttons(google)).join() === "Make a new key,Stop", `${made} ${await google.innerText()}`);
    // on purpose: the key on the screen is named exactly as the server wrote it (microseconds kept)
    yes = true; const again = google.getByRole("button", { name: "Make a new key" }), first = "zg_" + "a".repeat(64), second = "zg_" + "b".repeat(64);
    now.replace = { key: first, hint: "aaaa" }; await again.click(); await google.getByText(first).waitFor();
    check(`${tag}: a replacement names the key on the screen and shows the new one once`, named.join() === KEY.created_at && made === 1, `${named} ${made}`);
    // someone else made one since: refused in words, and the key shown here, dead now, is taken off the screen
    now.replace = { fail: 400, code: "P0001", message: "KEY_CHANGED" }; await again.click(); await google.getByRole("alert").waitFor(); await again.waitFor();
    check(`${tag}: refused when the key changed: said in words, the dead key gone, nothing made`, /got a new Google leads key after this page opened, so nothing was changed/.test(await google.innerText()) && !(await google.innerText()).includes("zg_") && !/KEY_/.test(await google.innerText()) && made === 1, await google.innerText());
    if (SHOTS) await p.screenshot({ path: `${SHOTS}/key-changed-${tag}.png` });
    // a database without the new function yet: as before
    now.replace = { fail: 404, code: "PGRST202", message: "Could not find the function" }; now.create = { key: second, hint: "bbbb" }; await again.click(); await google.getByText(second).waitFor();
    check(`${tag}: before the database update it still works`, made === 2);
    // Set up while someone else just did
    now.google = { has_key: false, enabled: false }; now.create = { fail: 400, code: "P0001", message: "KEY_EXISTS" }; await p.reload(); await google.getByRole("button", { name: "Set up Google leads" }).waitFor();
    now.google = KEY; await google.getByRole("button", { name: "Set up Google leads" }).click(); await again.waitFor();
    check(`${tag}: Set up after someone else did: refused in words, the live key shown as set up`, /so nothing was changed/.test(await google.innerText()) && /Receiving/.test(await google.innerText()), await google.innerText());
    // a business without orders has no store card
    now.caps = { orders: { state: "unsupported" } }; await p.reload(); await google.getByRole("button", { name: "Stop" }).waitFor(); await p.waitForTimeout(300);
    check(`${tag}: no store card where orders aren't used`, !(await store.count()));
    check(`${tag}: no page errors`, !errors.length, errors);
    await ctx.close();
  }
  await browser.close();
  console.log(`\n${passes} passed, ${fails} failed`);
  process.exit(fails ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
