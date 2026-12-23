// Appearance saving against STUBBED Supabase Auth (no real account is changed). Since the Classic and Glass looks were
// removed (D-283), the Appearance setting holds the sidebar choice (full list or slim dock) and the notification sound.
// Needs the app:  cd web && VITE_SUPABASE_URL=https://example.supabase.co npx vite --port 5199
// Run:  node tests/browser/appearance-save.cjs   (APP_URL=... and SUPABASE_REF=<the first label of VITE_SUPABASE_URL's
// host> for another dev server, for example SUPABASE_REF=zlocal)
// Covers: preview vs saved status, one save for quick changes, failure shown with Try again (choice kept on this
// device), the other app's choice kept from the account as it is now (not the tab's old copy) without the removed
// looks' values, an old saved Classic or Glass look opening in the Zella Voice look, and sign-out before a save.
const { chromium } = require("playwright");
const BASE = process.env.APP_URL ?? "http://localhost:5199";
const REF = process.env.SUPABASE_REF ?? "example";
const B1 = "20000000-0000-0000-0000-000000000001";
const results = [];
const check = (name, ok, detail = "") => { results.push(ok); console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? " - " + detail : ""}`); };

async function open(b, account) {
  const user = { id: "30000000-0000-0000-0000-000000000001", email: "owner@glow.test", aud: "authenticated", role: "authenticated", factors: [], user_metadata: { zella_appearance: structuredClone(account.meta) } };
  const ctx = await b.newContext({ viewport: { width: 1300, height: 950 } });
  await ctx.addInitScript(([u, ref]) => {
    const enc = (o) => btoa(JSON.stringify(o)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
    const exp = Math.floor(Date.now() / 1000) + 3600;
    localStorage.setItem(`sb-${ref}-auth-token`, JSON.stringify({ access_token: `${enc({ alg: "HS256" })}.${enc({ sub: u.id, aal: "aal1", exp, role: "authenticated" })}.sig`, refresh_token: "r", token_type: "bearer", expires_in: 3600, expires_at: exp, user: u }));
  }, [user, REF]);
  const p = await ctx.newPage(); p.setDefaultTimeout(8000);
  const errors = []; p.on("pageerror", (e) => errors.push(e.message));
  account.puts = [];
  // Playwright tries the most recently added route first: the catch-all goes first, /user after it
  await p.route("**/auth/v1/**", (r) => r.fulfill({ json: { currentLevel: "aal1", nextLevel: "aal1" } }));
  await p.route("**/auth/v1/user**", async (r) => {
    if (r.request().method() === "PUT") {
      const body = JSON.parse(r.request().postData());
      account.puts.push(body.data.zella_appearance);
      if (account.fail) return r.fulfill({ status: 500, json: { message: "Database error saving user", code: 500 } });
      account.meta = body.data.zella_appearance;
    }
    return r.fulfill({ json: { ...user, user_metadata: { zella_appearance: structuredClone(account.meta) } } });
  });
  await p.route("**/storage/v1/**", (r) => r.fulfill({ json: [] }));
  await p.route("**/rest/v1/**", (r) => {
    const u = decodeURIComponent(r.request().url());
    if (!u.includes("/rpc/")) return r.fulfill({ json: [] });
    const fn = u.split("/rpc/")[1].split("?")[0];
    if (fn === "zella_my_workspaces") return r.fulfill({ json: [{ id: B1, name: "Glow Salon", role: "owner", is_active: true, onboarding_status: "active", terminology: {}, modules: [] }] });
    if (fn === "zella_web_crm") return r.fulfill({ json: { web_crm: true } });   // the plan has the web CRM (D-307)
    if (fn === "zella_workspace_navigation") return r.fulfill({ json: { role: "owner", configured: true, modules: [] } });
    if (fn.startsWith("zella_accept")) return r.fulfill({ json: fn.endsWith("v2") ? { accepted: 0, needs_email_link: 0, errors: [] } : 0 });
    return r.fulfill({ json: null });
  });
  await p.goto(BASE + "/app/settings/me/appearance");
  await p.waitForSelector(".zs-look-grid"); await p.waitForTimeout(700);
  return { ctx, p, errors };
}
const look = (p) => p.evaluate(() => ({ theme: document.documentElement.dataset.zellaTheme ?? null, sidebar: document.documentElement.dataset.zellaSidebar,
  bg: getComputedStyle(document.documentElement).getPropertyValue("--zella-bg").trim().toUpperCase() }));
const stateText = (p) => p.locator(".zs-page").innerText();
const OLD = { background: "lounge", dim: 35, matchPicture: true };

(async () => {
  const b = await chromium.launch();

  // 1. an old Glass look opens in the Zella Voice look; preview, then saved; the admin choice comes from the account
  //    as it is now, without the removed looks' values
  {
    const account = { meta: { admin: { theme: "classic", ...OLD }, crm: { theme: "glass", ...OLD } } };
    const { ctx, p, errors } = await open(b, account);
    const first = await look(p);
    check("a saved Glass look opens in the Zella Voice look with the full sidebar", first.theme === null && first.sidebar === "full" && first.bg === "#FAFAF7", JSON.stringify(first));
    check("the page offers no look to choose", !/\b(Classic|Glass)\b|Background picture/.test(await stateText(p)));
    account.meta.admin = { theme: "glass", sidebar: "compact", ...OLD };   // changed meanwhile in the admin dashboard
    await p.click('button[role=radio]:has-text("Slim dock")');
    check("change shows at once (preview) and says it is saving", (await look(p)).sidebar === "compact" && /Saving to your account/.test(await stateText(p)));
    await p.waitForTimeout(1200);
    check("then says saved to the account", /Saved to your account/.test(await stateText(p)));
    const put = account.puts.at(-1);
    check("the CRM choice is saved, the admin choice written back as the account has it now, old look values dropped",
      JSON.stringify(put) === JSON.stringify({ crm: { sidebar: "compact" }, admin: { sidebar: "compact" } }), JSON.stringify(put));
    // quick changes: one save
    const before = account.puts.length;
    await p.click('button[role=radio]:has-text("Full list")'); await p.click('button[role=radio]:has-text("Slim dock")'); await p.click('button[role=radio]:has-text("Full list")');
    await p.waitForTimeout(1300);
    check("three quick changes are saved once, with the last value", account.puts.length === before + 1 && account.puts.at(-1).crm.sidebar === "full");
    check("no page errors", errors.length === 0, errors.join("; "));
    await ctx.close();
  }

  // 2. failure: shown, choice kept here, Try again saves
  {
    const account = { meta: { crm: { theme: "classic", ...OLD } }, fail: true };
    const { ctx, p, errors } = await open(b, account);
    await p.click('button[role=radio]:has-text("Slim dock")'); await p.waitForTimeout(1300);
    const t = await stateText(p);
    check("failed save is shown (no 'saved'), choice kept on this device", /wasn't saved to your account/.test(t) && !/Saved to your account/.test(t) && (await look(p)).sidebar === "compact");
    // an unsaved change is remembered in this browser, so it is sent again after a reload (instead of being lost)
    check("the unsaved change is kept for sending again after a reload", await p.evaluate(() => JSON.parse(localStorage.getItem("zella.appearance.crm") || "{}").unsynced === true));
    account.fail = false;
    await p.click('.zs-page button.zs-link:has-text("Try again")'); await p.waitForTimeout(1300);   // the banner's, not another card's
    check("Try again saves and says so", /Saved to your account/.test(await stateText(p)) && account.meta.crm.sidebar === "compact");
    check("no page errors", errors.length === 0, errors.join("; "));
    await ctx.close();
  }

  // 3. a failed save from outside the settings page (the header's menu button) is shown there too
  {
    const account = { meta: { crm: { theme: "classic", ...OLD } }, fail: true };
    const { ctx, p } = await open(b, account);
    await p.evaluate(async () => { const s = await import("/src/router.js"); s.navigate("/app"); });
    await p.waitForTimeout(600);
    await p.locator('[data-sidebar="trigger"]:visible').first().click();   // the header's menu button folds the sidebar
    await p.waitForTimeout(1300);
    const notice = p.locator(".zella-save-notice");
    check("outside settings, a failed save shows a notice with Try again", (await notice.count()) === 1 && /couldn't confirm it was saved/.test(await notice.innerText()));
    account.fail = false;
    await notice.locator("button").click(); await p.waitForTimeout(1300);
    check("Try again from the notice saves and the notice goes away", (await notice.count()) === 0 && account.meta.crm.sidebar === "compact");
    await ctx.close();
  }

  // 4. signing out while a change waits: nothing is written afterwards (no save for a signed-out or other account)
  {
    const account = { meta: { crm: { theme: "classic", ...OLD } } };
    const { ctx, p, errors } = await open(b, account);
    await p.click('button[role=radio]:has-text("Slim dock")');
    await p.evaluate(async () => { const s = (await import("/src/supabase.js")).supabase; await s.auth.signOut({ scope: "local" }); });
    await p.waitForTimeout(1300);
    check("sign-out before the save runs: nothing written, sidebar back to the default", account.puts.length === 0
      && (await look(p)).sidebar === "full", `puts ${account.puts.length}`);
    check("no page errors", errors.length === 0, errors.join("; "));
    await ctx.close();
  }

  await b.close();
  const failed = results.filter((x) => !x).length;
  console.log(failed ? `${failed} FAILED of ${results.length}` : `ALL ${results.length} PASSED`);
  process.exit(failed ? 1 : 0);
})();
