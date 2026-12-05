// The Plan and pricing step (owner-approved design v2, owner decisions of 4 Dec 2026) in a real browser: every state,
// at 1280 and at 390 (phone, deviceScaleFactor 2), with screenshots. The real component and its real calls run in a
// test only page (tests/browser/plan-step/), served by Vite from the web app's own packages. No database, no backend:
// this script answers every call to the stand in address (zlocal.supabase.co) with the shapes of
// sql/zella_plan_step_guard.sql, and refuses every other request (503), except Google Fonts (read only) so icons draw.
// Nothing is sent: no email, no text, no call, no payment.
//
// Checks: no page errors; at 390 no sideways page scroll and every target at least 44px; what a Nova save sends (its
// choices, the two prices and the price list version; Core and Apex payloads are checked in web/tests/planStep.test.mjs);
// refusals and lost answers in words; the step up check finishes the save.
//
// Run from the repository root (web/node_modules installed):  node tests/browser/plan-step.cjs [outDir]
const { chromium } = require("playwright");
const path = require("path");
const fs = require("fs");
const ROOT = path.join(__dirname, "plan-step");
const WEB = path.join(__dirname, "..", "..", "web");
const PORT = Number(process.env.PORT ?? 5298);
const OUT = process.argv[2] || process.env.OUT || path.join(__dirname, "out", "plan-step");
fs.mkdirSync(OUT, { recursive: true });

let fails = 0, passes = 0;
const check = (name, ok, detail = "") => { console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? " - " + detail : ""}`); if (ok) passes++; else fails++; };

async function serve() {
  const { createServer } = await import(path.join(WEB, "node_modules", "vite", "dist", "node", "index.js"));
  const react = (await import(path.join(WEB, "node_modules", "@vitejs", "plugin-react", "dist", "index.js"))).default;
  process.env.VITE_SUPABASE_URL = "https://zlocal.supabase.co";
  process.env.VITE_SUPABASE_PUBLISHABLE_KEY = "sb_publishable_local_test_only";
  const server = await createServer({
    root: ROOT, configFile: false, logLevel: "error", plugins: [react()],
    server: { port: PORT, strictPort: true, host: "127.0.0.1", fs: { allow: [ROOT, WEB] } },
    resolve: { alias: { react: path.join(WEB, "node_modules", "react"), "react-dom": path.join(WEB, "node_modules", "react-dom"),
      "@supabase/supabase-js": path.join(WEB, "node_modules", "@supabase", "supabase-js") } },
  });
  await server.listen();
  return server;
}

// ---------- the server's answers (shapes of zella_admin_plan_get after sql/zella_plan_step_guard.sql) ----------
const tierOf = (tier, m, y, setup, lim) => ({ tier, name: tier[0].toUpperCase() + tier.slice(1),
  monthly: { price_cents: m, setup_fee_cents: setup, ...lim }, yearly: { price_cents: y, setup_fee_cents: setup, ...lim } });
const OPTIONS = {
  catalog_version: "v11", currency: "USD",
  plans: [
    // the published limits come with the values (zella_plan_step_options, CodeRabbit review 6201866631); unlimited is a
    // word; Core's custom fields are left out here so "blank, never 0" stays checked (a real 0 is in planStep.test.mjs)
    tierOf("core", 23900, 239000, 19900, { minutes: 200, texts: 400, emails: 1000, team_seats: 2, phone_numbers: 1, locations: 1, overage_cents_per_minute: 40,
      concurrent_calls: 2, crm_contacts: 1000, max_call_minutes: 10, automation_runs: 1000, spend_limit_cents: 10000 }),
    tierOf("nova", 49900, 499000, 34900, { minutes: 600, texts: 800, emails: 2500, team_seats: 5, phone_numbers: 1, locations: 1, overage_cents_per_minute: 40,
      concurrent_calls: 5, crm_contacts: 10000, max_call_minutes: 10, automation_runs: 2500, custom_fields: 20, spend_limit_cents: 30000 }),
    tierOf("apex", 109900, 1099000, 79900, { minutes: 1750, texts: 1750, emails: 5000, team_seats: 1000, phone_numbers: 3, locations: 3, overage_cents_per_minute: 40,
      concurrent_calls: 10, crm_contacts: 50000, max_call_minutes: 10, automation_runs: 6000, custom_fields: "unlimited", spend_limit_cents: 60000 }),
  ],
  custom: { needs_approval: true, from: { monthly_price_cents: 249900, yearly_price_cents: 2499000, setup_fee_cents: 199900 },
    defaults: { minutes: 3000, texts: 2000, emails: 8000, team_seats: 1000, phone_numbers: 4, locations: 4 },
    eligibility: { min_users: 10, min_locations: 4, min_minutes: 3000, rule: "min_users and (min_locations or min_minutes)" } },
};
const NEW_LIST = { ...OPTIONS, catalog_version: "v12", plans: OPTIONS.plans.map((p) => (p.tier === "nova"
  ? { ...p, monthly: { ...p.monthly, price_cents: 52900 }, yearly: { ...p.yearly, price_cents: 529000 } } : p)) };
const SETTINGS = { trial_days: 5, trial_minutes: 20, trial_texts: 5, trial_emails: 5, target_margin_percent: 60 };
const BASE = { can_edit: true, costs_visible: true, can_approve: true, can_set_trial: true, stripe_managed: false, read_only_reason: null,
  settings: SETTINGS, plan: null, versions: [], pending_request: null, custom_request: null, options: OPTIONS,
  // today's real size (locations isn't counted yet, so null)
  business_actuals: { users: 8, locations: null } };
const novaPlan = (v, extra = {}) => ({ version: v, tier: "nova", billing_interval: "monthly", price_cents: 49900, setup_fee_cents: 34900, minutes: 600, texts: 800, emails: 2500,
  team_seats: 5, phone_numbers: 1, locations: 1, languages: ["en"], trial_enabled: false, overage_cents_per_minute: 40, catalog_version: "v11", saved_at: "2026-12-03T21:10:00Z", ...extra });
const versions = (n) => Array.from({ length: n }, (_, i) => ({ id: `v${n - i}`, version: n - i, tier: "nova", price_cents: 49900, billing_interval: "monthly", catalog_version: "v11", saved_at: "2026-12-03T21:10:00Z" }));
const CUSTOM_VALUES = { tier: "custom", billing_interval: "monthly", price_cents: 290000, setup_fee_cents: 199900, overage_cents_per_minute: 30, minutes: 2500, texts: 2000, emails: 8000,
  team_seats: 8, phone_numbers: 3, locations: 3, languages: ["en"], trial_enabled: false,
  business_users: 8, business_locations: 3, business_minutes_per_month: 2500, custom_reason: "Three clinics today and a fourth in March; one contract for every site." };
const REQ = { id: "11111111-1111-1111-1111-111111111111", status: "pending", requested_at: "2026-12-04T15:42:00Z", decided_at: null, note: null, values: CUSTOM_VALUES,
  below_minimum_reason: "The fourth site opens in March and brings them to 4 locations and about 12 users." };
const PENDING = { id: REQ.id, requested_at: REQ.requested_at, requested_by: { id: "u1", email: "admin@example.com" }, values: CUSTOM_VALUES };
// a second request another admin sent after REQ (REQ withdrawn): another id and another time
const REQ_B = { ...REQ, id: "22222222-2222-2222-2222-222222222222", requested_at: "2026-12-04T17:05:00Z" };
const PENDING_B = { ...PENDING, id: REQ_B.id, requested_at: REQ_B.requested_at };

const S = {
  ready: { info: BASE },
  yearly: { info: BASE },
  custom: { info: BASE },
  waiting: { info: { ...BASE, custom_request: REQ, pending_request: PENDING } },
  replace: { info: { ...BASE, custom_request: REQ, pending_request: PENDING } },
  approved: { info: { ...BASE, plan: { ...novaPlan(1), ...CUSTOM_VALUES, version: 1, catalog_version: "v11" }, versions: [{ ...versions(1)[0], tier: "custom", price_cents: 290000 }],
    custom_request: { ...REQ, status: "approved", decided_at: "2026-12-04T19:15:00Z" } } },
  declined: { info: { ...BASE, custom_request: { ...REQ, status: "declined", decided_at: "2026-12-04T20:05:00Z", note: "For four sites the price should be at least $3,400 a month." } } },
  loading: { info: BASE, hold: true },
  error: { info: BASE, getFails: true },
  readonly: { info: { ...BASE, can_edit: false, can_set_trial: false, read_only_reason: "no_permission", plan: novaPlan(2), versions: versions(2) } },
  stripe: { info: { ...BASE, stripe_managed: true, read_only_reason: "stripe_managed", plan: novaPlan(3), versions: versions(3) } },
  // a Stripe Checkout in flight (no subscription row yet): the server holds the plan (CHECKOUT_IN_PROGRESS)
  checkout: { info: { ...BASE, read_only_reason: "checkout_in_progress", plan: novaPlan(2), versions: versions(2) } },
  checkoutrefused: { info: BASE, save: ["CHECKOUT_IN_PROGRESS"] },
  noprofit: { info: { ...BASE, costs_visible: false, can_approve: false, can_set_trial: false } },
  // D-72 (owner, 4 Dec 2026): a delegated approver (approvals.decide) approves and turns trials on, but the server
  // sends no costs: costs_visible false and an evaluate answer with no estimate
  approver: { info: { ...BASE, costs_visible: false, can_approve: true, can_set_trial: true }, noCosts: true },
  // costs_visible true but the evaluate answer leaves the estimate out (the role changed meanwhile): no profit check,
  // never "No revenue" or a 0 in place of the server's answer (UX-1)
  costsomitted: { info: BASE, noCosts: true },
  // the real path: the list changes while the page is open; the save sends the prices the card showed and the
  // server refuses them (PRICE_LOCKED); the step shows the banner and reads the new list
  pricechanged: { info: BASE, after: { ...BASE, options: NEW_LIST }, save: ["PRICE_LOCKED"] },
  withdraw: { info: { ...BASE, custom_request: REQ, pending_request: PENDING } },
  // CodeRabbit on #227: the page showed no waiting request, but another admin sent one meanwhile. The server refuses
  // the save (PENDING_REQUEST_EXISTS, that request's id); the page reads again, asks, and sends exactly that id
  withdrawmeanwhile: { info: BASE, after: { ...BASE, custom_request: REQ_B, pending_request: PENDING_B }, save: [{ code: "PENDING_REQUEST_EXISTS", details: REQ_B.id }, "saved"] },
  nolist: { info: { ...BASE, options: { catalog_version: null, currency: "USD", plans: [], custom: null } } },
  compare: { info: BASE },
  addons: { info: { ...BASE, plan: novaPlan(2), versions: versions(2) } },
  mfa: { info: BASE, save: ["MFA_REQUIRED", "saved"] },
  lost: { info: BASE, save: ["lost"] },
  trialrefused: { info: { ...BASE, plan: novaPlan(2), versions: versions(2) }, save: ["TRIAL_OWNER_ONLY"] },
  saved: { info: BASE, save: ["saved"] },
  // the Classic look: the same step under the other theme (the theme switch works)
  classic: { info: BASE, theme: "classic" },
  // the step inside the real Create Business wizard (its header, step list and Save and exit)
  wizard: { info: BASE, wizard: true },
  // PR #227 review: a plan read that completes with no data is a failed read (error with Try again), never loading
  nullread: { info: null },
  // PR #227 review: the waiting request changed between the dialog and the send (another admin replaced it): the
  // dialog describes the request it now replaces before Replace and send works again
  replacechanged: { info: { ...BASE, custom_request: REQ, pending_request: PENDING },
    after: { ...BASE, custom_request: REQ_B, pending_request: PENDING_B }, save: [{ code: "PENDING_REQUEST_EXISTS", details: REQ_B.id }, "saved"] },
  // PR #227 review: the choices are locked while a save is on its way, so what is saved is what is on screen
  busylock: { info: BASE, gate: true },
  // PR #227 review: in the wizard, Try again after a failed reload shows loading, never the old prices as ready
  wizardretry: { info: BASE, wizard: true, gets: ["fail", "hold"], save: ["PRICE_LOCKED"] },
  // PR #227 review: a save started on an earlier visit to the step never moves the wizard on a later visit
  wizardstale: { info: BASE, wizard: true, gate: true, after: { ...BASE, plan: novaPlan(1), versions: versions(1) } },
  // PR #227 review: after PRICE_LOCKED the refresh is pending: saving waits for it; then the new list
  wizardrefresh: { info: BASE, wizard: true, after: { ...BASE, options: NEW_LIST }, save: ["PRICE_LOCKED"], getGate: true },
  // PR #227 review: a failed refresh, then Try again: the unsaved choices (and a Custom form) are still there
  wizarddraft: { info: BASE, wizard: true, gets: ["fail"], save: ["PRICE_LOCKED"] },
  wizarddraftcustom: { info: BASE, wizard: true, gets: ["fail"], save: ["PRICE_LOCKED"] },
  // ---- CodeRabbit review 6201866631 ----
  // read only shows the plan in force at its saved price, though the price list now says $529
  stripeold: { info: { ...BASE, stripe_managed: true, read_only_reason: "stripe_managed", plan: novaPlan(3), versions: versions(3), options: NEW_LIST } },
  // edit access lost on a reload with the same plan version: the unsaved trial is dropped, nothing unsaved remains
  becamereadonly: { info: { ...BASE, plan: novaPlan(2), versions: versions(2) }, after: { ...BASE, stripe_managed: true, read_only_reason: "stripe_managed", plan: novaPlan(2), versions: versions(2) },
    save: ["STRIPE_PLAN_MANAGED"] },
  // a Custom request approved, then Nova saved: Custom is a new request again
  historiccustom: { info: { ...BASE, plan: novaPlan(2), versions: versions(2), custom_request: { ...REQ, status: "approved", decided_at: "2026-12-04T19:15:00Z" } } },
  // approved Custom terms at monthly billing; Yearly selected: a new request, never "$2,900.00/year"
  approvedyearly: { info: { ...BASE, plan: { ...novaPlan(1), ...CUSTOM_VALUES, version: 1, catalog_version: "v11" }, versions: [{ ...versions(1)[0], tier: "custom", price_cents: 290000 }],
    custom_request: { ...REQ, status: "approved", decided_at: "2026-12-04T19:15:00Z" } } },
  // Nova in force and a Custom request waiting: the request stays in view
  novawaiting: { info: { ...BASE, plan: novaPlan(2), versions: versions(2), custom_request: REQ, pending_request: PENDING } },
  // the replacement's answer can't be read (no result): the dialog closes, the outcome stays unconfirmed with Reload
  replacelost: { info: { ...BASE, custom_request: REQ, pending_request: PENDING }, save: ["odd"] },
  // the server names a newer request; while it is read the dialog holds Nova and the page can't change the choice
  withdrawlookup: { info: BASE, after: { ...BASE, custom_request: REQ_B, pending_request: PENDING_B }, save: [{ code: "PENDING_REQUEST_EXISTS", details: REQ_B.id }, "saved"], getGate: true },
  // two warnings in one save: each gets its own reason
  twowarnings: { info: BASE, save: [{ code: "WARNING_NOT_ACKNOWLEDGED", details: "price_zero" }, { code: "WARNING_NOT_ACKNOWLEDGED", details: "minutes_high" }, "saved"] },
  // a refresh brings a new plan version while a save is on its way: the choices stay locked, and that save, answered
  // after the body started again, neither clears the newer body nor moves on
  remountsave: { info: BASE, gate: true, mid: { ...BASE, plan: novaPlan(1), versions: versions(1) } },
  // a discount approved while the step is open shows once the plan is read again; a percent typed stays as typed
  discountrefresh: { info: { ...BASE, plan: novaPlan(2), versions: versions(2) }, discountLater: true },
  // ---- CodeAnt review on 26951402 ----
  // read only with a Custom plan in force and a newer Custom request waiting: the plan in force, its saved prices
  rocustom: { info: { ...BASE, stripe_managed: true, read_only_reason: "stripe_managed", plan: { ...novaPlan(1), ...CUSTOM_VALUES, version: 1, catalog_version: "v11" },
    versions: [{ ...versions(1)[0], tier: "custom", price_cents: 290000 }], custom_request: REQ_B, pending_request: PENDING_B } },
  // a retried Custom request answers "already approved": read again, never saved and continued
  retryapproved: { info: BASE, save: ["dupapproved"] },
  // ---- CodeAnt full review at 95a3bc1c ----
  // Nova saved under the old list ($499), the list now $529: while the step only continues, the summary shows $499
  oldlist: { info: { ...BASE, plan: novaPlan(2), versions: versions(2), options: NEW_LIST } },
  // Nova yearly with Spanish in force, a monthly English Custom request waiting: View the request takes its terms
  viewrequest: { info: { ...BASE, plan: novaPlan(2, { billing_interval: "yearly", price_cents: 499000, languages: ["en", "es"] }), versions: versions(2),
    custom_request: REQ, pending_request: PENDING } },
  // a 5% request, then a plan read where it isn't in force (declined, or still waiting): never "waiting" again
  discountdeclined: { info: { ...BASE, plan: novaPlan(2), versions: versions(2) } },
};

function evaluate(values, noCosts = false) {
  const custom = values.tier === "custom";
  // owner decision, 4 Dec 2026: the minimum is the business's real size, not the allowances
  // the server counts the greater of the stated size and today's real count (users 8 here)
  const size = { users: Math.max(values.business_users ?? 0, 8), locations: values.business_locations, minutes_per_month: values.business_minutes_per_month };
  const below = custom && !(size.users >= 10 && (size.locations >= 4 || size.minutes_per_month >= 3000));
  const warnings = below ? [{ code: "custom_below_minimum", level: "caution", business_size: size, minimum: { min_users: 10, min_locations: 4, min_minutes: 3000 } }] : [];
  if (custom && values.business_id !== "00000000-0000-0000-0000-0000000000b1") return { ok: false, errors: ["business_id"], values, warnings: [] };
  // example margins for the screenshots; the real number is the server's (zella_plan_evaluate)
  if (noCosts) return { ok: true, values, warnings, costs_visible: false };
  return { ok: true, values, warnings, estimate: { margin_percent: custom ? 41 : 68, costs_complete: true, monthly_cost_cents: 15000, monthly_revenue_cents: 49900 } };
}

const PRICING_NONE = { available: true, business_id: "b", currency: "USD", rounding: "half_up_cents", plan: null, plan_fee: null, setup_fee: null, discount: null };
const PRICING_NOVA = { ...PRICING_NONE, plan: { id: "p", version: 2, tier: "nova", billing_interval: "monthly" },
  plan_fee: { list_minor: 49900, discount_minor: 0, amount_minor: 49900, currency: "USD", interval: "monthly" }, setup_fee: { amount_minor: 34900, currency: "USD" } };
// the 5% discount once approved: in force
const PRICING_NOVA_5 = { ...PRICING_NOVA, plan_fee: { ...PRICING_NOVA.plan_fee, discount_minor: 2495, amount_minor: 47405 },
  discount: { percent_bp: 500, entered_by: { email: "admin@example.com" }, entered_at: "2026-12-04T15:00:00Z" } };

const exp = Math.floor(Date.now() / 1000) + 3600;
const enc = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
const jwt = (aal) => `${enc({ alg: "HS256", typ: "JWT" })}.${enc({ sub: "30000000-0000-0000-0000-000000000001", aal, amr: [{ method: "password", timestamp: exp - 3600 }], exp, role: "authenticated", session_id: "s1" })}.sig`;
const USER = { id: "30000000-0000-0000-0000-000000000001", email: "admin@example.com", aud: "authenticated", role: "authenticated",
  factors: [{ id: "f1", factor_type: "totp", status: "verified", friendly_name: "Phone", created_at: "2026-11-01T00:00:00Z", updated_at: "2026-11-01T00:00:00Z" }] };
const session = (aal) => ({ access_token: jwt(aal), refresh_token: "r", token_type: "bearer", expires_in: 3600, expires_at: exp, user: USER });

async function open(browser, name, phone) {
  const sc = S[name];
  // one time zone for every run, so the times checked read the same on any machine (CodeRabbit on #227)
  const ctx = await browser.newContext(phone ? { viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true, timezoneId: "America/Chicago" }
    : { viewport: { width: 1280, height: 900 }, deviceScaleFactor: 2, timezoneId: "America/Chicago" });
  await ctx.addInitScript((s) => { localStorage.setItem("sb-zlocal-auth-token", JSON.stringify(s)); }, session("aal1"));
  const log = { saves: [], evaluates: 0 };
  const saves = [...(sc.save ?? [])];
  const gets = [...(sc.gets ?? [])];
  // a held save: answered only once the check calls release()
  let release = () => {};
  const gate = sc.gate ? new Promise((r) => { release = r; }) : null;
  // a held plan read after a save: answered only once the check calls releaseGet()
  let releaseGet = () => {};
  const getGate = sc.getGate ? new Promise((r) => { releaseGet = r; }) : null;
  await ctx.route((url) => ["http:", "https:"].includes(url.protocol), async (route) => {
    const url = new URL(route.request().url());
    if (["localhost", "127.0.0.1"].includes(url.hostname)) return route.continue();
    if (["fonts.googleapis.com", "fonts.gstatic.com"].includes(url.hostname)) return route.continue().catch(() => route.abort());
    if (url.hostname !== "zlocal.supabase.co") return route.fulfill({ status: 503, contentType: "application/json", body: "{}" });
    const body = route.request().postData() ? JSON.parse(route.request().postData()) : {};
    const json = (b, status = 200) => route.fulfill({ status, contentType: "application/json", body: JSON.stringify(b) });
    const refuse = (message, details = null) => json({ code: "P0001", message, details, hint: null }, 400);
    if (url.pathname.startsWith("/auth/v1/")) {
      if (url.pathname.endsWith("/user")) return json(USER);
      if (url.pathname.endsWith("/challenge")) return json({ id: "ch1", type: "totp", expires_at: exp });
      if (url.pathname.endsWith("/verify")) return body.code === "123456" ? json(session("aal2")) : json({ code: "mfa_verification_failed", msg: "Invalid TOTP code entered" }, 422);
      if (url.pathname.endsWith("/factors") || url.pathname.includes("/factors")) return json(USER.factors);
      return json({});
    }
    if (url.pathname === "/rest/v1/rpc/zella_admin_plan_get") {
      if (sc.hold) return;   // never answered: the loading state
      if (sc.getFails) return json({ message: "upstream failed" }, 503);
      // a read while a held save is on its way (sc.mid): a refresh that starts the body again meanwhile
      if (sc.mid && log.saves.length && !log.answered) return json(sc.mid);
      const g = log.saves.length ? gets.shift() : undefined;   // the first reads answer; the sequence starts after a save
      if (g === "hold") return;
      if (g === "fail") return json({ message: "upstream failed" }, 503);
      log.gets = (log.gets ?? 0) + 1;
      if (getGate && log.answered) await getGate;
      return json(log.answered && sc.after ? sc.after : sc.info);
    }
    if (url.pathname === "/rest/v1/rpc/zella_setup_plan_saved") return json({ saved: false, version: null });
    if (url.pathname === "/rest/v1/rpc/zella_plan_evaluate") { log.evaluates++; return json(evaluate(body.p_values, Boolean(sc.noCosts))); }
    if (url.pathname === "/rest/v1/rpc/zella_admin_plan_save") {
      log.saves.push(body);
      if (gate) await gate;
      log.answered = (log.answered ?? 0) + 1;
      const next = saves.shift() ?? "saved";
      if (next === "lost") return route.abort("failed");
      if (next === "odd") return json({ result: "something else" });
      if (next === "dupapproved") return json({ result: "duplicate", request_id: "r1", status: "approved" });   // an answer with no result the page can read
      // the real rule (backend 38f94335): a Custom request needs custom_reason, 5 to 1,000 characters
      if (body.p_values.tier === "custom" && !(String(body.p_values.custom_reason ?? "").trim().length >= 5)) return refuse("INVALID_PLAN", '["custom_reason"]');
      if (next === "saved") return json(body.p_values.tier === "custom" ? { result: "pending_approval", request_id: "r2", status: "pending" } : { result: "saved", plan_id: "p9", version: 1, catalog_version: "v11" });
      return typeof next === "object" ? refuse(next.code, next.details) : refuse(next);
    }
    if (url.pathname === "/functions/v1/owner-provision-business") {
      if (body.action === "setup_load") return json({ business: { id: "00000000-0000-0000-0000-0000000000b1", name: "Test Pipe Pros", setup_data: {}, onboarding_status: "draft" },
        receptionist: {}, terminology: {}, modules: [], invitation: null, documents: [], hours: [], automations: [] });
      if (body.action === "business_plan_pricing") return json(sc.discountLater && log.discountSaved ? PRICING_NOVA_5 : sc.info?.plan?.tier === "nova" ? PRICING_NOVA : PRICING_NONE);
      if (body.action === "plan_discount_save") log.discountSaved = true;
      if (body.action === "plan_discount_save") return json({ result: "saved", discount_id: "d1", percent_bp: body.discountBp, approval: { id: "a1", status: "pending" }, prices: PRICING_NOVA });
      return json({ error: "unknown action" }, 400);
    }
    return json({ message: "not answered by this check" }, 503);
  });
  const page = await ctx.newPage();
  const errors = []; page.on("pageerror", (e) => errors.push(e.message));
  page.on("console", (m) => { if (m.type() === "error" && !/Failed to load resource|ERR_FAILED|net::/.test(m.text())) errors.push(m.text()); });
  await page.goto(`http://127.0.0.1:${PORT}/${sc.theme ? `?theme=${sc.theme}` : sc.wizard ? "?wizard=1" : ""}`);
  if (!sc.hold) await page.locator(".ps").first().waitFor();
  await page.waitForTimeout(400);
  return { ctx, page, errors, log, release: () => release(), releaseGet: () => releaseGet() };
}

// the steps that bring each state on screen
async function act(page, name, phone) {
  const card = (t) => page.locator(".ps-plans [role=radio]", { hasText: t }).first();
  const pickTier = async (t) => { await card(t).click(); await page.waitForTimeout(300); };
  if (["ready", "yearly", "compare", "mfa", "lost", "saved", "noprofit", "approver", "costsomitted", "pricechanged", "withdraw", "withdrawmeanwhile", "classic", "wizard", "checkoutrefused",
    "busylock", "wizardretry", "wizardstale", "wizardrefresh", "wizarddraft", "withdrawlookup", "twowarnings", "remountsave"].includes(name)) await pickTier("Nova");
  if (name === "becamereadonly") await page.getByRole("switch").click();
  if (name === "historiccustom") await pickTier("Custom");
  if (name === "approvedyearly") { await page.getByRole("radio", { name: /Yearly/ }).click(); await page.waitForTimeout(300); }
  if (name === "wizarddraft") { await page.getByRole("radio", { name: /Yearly/ }).click(); await page.waitForTimeout(300); }
  if (name === "yearly") {
    await page.getByRole("radio", { name: /Yearly/ }).click();
    await page.getByRole("switch").click();
    await page.getByRole("checkbox", { name: "Spanish" }).click();
  }
  if (name === "compare") await page.getByRole("button", { name: /Compare plans/ }).click();
  if (name === "addons") await pickTier("Core");
  if (name === "trialrefused") await page.getByRole("switch").click();
  if (name === "custom" || name === "wizarddraftcustom" || name === "retryapproved") {
    await pickTier("Custom");
    const fill = async (label, v) => { await page.getByLabel(label, { exact: true }).fill(v); };
    await fill("Price per month", "2,900"); await fill("Setup fee", "1,999"); await fill("Overage rate", "0.30");
    // the business's size: users and locations come from its setup (business_actuals); the minutes are typed
    const size = page.getByRole("group", { name: "Business size" });
    if (name === "custom") check(`custom ${phone ? "390" : "1280"}: size prefilled from the business's actuals (locations not counted yet)`, (await size.getByLabel("Current users").inputValue()) === "8" && (await size.getByLabel("Current locations").inputValue()) === "");
    await size.getByLabel("Current locations").fill("3");
    await size.getByLabel("Expected AI minutes/month").fill("2500");
    await page.getByLabel(/^Why Custom \(required\)/).fill("Three clinics today and a fourth in March; one contract for every site.");
    await page.waitForTimeout(700);
    await page.getByLabel(/Why Custom below the minimum/).fill("The fourth site opens in March and brings them to 4 locations and about 12 users.");
  }
  if (name === "replace" || name === "replacechanged" || name === "replacelost") {
    await page.getByRole("button", { name: "Change the request" }).click();
    await page.getByLabel("AI minutes", { exact: true }).fill("2600");
  }
  if (["mfa", "lost", "saved", "trialrefused", "pricechanged", "withdraw", "withdrawmeanwhile", "checkoutrefused", "busylock", "wizardretry", "wizardstale", "wizardrefresh", "wizarddraft", "wizarddraftcustom",
    "becamereadonly", "withdrawlookup", "twowarnings", "remountsave", "retryapproved"].includes(name)
    || name === "replace" || name === "replacechanged" || name === "replacelost") {
    await page.waitForTimeout(450);
    const label = ["replace", "replacechanged", "replacelost", "wizarddraftcustom", "retryapproved"].includes(name) ? "Send for approval" : phone ? "Save and continue" : "Save plan and continue";
    const bar = phone || S[name].wizard;   // the wizard at 1280 gives the step under 900px: the pinned bar
    await page.locator(bar ? ".ps-bar .owner-primary-button" : ".ps-summary .owner-primary-button").filter({ hasText: bar && label === "Save plan and continue" ? "Save and continue" : label }).click();
    await page.waitForTimeout(600);
  }
  await page.waitForTimeout(500);
}

// a dialog is shot once its entrance has finished: every running animation has ended
async function settled(page) {
  await page.waitForTimeout(100);
  await page.waitForFunction(() => document.getAnimations().every((x) => x.playState !== "running"), null, { timeout: 5000 }).catch(() => {});
  await page.waitForTimeout(100);
}

// screenshots start from the top, so sticky parts show where they rest
async function shoot(page, file, fullPage) {
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.waitForTimeout(150);
  await page.screenshot({ path: file, fullPage });
}

// the tap targets under root smaller than 44px on either side. A label counts for a control only when it is that
// control's own label (label.control), since only then does a tap on it reach the control
function smallTargets(page, root) {
  return page.evaluate((root) => {
    const sel = "button, a[href], [role=radio], [role=switch], [role=checkbox], input:not([type=checkbox]), textarea, summary, label.ps-check";
    const small = [];
    for (const el of document.querySelector(root).querySelectorAll(sel)) {
      const b = el.getBoundingClientRect();
      const st = getComputedStyle(el);
      if (b.width === 0 || b.height === 0 || st.visibility === "hidden" || st.display === "none") continue;
      const big = (r) => r.width >= 44 - 0.5 && r.height >= 44 - 0.5;
      const lab = el.closest("label");
      if (big(b) || (lab && lab !== el && lab.control === el && big(lab.getBoundingClientRect()))) continue;
      small.push(`${el.tagName.toLowerCase()}${el.className ? "." + String(el.className).split(" ")[0] : ""} "${(el.innerText || el.getAttribute("aria-label") || "").trim().slice(0, 30)}" ${Math.round(b.width)}x${Math.round(b.height)}px`);
    }
    return small;
  }, root);
}

// the checker itself: inside one big label, its own small input counts as big (the label reaches it); a small button
// beside it does not (the label's control is the input, not the button)
async function smallTargetsSelfTest(page, label) {
  await page.evaluate(() => {
    const d = document.createElement("div"); d.id = "zz-fixture";
    d.innerHTML = '<label style="display:block;width:200px;height:60px"><input id="zz-own" style="width:30px;height:20px"><button type="button" id="zz-other" style="width:20px;height:20px">x</button></label>';
    document.body.append(d);
  });
  const small = await smallTargets(page, "#zz-fixture");
  await page.evaluate(() => document.getElementById("zz-fixture").remove());
  check(`${label}: the 44px check counts a label only for its own control`, small.length === 1 && /^button/.test(small[0]), small.join("; "));
}

async function layoutChecks(page, label) {
  const r = await page.evaluate(() => {
    const doc = document.documentElement;
    const sideways = doc.scrollWidth - doc.clientWidth;
    // what sticks out past the page's right edge (outside any box that scrolls on its own)
    const scrolls = (el) => { for (let p = el.parentElement; p; p = p.parentElement) { const o = getComputedStyle(p).overflowX; if (o === "auto" || o === "scroll" || o === "hidden") return true; } return false; };
    const out = [...document.querySelectorAll("body *")].filter((el) => el.getBoundingClientRect().right > doc.clientWidth + 0.5 && !scrolls(el))
      .slice(0, 6).map((el) => `${el.tagName.toLowerCase()}.${String(el.className).split(" ")[0]} right=${Math.round(el.getBoundingClientRect().right)}`);
    return { sideways, out };
  });
  r.small = await smallTargets(page, "body");
  check(`${label}: no sideways page scroll`, r.sideways <= 0, `scrollWidth - clientWidth = ${r.sideways}${r.out.length ? `; past the edge: ${r.out.join(", ")}` : ""}`);
  check(`${label}: every target at least 44px`, r.small.length === 0, r.small.join("; "));
}


// The pinned bar wherever the step is narrower than 900px (the real wizard at 1280 gives it about 760px): the total and
// the action stay on screen while choosing, the bar never sits on the wizard's own pinned footer (Back), and content
// scrolled into view stops above both.
async function barChecks(page, label) {
  const at = (y) => page.evaluate(async (y) => {
    window.scrollTo(0, y === "end" ? document.documentElement.scrollHeight : y);
    await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    const box = (sel) => { const el = document.querySelector(sel); if (!el) return null; const b = el.getBoundingClientRect(); return { top: b.top, bottom: b.bottom, shown: getComputedStyle(el).display !== "none" && b.height > 0 }; };
    return { bar: box(".ps-bar"), act: box(".ps-summary .ps-act"), foot: box(".wiz-footer"), step: document.querySelector(".ps").getBoundingClientRect().width,
      vh: window.innerHeight, barText: document.querySelector(".ps-bar")?.innerText ?? "" };
  }, y);
  const top = await at(0);
  check(`${label}: step narrower than 900px`, top.step < 900, `${Math.round(top.step)}px`);
  check(`${label}: summary's own action hidden, the pinned bar shown`, top.bar?.shown && !top.act?.shown);
  check(`${label}: total and action on screen while choosing`, top.bar.top >= 0 && top.bar.bottom <= top.vh + 0.5 && /\$\d/.test(top.barText) && /Save/.test(top.barText), top.barText.replace(/\s+/g, " "));
  const overlap = (r) => !r.foot || r.bar.bottom <= r.foot.top + 0.5 || r.bar.top >= r.foot.bottom - 0.5;
  const mid = await at(Math.round(top.vh / 2));
  check(`${label}: the bar sits above the wizard's pinned footer, no overlap (top and mid scroll)`, overlap(top) && overlap(mid),
    `bar ${Math.round(mid.bar.top)}-${Math.round(mid.bar.bottom)}, footer ${mid.foot ? `${Math.round(mid.foot.top)}-${Math.round(mid.foot.bottom)}` : "none"}`);
  // the last thing in the summary, brought into view as a keyboard user or a link would, ends above the bar
  const cover = await page.evaluate(async () => {
    const last = [...document.querySelectorAll(".ps-summary .ps-sec")].pop();
    last.scrollIntoView({ block: "end" });
    await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
    return { last: last.getBoundingClientRect().bottom, bar: document.querySelector(".ps-bar").getBoundingClientRect().top };
  });
  check(`${label}: the bar covers no content brought into view`, cover.last <= cover.bar + 0.5, `content ends ${Math.round(cover.last)}, bar starts ${Math.round(cover.bar)}`);
  const end = await at("end");
  check(`${label}: at the end the summary ends above the bar`, overlap(end) && (await page.evaluate(() => document.querySelector(".ps-summary").getBoundingClientRect().bottom <= document.querySelector(".ps-bar").getBoundingClientRect().top + 0.5)));
  await page.evaluate(() => window.scrollTo(0, 0));
}

// every context ends here: its page errors are checked (including any after a dialog opened), then it closes
async function finish(ctx, errors, label) {
  check(`${label}: no page errors`, errors.length === 0, errors.join("; "));
  await ctx.close();
}

(async () => {
  // ONLY=ready,yearly runs just those states (for a quick look); the default is every state. A name that isn't a state
  // is a mistake: refused before anything starts, never a run of nothing that passes
  const only = (process.env.ONLY ?? "").split(",").map((n) => n.trim()).filter(Boolean);
  const unknown = only.filter((n) => !Object.hasOwn(S, n));
  if (unknown.length) { console.log(`FAIL ONLY names no such state: ${unknown.join(", ")} (states: ${Object.keys(S).join(", ")})`); process.exit(1); }
  const server = await serve();
  const browser = await chromium.launch();
  try {
    for (const name of Object.keys(S).filter((n) => !only.length || only.includes(n))) {
      for (const phone of [false, true]) {
        const label = `${name} ${phone ? "390" : "1280"}`;
        const { ctx, page, errors, log, release, releaseGet } = await open(browser, name, phone);
        try { await act(page, name, phone); } catch (e) {
          await page.screenshot({ path: path.join(OUT, `FAILED-${name}-${phone ? "phone" : "desktop"}.png`) });
          // the widest elements, to find what pushed the layout
          console.log(JSON.stringify(await page.evaluate(() => [...document.querySelectorAll("body *")].map((el) => ({ el: `${el.tagName.toLowerCase()}.${String(el.className).split(" ").slice(0, 3).join(".")}`, w: Math.round(el.getBoundingClientRect().width), sw: el.scrollWidth }))
            .filter((x) => x.w > 400 || x.sw > 400).slice(0, 25))));
          throw e;
        }
        const text = await page.locator("body").innerText();

        // state specific checks (desktop and phone alike)
        if (name === "ready") {
          check(`${label}: Nova from the price list, $848.00 due at signup`, /\$499\/month/.test(text) && /\$848\.00/.test(text) && /Due at signup/.test(text));
          check(`${label}: no casual billing words`, !/\ba (month|year)\b|, once\b|Each month/.test(text));
          check(`${label}: tax line under the total`, /Plus applicable sales tax\./.test(text));
          check(`${label}: the owner sees the profit check (D-72)`, /Profit check/.test(text) && /Visible only to the two owners\./.test(text) && /Estimated margin 68%/.test(text));
          // REQ-BIL-55: the server's monthly revenue and cost with the margin (CodeRabbit on #227)
          check(`${label}: the profit check shows the monthly revenue and cost the server sent`, /Estimated monthly revenue\s+\$499\.00/.test(text) && /Estimated monthly cost\s+\$150\.00/.test(text));
          check(`${label}: no price inputs for a ready plan`, (await page.locator(".ps input[inputmode=decimal]").count()) === 1, "only the discount percent");
        }
        if (name === "yearly") {
          check(`${label}: trial lines name no date`, /Due at signup/.test(text) && /\$0\.00/.test(text) && /\$4,990\/year/.test(text)
            && /First charge when the 5-day trial ends: \$5,339\.00/.test(text) && /Setup fee plus first year, unless canceled during the trial\. Renews at \$4,990\.00\/year\./.test(text) && !/today|Dec \d/.test(text));
          check(`${label}: both languages included`, /Languages\s+English and Spanish, included/.test(text));
          check(`${label}: '2 months free' only on the Yearly choice`, (text.match(/2 months free/g) ?? []).length === 1);
        }
        if (name === "custom") {
          check(`${label}: Custom card shows no price`, !/\$\d/.test(await page.locator(".ps-plans [role=radio]", { hasText: "Custom" }).innerText()));
          check(`${label}: below the minimum, a reason is required`, /Below the Custom minimum\. Custom is for 10\+ users, with 4\+ locations or 3,000\+ minutes\/month\. This business has 8 users, 3 locations and 2,500 minutes\/month\./.test(text) && /\(required\)/.test(text));
          check(`${label}: nothing due before approval`, /Not sent yet\./.test(text) && /Nothing is due yet/.test(text));
          check(`${label}: Send for approval`, /Send for approval/.test(text));
        }
        if (name === "waiting") check(`${label}: waiting band, Change the request and Continue`, /Waiting for approval/.test(text) && /You can.t approve your own request/.test(text) && /Continue to add-ons/.test(text) && /Change the request/.test(text));
        if (name === "nullread") {
          check(`${label}: a read with no data is an error with Try again, never loading`, /The price list didn't load\./.test(text) && !/Loading the price list/.test(text)
            && (await page.getByRole("button", { name: "Try again" }).count()) === 1);
        }
        if (name === "replacechanged") {
          await page.getByRole("button", { name: "Replace and send" }).click();
          await page.waitForTimeout(900);
          const dlg = page.getByRole("alertdialog");
          const words = (await dlg.count()) ? await dlg.innerText() : "";
          check(`${label}: the server named another waiting request: the dialog asks again about that one (its own time)`,
            (await dlg.count()) === 1 && /Dec 4, 2026 at 11:05 AM/.test(words) && !/:42/.test(words), words.replace(/\s+/g, " "));
          if (phone) await layoutChecks(page, `${label} (dialog open)`);
          check(`${label}: the first try sent the request the dialog showed`, log.saves[0]?.p_acknowledgements?.replace_pending_request === REQ.id);
          await page.getByRole("button", { name: "Replace and send" }).click();
          await page.waitForTimeout(900);
          check(`${label}: confirmed again, it replaces exactly the request shown`, log.saves.length === 2 && log.saves[1]?.p_acknowledgements?.replace_pending_request === REQ_B.id,
            JSON.stringify(log.saves.map((x) => x.p_acknowledgements?.replace_pending_request)));
        }
        if (name === "busylock") {
          const core = page.locator(".ps-plans [role=radio]", { hasText: "Core" }).first();
          check(`${label}: while the save is on its way the plan cards are locked`, (await core.getAttribute("aria-disabled")) === "true");
          await core.click({ force: true }).catch(() => {});
          await page.waitForTimeout(200);
          check(`${label}: a click on another plan changes nothing while saving`, (await page.locator(".ps-plans [role=radio][aria-checked=true]").innerText()).includes("Nova"));
          release();
          await page.waitForTimeout(800);
          check(`${label}: the save that was shown is the one saved, then continued`, log.saves.length === 1 && log.saves[0].p_values.tier === "nova"
            && (await page.evaluate(() => document.body.dataset.continued)) === "saved");
        }
        if (name === "wizardretry") {
          check(`${label}: the reload after PRICE_LOCKED failed: error with Try again`, /The price list didn't load\./.test(text) && (await page.getByRole("button", { name: "Try again" }).count()) >= 1);
          await page.locator(".ps").getByRole("button", { name: "Try again" }).first().click();
          await page.waitForTimeout(500);
          const t2 = await page.locator(".ps").first().innerText();
          check(`${label}: Try again shows loading, never the old prices as ready`, /Loading the price list…/.test(t2) && !/\$499/.test(t2), t2.slice(0, 200).replace(/\s+/g, " "));
        }
        if (name === "wizardstale") {
          // leave the step while the save is held (discarding the changes), come back, then let the answer arrive
          await page.locator(".wiz-footer").getByRole("button", { name: "Back" }).click();
          await page.getByRole("button", { name: "Discard changes" }).click();
          await page.waitForTimeout(400);
          await page.evaluate(() => { const b = [...document.querySelectorAll("button")].find((x) => /^\s*(\d+\s*)?Plan\b/.test(x.innerText) && !x.closest(".ps")); b?.click(); });
          await page.locator(".ps").first().waitFor();
          await page.waitForTimeout(400);
          // an edit on this visit: Apex chosen, not saved
          await page.locator(".ps-plans [role=radio]", { hasText: "Apex" }).first().click();
          await page.waitForTimeout(300);
          const getsBefore = log.gets;
          release();
          await page.waitForTimeout(1200);
          check(`${label}: the earlier visit's save never moves the wizard on`, (await page.locator(".ps").count()) > 0 && /Choose a plan/.test(await page.locator(".ps").first().innerText()));
          const chosen = await page.locator(".ps-plans [role=radio][aria-checked=true]").innerText().catch(() => "");
          check(`${label}: the refresh brought plan version 1, and this visit's unsaved Apex is still chosen`, log.gets > getsBefore && /Version 1|version 1/.test(await page.locator(".ps").first().innerText())
            && /Apex/.test(chosen) && /Unsaved changes on this step/.test(await page.locator("body").innerText()), `gets ${getsBefore}->${log.gets}, chosen ${chosen.slice(0, 20)}`);
        }
        if (name === "wizardrefresh") {
          // the refresh after PRICE_LOCKED is still on its way: the old prices are on screen, saving waits
          const btn = page.locator(".ps-bar .owner-primary-button");
          const words = await page.locator(".ps").first().innerText();
          check(`${label}: while the new prices load, saving waits (disabled, with why)`, (await btn.getAttribute("aria-disabled")) === "true" && /Waiting for the latest prices\./.test(words), (await btn.innerText()) + " | " + (words.match(/Waiting.{0,40}/)?.[0] ?? ""));
          // the prices on screen are the old list's until the read is in: said in words, and no "now show the new list" yet (UX-1, UX-14)
          check(`${label}: while it loads the prices are marked in words as updating`, /Updating prices…/.test(words) && /still show the old list/.test(words), words.match(/.{0,60}Updating.{0,80}/)?.[0]);
          check(`${label}: no "now show the new list" and no "updated" note while it loads`, !/now show the new list/.test(words) && !/Price list v11, updated/.test(words));
          await shoot(page, path.join(OUT, `${name}-pending-${phone ? "phone" : "desktop"}.png`), !phone);
          const n = log.saves.length;
          await btn.click({ force: true }); await page.waitForTimeout(300);
          check(`${label}: a click while it loads sends nothing`, log.saves.length === n, `${log.saves.length} saves`);
          releaseGet();
          await page.waitForTimeout(800);
          check(`${label}: once the new list is in, saving is back and shows the new price`, (await btn.getAttribute("aria-disabled", { timeout: 3000 }).catch(() => "gone")) === null && /\$529/.test(await page.locator(".ps").first().innerText()));
          const after = await page.locator(".ps").first().innerText();
          check(`${label}: after the read the banner says the plans now show the new list, and "Updating prices" is gone`, /The plans below now show the new list\./.test(after) && !/Updating prices/.test(after));
        }
        if (name === "wizarddraft" || name === "wizarddraftcustom") {
          check(`${label}: the refresh failed: error with Try again`, /The price list didn't load\./.test(text));
          await page.locator(".ps").getByRole("button", { name: "Try again" }).first().click();
          await page.waitForTimeout(900);
          const t2 = await page.locator(".ps").first().innerText();
          if (name === "wizarddraft") {
            const chosen = await page.locator(".ps-plans [role=radio][aria-checked=true]").innerText().catch(() => "");
            const yearly = await page.getByRole("radio", { name: /Yearly/ }).getAttribute("aria-checked");
            check(`${label}: after Try again the unsaved choices are still there (Nova, yearly)`, /Nova/.test(chosen) && yearly === "true", `${chosen.slice(0, 20)} yearly=${yearly}`);
          } else {
            check(`${label}: after Try again the unsaved Custom form is still there`, /Custom/.test(await page.locator(".ps-plans [role=radio][aria-checked=true]").innerText().catch(() => ""))
              && (await page.getByLabel("Price per month", { exact: true }).inputValue()) === "2,900"
              && /fourth in March/.test(await page.getByLabel(/^Why Custom \(required\)/).inputValue()), t2.slice(0, 120).replace(/\s+/g, " "));
          }
          check(`${label}: "Unsaved changes" is true: the draft is on screen`, /Unsaved changes on this step/.test(await page.locator("body").innerText()));
        }
        if (name === "approved") check(`${label}: approved terms and amounts`, /Approved on/.test(text) && /\$4,899\.00/.test(text));
        if (name === "declined") check(`${label}: declined with the approver's reason`, /Declined on/.test(text) && /Their reason: "For four sites/.test(text) && /Nothing was charged/.test(text));
        if (name === "replace") {
          check(`${label}: replace asks first`, await page.getByRole("alertdialog").isVisible());
          check(`${label}: nothing sent before the answer`, log.saves.length === 0, `${log.saves.length} saves`);
          // the dialog's own buttons on a phone, while it is open (CodeRabbit on #227)
          if (phone) await layoutChecks(page, `${label} (dialog open)`);
          await page.getByRole("button", { name: "Replace and send" }).click();
          await page.waitForTimeout(600);
          const ack = log.saves[0]?.p_acknowledgements ?? {};
          check(`${label}: replace sends that request's id and the below minimum reason`, ack.replace_pending_request === REQ.id && /fourth site/.test(ack.custom_below_minimum ?? ""), JSON.stringify(ack));
          // reopen the dialog for the screenshot
          await finish(ctx, errors, label);
          const again = await open(browser, name, phone);
          await act(again.page, name, phone);
          await again.page.screenshot({ path: path.join(OUT, `${name}-${phone ? "phone" : "desktop"}.png`), fullPage: true });
          if (phone) await again.page.screenshot({ path: path.join(OUT, `${name}-phone-viewport.png`) });
          await finish(again.ctx, again.errors, `${label} (reopened)`);
          continue;
        }
        if (name === "loading") check(`${label}: loading words and the action waits`, /Loading the price list…/.test(text) && /Waiting for the price list\./.test(text));
        if (name === "error") {
          check(`${label}: error with Try again`, /The price list didn't load\./.test(text) && (await page.getByRole("button", { name: "Try again" }).count()) === 1);
          check(`${label}: never shown as $0 or nothing`, !/\$0\.00/.test(text));
        }
        if (name === "readonly") check(`${label}: read only for no permission`, /You can view this plan but not change it\./.test(text) && /needs billing permission/.test(text) && /Continue to add-ons/.test(text));
        if (name === "checkout") check(`${label}: read only while a Stripe payment is in progress`, /You can view this plan but not change it yet\./.test(text) && /A Stripe payment for this business is still in progress\./.test(text));
        if (name === "checkoutrefused") check(`${label}: CHECKOUT_IN_PROGRESS in words, with Reload`, /A Stripe payment for this business is still in progress\. Nothing was saved\./.test(text) && (await page.getByRole("button", { name: /Reload/ }).count()) >= 1);
        if (name === "stripe") check(`${label}: read only for Stripe with the Billing tab link`, /pays through Stripe/.test(text) && (await page.getByRole("link", { name: "Open the Billing tab" }).count()) === 1);
        if (name === "noprofit") {
          check(`${label}: no profit check without costs_visible`, !/Profit check/.test(text) && !/margin/i.test(text));
          check(`${label}: trial read only with the reason`, /Only an approver \(a Zella Voice owner or an admin the owners chose\) can give a free trial\./.test(text) && (await page.getByRole("switch").isDisabled()));
        }
        if (name === "approver" || name === "costsomitted") {
          check(`${label}: no profit check, margin, cost or "No revenue" (D-72)`, !/Profit check|margin|No revenue|cost/i.test(text), text.match(/.{0,40}(?:Profit check|margin|No revenue|cost).{0,40}/i)?.[0]);
          check(`${label}: the plan step still works (Nova chosen, the action ready)`, /Nova/.test(text) && (await page.locator(".ps-summary .owner-primary-button").count()) === 1);
        }
        if (name === "approver") check(`${label}: the trial switch stays theirs`, !(await page.getByRole("switch").isDisabled()));
        if (name === "pricechanged") {
          check(`${label}: the save sent the prices the card showed`, log.saves[0]?.p_values?.price_cents === 49900 && log.saves[0]?.p_values?.setup_fee_cents === 34900, JSON.stringify(log.saves[0]?.p_values));
          check(`${label}: PRICE_LOCKED shows the banner and the new list`, /The price list changed\./.test(text) && /Review the new prices before saving\./.test(text) && /\$529/.test(text) && /Price list v12/.test(text));
          check(`${label}: not continued`, (await page.evaluate(() => document.body.dataset.continued)) === undefined);
        }
        if (name === "withdraw") {
          check(`${label}: saving Nova asks before withdrawing the waiting request`, /This withdraws the Custom request waiting for approval\. Nothing has been saved yet\./.test(text) && log.saves.length === 0, `${log.saves.length} saves`);
          // it names the request it withdraws: when it was sent (CodeRabbit on #227)
          check(`${label}: the dialog names the request by when it was sent`, /The request was sent on Dec 4, 2026 at 9:42 AM\./.test(text), text.match(/The request was sent.{0,40}/)?.[0]);
          if (phone) await layoutChecks(page, `${label} (dialog open)`);
          await settled(page);
          await page.screenshot({ path: path.join(OUT, `${name}-${phone ? "phone" : "desktop"}.png`) });
          await page.getByRole("button", { name: /withdraw it/ }).click();
          await page.waitForTimeout(700);
          check(`${label}: confirmed, then saved`, log.saves.length === 1 && (await page.evaluate(() => document.body.dataset.continued)) === "saved");
          check(`${label}: the save names the request it withdraws (the server withdraws only that one)`,
            log.saves[0]?.p_acknowledgements?.replace_pending_request === PENDING.id, JSON.stringify(log.saves[0]?.p_acknowledgements));
          await finish(ctx, errors, label);
          continue;
        }
        if (name === "withdrawmeanwhile") {
          check(`${label}: a request sent meanwhile is never withdrawn unasked: the server refused, nothing saved, the page asks`,
            log.saves.length === 1 && !log.saves[0]?.p_acknowledgements?.replace_pending_request
            && /This withdraws the Custom request waiting for approval\. Nothing has been saved yet\./.test(text), `${log.saves.length} saves; ${text.slice(0, 160)}`);
          check(`${label}: the dialog names the newer request (sent at 11:05 AM)`, /The request was sent on Dec 4, 2026 at 11:05 AM\./.test(text), text.match(/The request was sent.{0,40}/)?.[0]);
          if (phone) await layoutChecks(page, `${label} (dialog open)`);
          await settled(page);
          await page.screenshot({ path: path.join(OUT, `${name}-${phone ? "phone" : "desktop"}.png`) });
          await page.getByRole("button", { name: /withdraw it/ }).click();
          await page.waitForTimeout(700);
          check(`${label}: confirmed, the save names the request the server named, then saved`,
            log.saves.length === 2 && log.saves[1]?.p_acknowledgements?.replace_pending_request === REQ_B.id
            && (await page.evaluate(() => document.body.dataset.continued)) === "saved", JSON.stringify(log.saves[1]?.p_acknowledgements));
          await finish(ctx, errors, label);
          continue;
        }
        // ---- CodeRabbit review 6201866631 ----
        if (name === "stripeold") {
          const sum = await page.locator(".ps-summary").innerText();
          check(`${label}: read only, the summary shows the saved price ($499), not the new list's ($529)`, /\$499\.00\/month/.test(sum) && /Renews at \$499\.00\/month/.test(sum) && !/\$529/.test(sum), sum.replace(/\s+/g, " ").slice(0, 200));
        }
        if (name === "becamereadonly") {
          await page.getByRole("button", { name: "Reload" }).first().click();
          await page.waitForTimeout(900);
          const t2 = await page.locator(".ps").first().innerText();
          const sum = await page.locator(".ps-summary").innerText();
          check(`${label}: after edit access is lost, the unsaved trial is gone: nothing unsaved, no $0.00 due`, /You can view this plan but not change it here\./.test(t2)
            && /\$848\.00/.test(sum) && !/\$0\.00/.test(sum) && (await page.evaluate(() => document.body.dataset.dirty)) === "0"
            && (await page.getByRole("switch").getAttribute("aria-checked")) !== "true", sum.replace(/\s+/g, " ").slice(0, 200));
        }
        // the one primary action: in the summary on a wide screen, in the pinned bar on a phone
        const actionText = async () => page.locator(phone ? ".ps-bar" : ".ps-summary .ps-act").innerText();
        if (name === "historiccustom") {
          const sum = `${await page.locator(".ps-summary").innerText()} ${await actionText()}`;
          check(`${label}: an approval before the Nova save is history: Custom is sent for approval, not approved`, /Send for approval/.test(sum) && !/These terms are now this business's plan/.test(text) && !/Continue to add-ons/.test(sum), sum.replace(/\s+/g, " ").slice(0, 200));
        }
        if (name === "approvedyearly") {
          const sum = `${await page.locator(".ps-summary").innerText()} ${await actionText()}`;
          check(`${label}: approved monthly terms with Yearly chosen: a new request, never $2,900.00/year`, /Send for approval/.test(sum) && !/\$2,900\.00\/year/.test(sum) && !/Continue to add-ons/.test(sum), sum.replace(/\s+/g, " ").slice(0, 200));
          await page.getByRole("radio", { name: /Monthly/ }).click(); await page.waitForTimeout(300);
          const back = `${await page.locator(".ps-summary").innerText()} ${await actionText()}`;
          check(`${label}: back to Monthly, the approved terms and Continue again`, /\$2,900\.00\/month/.test(back) && /Continue to add-ons/.test(back), back.replace(/\s+/g, " ").slice(0, 200));
        }
        if (name === "novawaiting") {
          check(`${label}: Nova in force and the waiting Custom request both in view`, /A Custom request is waiting for approval\./.test(text) && /Sent on Dec 4, 2026 at 9:42 AM\. Nova stays this business's plan until an approver decides\./.test(text)
            && /Nova/.test(await page.locator(".ps-plans [role=radio][aria-checked=true]").innerText()), text.match(/A Custom request.{0,160}/)?.[0]);
          check(`${label}: no cost in the notice`, !/\$/.test(text.match(/A Custom request is waiting for approval\..{0,200}/)?.[0] ?? "$"));
        }
        if (name === "replacelost") {
          await page.getByRole("button", { name: "Replace and send" }).click();
          await page.waitForTimeout(700);
          const t2 = await page.locator("body").innerText();
          check(`${label}: a reply that can't be read closes the dialog and stays unconfirmed, with Reload`, (await page.getByRole("alertdialog").count()) === 0
            && /We couldn't confirm the save\. Reload to see what was saved\./.test(t2) && !/Kept the waiting request/.test(t2) && (await page.getByRole("button", { name: "Reload" }).count()) >= 1, t2.match(/We couldn.{0,80}/)?.[0]);
        }
        if (name === "withdrawlookup") {
          const dlg = page.getByRole("alertdialog");
          const words = (await dlg.count()) ? await dlg.innerText() : "";
          check(`${label}: while the newer request is read, the dialog stays open and saving waits`, /Checking which one before anything is saved/.test(words)
            && (await dlg.getByRole("button", { name: /withdraw it/ }).isDisabled()), words.replace(/\s+/g, " "));
          if (phone) await layoutChecks(page, `${label} (dialog checking)`);
          await page.locator(".ps-plans [role=radio]", { hasText: "Core" }).first().click({ force: true, timeout: 1500 }).catch(() => {});
          releaseGet();
          await page.waitForTimeout(900);
          const after = await dlg.innerText();
          check(`${label}: the dialog names the plan it saves and the request it withdraws`, /Save Nova and withdraw it/.test(after) && /sent on Dec 4, 2026 at 11:05 AM/.test(after), after.replace(/\s+/g, " "));
          await dlg.getByRole("button", { name: /withdraw it/ }).click();
          await page.waitForTimeout(800);
          check(`${label}: confirmed, it saves exactly that plan and withdraws exactly that request`, log.saves.length === 2 && log.saves[1].p_values.tier === "nova"
            && log.saves[1].p_acknowledgements?.replace_pending_request === REQ_B.id, JSON.stringify(log.saves.map((x) => [x.p_values.tier, x.p_acknowledgements?.replace_pending_request])));
          await finish(ctx, errors, label);
          continue;
        }
        if (name === "twowarnings") {
          await page.getByRole("textbox", { name: /^Reason/ }).fill("Fake: a reason for the $0 price");
          await page.getByRole("button", { name: "Save with this reason" }).click();
          await page.waitForTimeout(800);
          const box = page.getByRole("textbox", { name: /^Reason/ });
          check(`${label}: the second warning opens with an empty reason and Save waits for one`, /These minutes are higher than the usual limit\./.test(await page.locator("body").innerText())
            && (await box.inputValue()) === "" && (await page.getByRole("button", { name: "Save with this reason" }).isDisabled()), await box.inputValue());
          if (phone) await layoutChecks(page, `${label} (dialog open)`);
          await box.fill("Fake: a reason for the minutes");
          await page.getByRole("button", { name: "Save with this reason" }).click();
          await page.waitForTimeout(800);
          const acks = log.saves[2]?.p_acknowledgements ?? {};
          check(`${label}: each warning is sent with its own reason`, acks.price_zero === "Fake: a reason for the $0 price" && acks.minutes_high === "Fake: a reason for the minutes", JSON.stringify(acks));
          await finish(ctx, errors, label);
          continue;
        }
        if (name === "remountsave") {
          await page.evaluate(() => window.__planReload());
          await page.waitForTimeout(800);
          const core = page.locator(".ps-plans [role=radio]", { hasText: "Core" }).first();
          check(`${label}: a refresh while the save is on its way starts the body again, and the choices stay locked`, /Version 1 saved/.test(await page.locator(".ps-summary").innerText())
            && (await core.getAttribute("aria-disabled")) === "true");
          release();
          await page.waitForTimeout(900);
          check(`${label}: that save's answer refreshes the plan but neither clears the newer body nor moves on`, (await page.evaluate(() => document.body.dataset.continued)) === undefined
            && (await page.evaluate(() => document.body.dataset.saved)) === "1" && (await core.getAttribute("aria-disabled")) !== "true");
        }
        if (name === "discountrefresh") {
          const pct = page.getByLabel("Discount", { exact: true });
          await pct.fill("5");
          await page.getByRole("button", { name: "Request discount" }).click();
          await page.waitForTimeout(600);
          check(`${label}: a 5% request waits for approval`, /Waiting for approval\. The discount applies once/.test(await page.locator(".ps").first().innerText()));
          await page.evaluate(() => window.__planReload());
          await page.waitForTimeout(900);
          const t2 = await page.locator(".ps").first().innerText();
          check(`${label}: once approved and the plan is read again, the discount is in force and no longer waiting`, !/Waiting for approval\. The discount applies once/.test(t2)
            && /5%, \$24\.95 off/.test(t2) && (await pct.inputValue()) === "5", t2.match(/Discount on the plan fee.{0,40}/)?.[0]);
          await pct.fill("7");
          await page.evaluate(() => window.__planReload());
          await page.waitForTimeout(900);
          check(`${label}: a percent typed and not requested stays as typed after a read`, (await pct.inputValue()) === "7", await pct.inputValue());
          await pct.fill("5");
        }
        if (name === "rocustom") {
          const sum = await page.locator(".ps-summary").innerText();
          check(`${label}: read only, the Custom plan in force with its saved prices, not the waiting request`, /\$2,900\.00\/month/.test(sum) && /Due at signup/.test(sum) && !/Waiting for approval\./.test(sum), sum.replace(/\s+/g, " ").slice(0, 200));
          check(`${label}: the waiting request is named in the notice, with nothing about saving`, /A Custom request is waiting for approval\./.test(text) && /Sent on Dec 4, 2026 at 11:05 AM\./.test(text) && !/Saving another plan here/.test(text));
        }
        if (name === "retryapproved") {
          await page.waitForTimeout(600);
          const t2 = await page.locator("body").innerText();
          check(`${label}: a retry answering "already approved" reads the plan again and never moves on`, /That request was already approved\. The plan is read again to show what is in force\./.test(t2)
            && (await page.evaluate(() => document.body.dataset.continued)) === undefined && log.gets >= 2, `gets ${log.gets}`);
        }
        if (name === "oldlist") {
          const sum = `${await page.locator(".ps-summary").innerText()} ${await actionText()}`;
          check(`${label}: an unchanged plan saved under the old list shows its saved price while the step only continues`, /\$499\.00\/month/.test(sum) && !/\$529/.test(sum) && /Continue to add-ons/.test(sum), sum.replace(/\s+/g, " ").slice(0, 220));
          await page.getByRole("radio", { name: /Yearly/ }).click(); await page.waitForTimeout(300);
          const save = `${await page.locator(".ps-summary").innerText()} ${await actionText()}`;
          check(`${label}: a change to save shows the new list's price`, /\$5,290/.test(save) && /Save/.test(save), save.replace(/\s+/g, " ").slice(0, 220));
        }
        if (name === "viewrequest") {
          await page.getByRole("button", { name: "View the request" }).click(); await page.waitForTimeout(400);
          const monthly = await page.getByRole("radio", { name: /Monthly/ }).getAttribute("aria-checked");
          const spanish = await page.getByRole("checkbox", { name: "Spanish" }).getAttribute("aria-checked");
          check(`${label}: View the request takes the request's own billing and languages (monthly, English)`, monthly === "true" && spanish === "false"
            && /Custom/.test(await page.locator(".ps-plans [role=radio][aria-checked=true]").innerText()), `monthly=${monthly} spanish=${spanish}`);
        }
        if (name === "discountdeclined") {
          const pct = page.getByLabel("Discount", { exact: true });
          await pct.fill("5");
          await page.getByRole("button", { name: "Request discount" }).click();
          await page.waitForTimeout(600);
          check(`${label}: the request waits for approval`, /Waiting for approval\. The discount applies once/.test(await page.locator(".ps").first().innerText()));
          await page.evaluate(() => window.__planReload());
          await page.waitForTimeout(900);
          const t2 = await page.locator(".ps").first().innerText();
          check(`${label}: after a read where it isn't in force, "waiting" is not claimed again; the field shows the percent in force`,
            !/Waiting for approval\. The discount applies once/.test(t2) && /Your request for 5% isn't in force\. It applies only once an approver approves it; a declined request changes nothing below\./.test(t2)
            && (await pct.inputValue()) === "", t2.match(/Your request.{0,80}/)?.[0]);
        }
        if (name === "nolist") check(`${label}: no price list in words, never a connection problem`, /No price list is published yet\. Tell the Zella Voice owner\./.test(text) && !/Check your connection/.test(text));
        if (name === "compare") check(`${label}: compare from the server's values, blank never 0`, /Overage rate/.test(text) && !/>0</.test(await page.locator(".ps .owner-table").innerHTML()));
        // the published limits (zella_plan_step_options): calls at the same time and CRM contacts, unlimited in words
        if (name === "compare") {
          const table = await page.locator(".ps .owner-table").innerText();
          check(`${label}: Compare plans shows calls at the same time from the price list`, /Calls at the same time\s+2\s+5\s+10/.test(table), table.match(/Calls at the same time[\s\S]{0,30}/)?.[0]);
          check(`${label}: an uncapped limit reads Unlimited`, /Custom fields[\s\S]{0,60}?\b20\s+Unlimited/.test(table), table.match(/Custom fields[\s\S]{0,60}/)?.[0]);
          check(`${label}: the Core card lists its CRM contacts`, /1,000 CRM contacts/.test(await page.locator(".ps-plans [role=radio]", { hasText: "Core" }).first().innerText()));
        }
        if (name === "addons") check(`${label}: add-ons notice on a tier change`, /Changing from Nova to Core can change the add-ons/.test(text));
        if (name === "mfa") {
          check(`${label}: step up prompt`, /Confirm it's you/.test(text));
          if (phone) await layoutChecks(page, `${label} (dialog open)`);
          await settled(page);
          await page.screenshot({ path: path.join(OUT, `${name}-${phone ? "phone" : "desktop"}.png`) });
          // CodeAnt on #227: the code field gets its own spacing and size (input.ps-code)
          const codeStyle = await page.getByLabel("6-digit code").evaluate((el) => getComputedStyle(el).letterSpacing);
          check(`${label}: the code field has its letter spacing`, codeStyle !== "normal" && parseFloat(codeStyle) > 0, codeStyle);
          await page.getByLabel("6-digit code").fill("123456");
          await page.getByRole("button", { name: "Confirm and save" }).click();
          await page.waitForTimeout(900);
          const keys = log.saves.map((s) => s.p_idempotency_key);
          check(`${label}: after the code, the same save is sent again with the same key`, log.saves.length === 2 && keys[0] === keys[1], `${log.saves.length} saves`);
          check(`${label}: saved and continued`, (await page.evaluate(() => document.body.dataset.continued)) === "saved");
          await finish(ctx, errors, label);
          continue;
        }
        if (name === "lost") check(`${label}: a lost answer never says saved`, /We couldn't confirm the save\. Reload to see what was saved\./.test(text) && (await page.evaluate(() => document.body.dataset.continued)) === undefined);
        if (name === "trialrefused") check(`${label}: TRIAL_OWNER_ONLY in words`, /Only an approver \(a Zella Voice owner or an admin the owners chose\) can give a free trial\. Nothing was saved\./.test(text));
        if (name === "wizard") check(`${label}: the step renders inside the real wizard`, /Choose a plan/.test(text) && /Due at signup/.test(text) && (await page.locator(".wiz").count()) > 0);
        if (name === "wizard") await barChecks(page, label);
        if (name === "ready" && !phone) check(`${label}: wide step keeps the summary's action, no pinned bar`, await page.locator(".ps-summary .ps-act").isVisible() && !(await page.locator(".ps-bar").isVisible()));
        if (name === "classic") {
          const radius = await page.locator(".ps-summary .owner-primary-button").evaluate((el) => getComputedStyle(el).borderTopLeftRadius);
          check(`${label}: the Classic look keeps its own button corners (not the pill)`, radius !== "999px" && parseFloat(radius) <= 12, radius);
        }
        if (name === "saved") {
          if (!phone) check(`${label}: after the save the summary says so and offers Continue, never 'Not saved yet'`,
            /Plan saved as version 1\./.test(text) && !/Not saved yet/.test(text) && /Continue to add-ons/.test(await page.locator(".ps-summary").innerText()));
          const sent = log.saves[0]?.p_values ?? {};
          // and the price list version shown (CodeRabbit review 6201866631)
          check(`${label}: Nova sends its choices, the two prices and the price list version shown, no limits`, JSON.stringify(Object.keys(sent).sort()) === JSON.stringify(["billing_interval", "catalog_version", "languages", "price_cents", "setup_fee_cents", "tier", "trial_enabled"])
            && sent.price_cents === 49900 && sent.setup_fee_cents === 34900 && sent.catalog_version === "v11", JSON.stringify(sent));
          check(`${label}: saved, then continued`, (await page.evaluate(() => document.body.dataset.continued)) === "saved");
        }
        // who approves is zella_can_approve: never "the owner or the partner approves" (owner decision, 4 Dec 2026)
        check(`${label}: approvals named as an approver, never the owner or the partner`, !/owner or the partner (approves|can)/i.test(text), text.match(/.{0,40}owner or the partner.{0,40}/i)?.[0]);
        if (phone && name !== "loading") await layoutChecks(page, label);
        if (phone && name === "ready") await smallTargetsSelfTest(page, label);
        if (phone && name === "loading") await layoutChecks(page, label);

        await shoot(page, path.join(OUT, `${name}-${phone ? "phone" : "desktop"}.png`), true);
        if (phone) await shoot(page, path.join(OUT, `${name}-phone-viewport.png`), false);
        if (name === "ready") {
          // PR #227 review: a selected segmented button keeps a visible focus ring for keyboard users (UX-17)
          await page.getByRole("switch").focus();
          await page.keyboard.press("Tab");
          const ring = await page.evaluate(() => { const el = document.activeElement; return { text: el.innerText.trim(), checked: el.getAttribute("aria-checked"), visible: el.matches(":focus-visible"), shadow: getComputedStyle(el).boxShadow }; });
          check(`${label}: the selected language keeps its focus ring`, /English$/.test(ring.text) && ring.checked === "true" && ring.visible && /0px 0px 0px 3px/.test(ring.shadow), JSON.stringify(ring));
          // CodeAnt on #227: a solid outline in the primary color as well (the ring alone is faint)
          const outline = await page.evaluate(() => { const st = getComputedStyle(document.activeElement); const probe = document.createElement("span"); probe.style.color = "var(--zella-primary)"; document.activeElement.parentElement.append(probe);
            const primary = getComputedStyle(probe).color; probe.remove(); return { style: st.outlineStyle, width: st.outlineWidth, color: st.outlineColor, primary }; });
          check(`${label}: keyboard focus has a solid 2px outline in the primary color`, outline.style === "solid" && outline.width === "2px" && outline.color === outline.primary && /^rgb\(/.test(outline.color), JSON.stringify(outline));
          // forced colors drop the shadow: the focus outline stays (CodeRabbit on #227, UX-17)
          await page.emulateMedia({ forcedColors: "active" });
          const forced = await page.evaluate(() => { const st = getComputedStyle(document.activeElement); return { style: st.outlineStyle, width: st.outlineWidth }; });
          check(`${label}: in forced colors the focused control has an outline`, forced.style === "solid" && parseFloat(forced.width) >= 2, JSON.stringify(forced));
          await page.emulateMedia({ forcedColors: "none" });
          // PR #227 review: the discount error is tied to its field (aria-describedby), not only announced
          const pct = page.getByLabel("Discount", { exact: true });
          await pct.fill("abc");
          const tied = await pct.evaluate((el) => { const id = el.getAttribute("aria-describedby"); const e = id && document.getElementById(id); return { id, invalid: el.getAttribute("aria-invalid"), role: e?.getAttribute("role"), text: e?.innerText ?? "" }; });
          check(`${label}: the discount error is described by the field`, tied.invalid === "true" && tied.role === "alert" && tied.text.length > 0, JSON.stringify(tied));
          await pct.fill("");
          // PR #227 review: at a fractional width just under 900px the action stays pinned
          const frac = await page.evaluate(async () => {
            const ps = document.querySelector(".ps"); ps.style.width = "899.5px";
            await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));
            const bar = getComputedStyle(document.querySelector(".ps-bar")).display, act = getComputedStyle(document.querySelector(".ps-summary .ps-act")).display;
            ps.style.width = ""; return { bar, act, width: ps.getBoundingClientRect().width };
          });
          check(`${label}: at 899.5px the pinned bar shows and the summary's action hides`, frac.bar !== "none" && frac.act === "none", JSON.stringify(frac));
        }
        // PR #227 review: Continue continues (never saves), whatever the next step is called
        if (name === "waiting") {
          await page.locator(phone ? ".ps-bar .owner-primary-button" : ".ps-summary .owner-primary-button").filter({ hasText: "Continue to add-ons" }).click();
          await page.waitForTimeout(300);
          check(`${label}: Continue to add-ons continues and saves nothing`, (await page.evaluate(() => document.body.dataset.continued)) === "plain" && log.saves.length === 0, `${log.saves.length} saves`);
        }
        if (!phone && name === "wizard") await shoot(page, path.join(OUT, `${name}-desktop-viewport.png`), false);
        await finish(ctx, errors, label);
      }
    }
  } finally {
    await browser.close();
    await server.close();
  }
  console.log(`\n${passes} passed, ${fails} failed. Screenshots: ${OUT}`);
  process.exit(fails ? 1 : 0);
})();
