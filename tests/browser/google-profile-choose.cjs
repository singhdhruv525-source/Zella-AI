// The Reviews page's Google profile chooser by keyboard, and a review's buttons while its answer is read (CodeAnt on
// #271). A real browser, a STUBBED backend (made up answers; no database, nothing sent, Google never reached).
//   cd web && VITE_SUPABASE_URL=https://example.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_stub npx vite build --outDir /tmp/gp-choose
//   npx vite preview --outDir /tmp/gp-choose --port 5199 &        then:  APP_URL=http://localhost:5199 node tests/browser/google-profile-choose.cjs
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
const LIST = [{ id: "c1", title: "Glow Salon Austin", address_line: "1 Main St, Austin", can_link: true },
  { id: "c2", title: "Glow Salon Dallas", address_line: "2 Elm St, Dallas", can_link: true, other_place: true, business_place: "Austin" }];

(async () => {
  const browser = await chromium.launch();
  for (const [width, tag] of [[1280, "desktop"], [390, "phone"]]) {
    const ctx = await browser.newContext({ viewport: { width, height: 900 } });
    await ctx.addInitScript((s) => localStorage.setItem("sb-example-auth-token", s), JSON.stringify(session));
    const p = await ctx.newPage(); p.setDefaultTimeout(8000);
    const errors = []; p.on("pageerror", (e) => errors.push(e.message));
    const wait = (ms) => new Promise((r) => setTimeout(r, ms));
    let status = "drafted", slowList = 0, links = 0, decides = 0, link = null, google = { status: "connected", can_connect: true, google_email: "s***@example.com", link: null, waiting: 0, live: false };
    await p.route("https://example.supabase.co/**", async (r) => {
      const u = r.request().url(), cors = { "access-control-allow-origin": "*", "access-control-allow-headers": "*", "access-control-allow-methods": "*" };
      if (r.request().method() === "OPTIONS") return r.fulfill({ status: 200, headers: cors });
      const answer = (json, code = 200) => r.fulfill({ status: code, json, headers: cors });
      if (u.includes("/auth/v1/user")) return answer(user);
      const k = u.includes("/rpc/") ? u.split("/rpc/")[1].split("?")[0] : u.includes("/functions/v1/") ? u.split("/functions/v1/")[1].split("?")[0] : null;
      const body = JSON.parse(r.request().postData() || "{}");
      if (k === "zella_my_workspaces") return answer([business]);
      if (k === "zella_workspace_navigation") return answer({ business_id: B1, role: "owner", configured: true, industry: { slug: "beauty-salon", name: "Beauty salon" }, operations_label: null, terminology: {}, modules: [], record_types: [] });
      if (k === "zella_web_crm") return answer({ web_crm: true });
      if (k?.startsWith("zella_accept")) return answer(k.endsWith("v2") ? { accepted: 0, needs_email_link: 0, errors: [] } : 0);
      if (k === "zella_google_profile_status") return google ? answer(google) : answer({ message: "Server error" }, 503);
      if (k === "zella_reviews_list") { if (slowList) await wait(slowList); return answer({ counts: { to_reply: 1, total: 1, average: 5 }, source: null, reviews: [{ id: "r1", status, rating: 5, author_name: "Kim", site: "Yelp", provider: "manual", body: "Great", draft: "Thank you!", reviewed_at: "2026-12-01T10:00:00Z" }] }); }
      if (k === "zella_review_decide") { decides++; status = "skipped"; return answer("skipped"); }
      if (k === "google-profile") {
        if (body.action === "finish") return answer({ ok: true, business_id: B1, candidates: LIST, complete: false });
        if (body.action === "candidates") return answer({ ok: true, candidates: LIST });
        if (body.action === "link") { links++; await wait(300); return link ? answer(link) : answer({ ok: false, error: "linked_elsewhere" }, 400); }
      }
      return k ? answer(null) : r.request().method() === "HEAD" ? r.fulfill({ status: 200, headers: { ...cors, "content-range": "*/0" } }) : answer([]);
    });
    await p.goto(`${BASE}/app/reviews`);
    const at = () => p.evaluate(() => { const e = document.activeElement; return e === document.body ? "body" : `${e.getAttribute("aria-label") ?? ""} ${e.innerText}`.trim(); });
    const open = p.getByRole("button", { name: "Choose your profile" }), dialog = p.getByRole("dialog");
    await open.focus(); await p.keyboard.press("Enter"); await dialog.waitFor(); await p.waitForTimeout(400);
    const far = dialog.getByRole("button", { name: /Glow Salon Dallas/ });
    await far.focus(); await p.keyboard.press("Enter"); await dialog.getByText("This profile's address is 2 Elm St").waitFor(); await p.waitForTimeout(100);
    check(`${tag}: focus moves into the question, which is read whole`, /^Link a profile in another place\?.*Glow Salon Dallas[\s\S]*This business is in Austin/.test(await at()), await at());
    if (SHOTS) await p.screenshot({ path: `${SHOTS}/ask-${tag}.png` });
    // Tab goes round the dialog's own controls, as when it opens
    for (let n = 0; n < 4 && (await at()) !== "Choose another profile"; n++) await p.keyboard.press("Tab");
    check(`${tag}: Tab reaches its buttons`, (await at()) === "Choose another profile", await at());
    await p.keyboard.press("Enter"); await far.waitFor(); await p.waitForTimeout(100);
    check(`${tag}: going back returns to the profile that opened it`, /Glow Salon Dallas/.test(await at()), await at());
    await p.keyboard.press("Enter"); await dialog.getByRole("button", { name: "Link it anyway" }).focus(); await p.keyboard.press("Enter");
    await dialog.getByRole("alert").waitFor(); await p.waitForTimeout(100);
    check(`${tag}: a link that fails says why and returns to its button`, links === 1 && (await at()) === "Link it anyway", await at());
    await dialog.getByRole("button", { name: "Choose another profile" }).click(); await p.waitForTimeout(100);
    const near = dialog.getByRole("button", { name: /Glow Salon Austin/ }); await near.focus(); await p.keyboard.press("Enter");
    await dialog.getByRole("alert").waitFor(); await p.waitForTimeout(100);
    check(`${tag}: and so does one from the list`, links === 2 && /Glow Salon Austin/.test(await at()), await at());
    await p.keyboard.press("Escape"); await dialog.waitFor({ state: "hidden" }); await p.waitForTimeout(300);
    check(`${tag}: closing returns to what opened it`, /Choose your profile/.test(await at()), await at());

    // a review's buttons stay off until the list has been read again
    const skip = p.getByRole("button", { name: "Don't reply" }); slowList = 1500;
    await skip.click(); await p.waitForTimeout(700);
    const off = (await skip.count()) === 1 && await skip.isDisabled();
    await p.waitForTimeout(1800);
    check(`${tag}: a review's buttons stay off until the list is read again`, off && decides === 1, `${off} ${decides}`);

    // back from Google with a list that was cut: the note keeps the warning colors
    slowList = 0; status = "drafted";
    await p.goto(`${BASE}/app/today`); await p.goto(`${BASE}/app/reviews#google_code=c&google_state=s`);
    const note = dialog.getByText(/Only the first 2 profiles/); await note.waitFor(); await p.waitForTimeout(400);
    const look = await note.evaluate((e) => { const c = getComputedStyle(e), d = document.createElement("i"); document.body.append(d); const v = (n) => { d.style.color = `var(${n})`; return getComputedStyle(d).color; }; const r = [c.color === v("--zella-warning"), c.backgroundColor === v("--zella-warning-bg"), c.borderTopColor === v("--zella-warning-border")]; d.remove(); return r; });
    check(`${tag}: a cut list's note has the warning colors`, look.every(Boolean), look);
    if (SHOTS) await p.screenshot({ path: `${SHOTS}/note-${tag}.png` });
    // linked, but the status can't be read again: said as saved, with Try again
    const panel = p.getByRole("region", { name: "Google reviews" }), was = google;
    link = { ok: true, location_title: "Glow Salon Austin", not_posted: 0 }; google = null;
    await dialog.getByRole("button", { name: /Glow Salon Austin/ }).click(); await dialog.waitFor({ state: "hidden" }); await p.waitForTimeout(400);
    check(`${tag}: linked, then a failed read: "That was saved", never "Nothing changed"`, /That was saved, but this page couldn't refresh/.test(await panel.innerText()) && !/Nothing changed/.test(await panel.innerText()), await panel.innerText());
    if (SHOTS) await p.screenshot({ path: `${SHOTS}/saved-${tag}.png` });
    google = { ...was, link: { title: "Glow Salon Austin", verification: "google_sign_in" } };
    await panel.getByRole("button", { name: "Try again" }).first().click(); await panel.getByText(/Linked to Glow Salon Austin/).waitFor();
    check(`${tag}: Try again shows the link`, true);
    check(`${tag}: a desktop button keeps its usual size`, width < 768 || (await panel.getByRole("button", { name: "Disconnect" }).boundingBox()).height < 44);
    // a first read that fails follows no action
    google = null; await p.goto(`${BASE}/app/today`); await p.goto(`${BASE}/app/reviews`); await panel.getByRole("alert").waitFor();
    check(`${tag}: a first read that fails: nothing changed`, /didn't load\. Nothing changed\./.test(await panel.innerText()), await panel.innerText());
    check(`${tag}: no page errors`, !errors.length, errors);
    await ctx.close();
  }
  await browser.close();
  console.log(`\n${passes} passed, ${fails} failed`);
  process.exit(fails ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
