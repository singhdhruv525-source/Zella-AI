// Billing screens (branch claude/billing-screens): before and after screenshots and browser checks. Test only.
// Sign in goes to the local Supabase stand-in (localhost:54321, isolated test database); every billing read is answered
// inside the browser from made up test data (example.com, 555 numbers), and every change is answered in the browser
// too, so nothing is written anywhere. Widths 1440 and 375, scale 2.
//   node tests/browser/billing-screens.cjs <before|after> <outDir>   (before app on 5192, after app on 5193)
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const fs = require("fs");
const WHICH = process.argv[2] ?? "after";
const APP = WHICH === "before" ? "http://localhost:5192" : "http://localhost:5193";
const BACKEND = "http://localhost:54321";
const OUT = process.argv[3]; fs.mkdirSync(OUT, { recursive: true });
const BIZ = "b0000000-0000-0000-0000-000000000001";   // Glow Studio, America/Chicago (test data)
const out = []; const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x ? ": " + x : ""}`);
const NOW = Date.parse("2026-12-02T20:40:00Z");
const at = (min) => new Date(NOW + min * 60000).toISOString();
const id = (n) => `c0000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

// ---- test data
const overview = {
  plan: { tier: "nova", price_cents: 14900, billing_interval: "monthly", setup_fee_cents: 0, minutes: 500, texts: 1000, emails: 2000, team_seats: 3, phone_numbers: 1, languages: ["en", "es"], overage_cents_per_minute: 40 },
  subscription: { status: "active", current_period_end: "2026-12-16T06:00:00Z", trial_end_at: null },
  period: { from: "2026-11-16T06:00:00Z", to: "2026-12-16T06:00:00Z", days_left: 14, trial: false },
  usage: { minutes: { configured: true, used: 212, included: 500, over: 0, remaining: 288, buffer: 0, buffer_remaining: 0, percent_used: 42 },
    texts: { configured: true, used: 410, included: 1000, over: 0, remaining: 590, buffer: 50, buffer_remaining: 50, percent_used: 41 },
    emails: { configured: true, used: 1730, included: 2000, over: 0, remaining: 270, buffer: 100, buffer_remaining: 100, percent_used: 86 } },
  balances: [{ resource: "minutes", kind: "plan", granted: 500, used: 212, remaining: 288, expires_at: "2026-12-16T06:00:00Z" },
    { resource: "minutes", kind: "pack", pack: "minutes_250", granted: 250, used: 0, remaining: 250, expires_at: "2027-02-28T20:00:00Z" }],
  packs: [{ code: "minutes_250", resource: "minutes", quantity: 250, price_cents: 9900, rollover_if_unused: 0, valid_days: 90 },
    { code: "texts_500", resource: "texts", quantity: 500, price_cents: 1500, rollover_if_unused: 0, valid_days: 90 }],
  auto_reload: [],
};
const line = (n, o) => ({ line_id: id(n), kind: "extra_location", location_id: null, reason_code: null, monthly_price_minor: 3900, amount_today_minor: null, confirm_by: null,
  pay_by: at(7 * 1440), ends_at: null, pay_url: null, can_confirm: false, can_refresh: false, can_retry: false, can_cancel: false, created_at: at(-60 * n), ...o });
const ownerExtras = (variant) => ({
  business_id: BIZ, currency: "USD", time_zone: "America/New_York", payments_live: variant !== "off", plan_monthly_minor: 14900, extras_monthly_minor: variant === "off" ? 0 : 5400,
  items: variant === "off" ? [line(9, { what: "Extra location: Bayside", stage: "dry_run", status: "dry_run" })]
    : variant === "empty" ? []
    : [
      variant === "failed"
        ? line(1, { what: "Extra location: Bayside", stage: "waiting_for_payment", status: "payment_failed", reason_code: "PAYMENT_NEEDS_ACTION", amount_today_minor: 1820,
          pay_url: "https://invoice.stripe.com/i/test_only", can_retry: true, can_cancel: true })
        : line(1, { what: "Extra location: Bayside", stage: "waiting_for_payment", status: "previewed", amount_today_minor: 1820, confirm_by: at(15), can_confirm: true, can_cancel: true }),
      line(2, { kind: "extra_location", what: "Extra location: Harbor", stage: "active", status: "active", location_id: id(102) }),
      line(3, { kind: "extra_phone_number", what: "Extra number for Main", stage: "active", status: "active", monthly_price_minor: 1500, location_id: id(103) }),
      line(4, { kind: "extra_phone_number", what: "Extra number for Harbor", stage: "ending", status: "ending", monthly_price_minor: 1500, ends_at: "2026-12-16T06:00:00Z", location_id: id(102) }),
      line(5, { what: "Extra location: Lakeside", stage: "cancelled", status: "cancelled", reason_code: "NOT_PAID", pay_by: "2026-11-20T18:00:00Z" }),
    ],
});
const invoice = (n, o) => ({ number: `ZV-2026-00${n}`, status: "paid", total_minor: 14900, amount_paid_minor: 14900, currency: "usd", hosted_invoice_url: "https://invoice.stripe.com/i/test_only",
  invoice_pdf: "https://pay.stripe.com/invoice/test_only/pdf", created_at: at(-n * 30 * 1440), paid_at: at(-n * 30 * 1440), ...o });
const ownerInvoices = [invoice(1, { total_minor: 16610, amount_paid_minor: 16610 }), invoice(2, { number: "ZV-2026-003", total_minor: 1820, amount_paid_minor: 0, status: "open" }), invoice(3, { number: "ZV-2026-002" })];
const adminInvoices = ownerInvoices.map((x, i) => ({ ...x, id: id(500 + i), business_id: BIZ, business_name: "Glow Studio", kind: i === 1 ? "upgrade" : "renewal", livemode: false }));
const req = (n, o) => ({ id: id(200 + n), business_id: BIZ, business_name: "Glow Studio", price_cents: 3900, currency: "USD", reason: "Second shop on the bay", requested_as: "business_owner",
  status: "requested", created_at: at(-n * 600), expires_at: at(7 * 1440 - n * 600), decided_at: null, location_id: null, can_decide: true, ...o });
const locRequests = (approver) => ({ items: [
  req(1, { name: "Bayside", can_decide: approver }),
  req(2, { name: "Uptown", status: "approved", decided_at: at(-900), can_decide: false }),
  req(3, { name: "Harbor", status: "approved", location_id: id(102), can_decide: false }),
  req(4, { name: "Lakeside", status: "expired", can_decide: false }),
  req(5, { name: "Midtown", status: "rejected", can_decide: false }),
  req(6, { name: "Riverside", status: "cancelled", can_decide: false })] });
const allRequests = { items: [req(1, { name: "Bayside" }), req(7, { name: "Eastgate", business_id: "b0000000-0000-0000-0000-000000000002", business_name: "Bright Smile Dental", can_decide: false })] };
const numbersWaiting = { items: [{ line_id: id(301), business_id: BIZ, business: "Glow Studio", what: "Extra number for Main", price_cents: 1500, currency: "USD",
  reason: "A second line for bookings", requested_as: "platform_admin", requested_at: at(-120), own_request: false }] };

// ---- what the browser is answered, per scenario
let S = {};
const refuse = (code) => ({ __status: 400, body: { code: "P0001", message: code, details: null, hint: null } });
function rpcAnswer(name, args = {}) {
  const k = S[name];
  if (k === "hang") return "hang";
  if (k === "error") return { __status: 500, body: { code: "XX000", message: "Test outage", details: null, hint: null } };
  if (k && k.__status) return k;
  switch (name) {
    case "zella_billing_overview": return overview;
    case "zella_payments_live": return S.live ?? true;
    case "zella_owner_extra_lines": return k ?? ownerExtras(S.extras ?? "states");
    case "zella_owner_invoices": return k ?? (S.extras === "off" ? [] : ownerInvoices);
    case "zella_admin_invoices": return k ?? (S.live === false ? [] : adminInvoices);
    case "zella_location_requests": return k ?? (args.p_business ? locRequests(S.approver !== false) : allRequests);
    case "zella_extra_lines_requested": return k ?? (S.approver === false ? refuse("NOT_ALLOWED") : numbersWaiting);
    case "zella_owner_extra_line_confirm": case "zella_owner_extra_line_cancel": case "zella_owner_extra_line_retry": case "zella_owner_extra_line_refresh":
    case "zella_location_request_decide": case "zella_extra_line_decide":
      return S.write ?? refuse("NOT_ALLOWED");
    default: return undefined;
  }
}

async function context(b, w, who) {
  const ctx = await b.newContext({ viewport: { width: w, height: w < 500 ? 812 : 900 }, deviceScaleFactor: 2, isMobile: w < 500, hasTouch: w < 500, reducedMotion: "reduce", timezoneId: "America/New_York" });
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const rq = r.request(), u = new URL(rq.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    const rpc = (u.pathname.match(/\/rest\/v1\/rpc\/([a-z_0-9]+)/) ?? [])[1];
    if (rpc) {
      let args = {}; try { args = JSON.parse(rq.postData() ?? "{}") ?? {}; } catch { /* none */ }
      const a = rpcAnswer(rpc, args);
      if (a === "hang") return;   // never answered: the loading state
      if (a !== undefined) {
        const status = a?.__status ?? 200; const body = a?.__status ? a.body : a;
        return r.fulfill({ status, contentType: "application/json", headers: { "access-control-allow-origin": "*" }, body: JSON.stringify(body) });
      }
    }
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try { const res = await fetch(t.href, { method: rq.method(), headers: rq.headers(), body: ["GET", "HEAD"].includes(rq.method()) ? undefined : rq.postDataBuffer() });
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body: Buffer.from(await res.arrayBuffer()) }); } catch { await r.abort(); }
  });
  const p = await ctx.newPage(); p.setDefaultTimeout(15000);
  p.errors = []; p.on("pageerror", (e) => p.errors.push(e.message));
  await p.goto(APP + (who.startsWith("owner@") ? "/app" : "/")); await p.fill('input[type="email"]', who);
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1"); await p.click('button[type="submit"]'); await p.waitForTimeout(3000);
  return { ctx, p };
}

const shots = [];
async function shot(p, name, w, { el = null } = {}) {
  await p.waitForTimeout(500);
  const file = `${OUT}/${name}-${w}.png`;
  if (el) await (await p.locator(el).first()).screenshot({ path: file }); else await p.screenshot({ path: file, fullPage: !/popup|dialog/.test(name) });
  shots.push(file);
  const txt = await p.evaluate(() => document.body.innerText);
  const sw = await p.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  check(`${WHICH} ${name} ${w}: no sideways page scroll`, sw <= 0, `${sw}px`);
  if (WHICH === "after") {
    check(`${WHICH} ${name} ${w}: brand in full`, !/\bZella\b(?![  ]Voice)/.test(txt.replace(/zella_[a-z_]+/g, "")));
    check(`${WHICH} ${name} ${w}: no internal codes on screen`, !/\b[A-Z]{3,}_[A-Z_]{3,}\b|\bzella_[a-z_]+/.test(txt), (txt.match(/\b[A-Z]{3,}_[A-Z_]{3,}\b|\bzella_[a-z_]+/) ?? [""])[0]);
    check(`${WHICH} ${name} ${w}: no "end of the month" pack wording`, !/end of the month you buy/.test(txt));
  }
  return txt;
}

async function adminTab(b, w, scen, name, after = null) {
  S = scen; const { ctx, p } = await context(b, w, "admin@zella.test");
  await p.goto(`${APP}/businesses/${BIZ}/billing`); await p.waitForTimeout(2500);
  if (after) await after(p);
  const t = await shot(p, name, w); check(`${name} ${w}: no page errors`, p.errors.length === 0, p.errors.slice(0, 2).join(" | "));
  await ctx.close(); return t;
}
async function payments(b, w, scen, name, tab = null, after = null) {
  S = scen; const { ctx, p } = await context(b, w, "admin@zella.test");
  await p.goto(`${APP}/plans`); await p.waitForTimeout(2000);
  await p.click("#pd-view-businesses"); await p.waitForTimeout(1200);
  await p.click(".pd-payments-records > summary"); await p.waitForTimeout(800);
  if (tab) { await p.locator(".pd-payments-records").getByRole("tab", { name: tab }).click(); await p.waitForTimeout(1200); }
  if (after) await after(p);
  await p.locator(".pd-payments-records").scrollIntoViewIfNeeded();
  const t = await shot(p, name, w, { el: after ? null : ".pd-payments-records" });
  check(`${name} ${w}: no page errors`, p.errors.length === 0, p.errors.slice(0, 2).join(" | "));
  await ctx.close(); return t;
}
async function crm(b, w, scen, name, page = "plan", after = null) {
  S = scen; const { ctx, p } = await context(b, w, "owner@glow.test");
  await p.goto(`${APP}/app/settings/billing/${page}`); await p.waitForTimeout(2500);
  if (after) await after(p);
  const t = await shot(p, name, w); check(`${name} ${w}: no page errors`, p.errors.length === 0, p.errors.slice(0, 2).join(" | "));
  await ctx.close(); return t;
}

process.on("unhandledRejection", (e) => { console.log(out.join("\n")); console.log("STOPPED:", String(e).slice(0, 800)); process.exit(1); });
(async () => {
  const b = await chromium.launch();
  for (const w of [1440, 375]) {
    // the same default data before and after: only additions may differ
    await adminTab(b, w, {}, `1-admin-billing-tab-${WHICH}`);
    await payments(b, w, {}, `2-admin-payments-${WHICH}`);
    await crm(b, w, {}, `3-crm-current-plan-${WHICH}`);
    await crm(b, w, {}, `3-crm-balances-packs-${WHICH}`, "balances");
    if (WHICH === "before") continue;
    // admin Billing tab states
    await adminTab(b, w, { approver: false }, "1-admin-billing-tab-not-approver");
    await adminTab(b, w, { live: false }, "1-admin-billing-tab-payments-off");
    await adminTab(b, w, { zella_location_requests: "hang", zella_admin_invoices: "hang" }, "1-admin-billing-tab-loading");
    await adminTab(b, w, { zella_location_requests: { items: [] }, zella_extra_lines_requested: { items: [] }, zella_admin_invoices: [] }, "1-admin-billing-tab-empty");
    await adminTab(b, w, { zella_location_requests: "error", zella_admin_invoices: "error" }, "1-admin-billing-tab-error");
    await adminTab(b, w, { write: refuse("OWN_REQUEST") }, "1-admin-approve-popup-refused", async (p) => {
      await p.getByRole("button", { name: "Approve", exact: true }).first().click(); await p.waitForTimeout(600);
      await p.locator(".zp textarea, .zp input").first().fill("Lease checked, second shop"); await p.locator(".zp button[type=submit]").click(); await p.waitForTimeout(1200);
      const t = await p.evaluate(() => document.querySelector(".zp")?.innerText ?? "");
      check(`approve refused ${w}: says why and that nothing changed`, /other approver decides\. Nothing changed\./.test(t), t.slice(-160));
    });
    await adminTab(b, w, {}, "1-admin-approve-popup", async (p) => {
      await p.getByRole("button", { name: "Approve", exact: true }).first().click(); await p.waitForTimeout(800);
    });
    // Payments states
    await payments(b, w, {}, "2-admin-payments-paid-extras", "Paid extras");
    await payments(b, w, { approver: false, zella_location_requests: refuse("NOT_ALLOWED") }, "2-admin-payments-paid-extras-not-approver", "Paid extras");
    await payments(b, w, { live: false }, "2-admin-payments-paid-extras-payments-off", "Paid extras");
    await payments(b, w, { zella_location_requests: "error" }, "2-admin-payments-paid-extras-error", "Paid extras");
    // CRM states
    await crm(b, w, { extras: "failed" }, "3-crm-payment-failed", "plan", async (p) => {
      const box = await p.getByRole("link", { name: "Finish with your bank" }).boundingBox();
      check(`payment failed ${w}: the bank action is on screen, not in a sideways scroll`, Boolean(box) && box.x >= 0 && box.x + box.width <= w, JSON.stringify(box));
    });
    await crm(b, w, { extras: "off" }, "3-crm-payments-off");
    await crm(b, w, { extras: "empty", zella_owner_invoices: [] }, "3-crm-empty");
    await crm(b, w, { zella_owner_extra_lines: "hang", zella_owner_invoices: "hang" }, "3-crm-loading");
    await crm(b, w, { zella_owner_extra_lines: "error", zella_owner_invoices: "error" }, "3-crm-error");
    await crm(b, w, { write: refuse("PREVIEW_EXPIRED") }, "3-crm-confirm-refused", "plan", async (p) => {
      await p.getByRole("button", { name: /^Confirm \$/ }).click(); await p.waitForTimeout(1200);
      const t = await p.evaluate(() => document.body.innerText);
      check(`confirm refused ${w}: says why and nothing changed`, /The amount expired\. Get a new amount, then confirm\. Nothing changed\./.test(t));
    });
    await crm(b, w, { write: { line_id: id(1), status: "confirmed", changed: true } }, "3-crm-confirmed-stale", "plan", async (p) => {
      S.zella_owner_extra_lines = "error";   // the refresh after the confirm fails: the last data stays, marked out of date
      await p.getByRole("button", { name: /^Confirm \$/ }).click(); await p.waitForTimeout(1500);
      const t = await p.evaluate(() => document.body.innerText);
      check(`confirmed ${w}: success only after the server answered`, /Confirmed\. We'll add it when the payment goes through\./.test(t));
      check(`stale ${w}: out of date is said`, /may be out of date/.test(t));
    });
    await crm(b, w, {}, "3-crm-dont-add-dialog", "plan", async (p) => {
      await p.getByRole("button", { name: "Don't add it" }).first().click(); await p.waitForTimeout(600);
      check(`don't add ${w}: CRM's own dialog, not the admin pop-up`, (await p.locator(".zs-dialog").count()) === 1 && (await p.locator(".zp").count()) === 0);
    });
  }
  await b.close();
  fs.writeFileSync(`${OUT}/../checks-${WHICH}.txt`, out.join("\n") + "\n");
  console.log(out.join("\n")); console.log(`${out.filter((l) => l.startsWith("FAIL")).length} failed of ${out.length}; ${shots.length} screenshots`);
})();
