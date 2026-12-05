// The redesigned business Billing tab (owner decision MA5, branch claude/billing-screens): browser checks and
// screenshots of every state at 1440 and 375 px, scale 2. Test only. Sign in goes to the local Supabase stand-in
// (localhost:54321, isolated test database); every billing read is answered inside the browser from made up test data
// (555 numbers, example.com), and every change is refused in the browser, so nothing is written anywhere.
//   node tests/browser/billing-tab.cjs <after|before> <outDir>   (after app on 5193, before app on 5194)
const { chromium } = require("/opt/node22/lib/node_modules/playwright");
const fs = require("fs");
const WHICH = process.argv[2] ?? "after";
const APP = WHICH === "before" ? "http://localhost:5194" : "http://localhost:5193";
const BACKEND = "http://localhost:54321";
const OUT = process.argv[3]; fs.mkdirSync(OUT, { recursive: true });
const BIZ = "b0000000-0000-0000-0000-000000000001";
const out = []; const check = (n, ok, x = "") => out.push(`${ok ? "PASS" : "FAIL"} ${n}${x ? ": " + x : ""}`);
const NOW = Date.parse("2026-12-02T15:12:00Z");
const at = (min) => new Date(NOW + min * 60000).toISOString();
const id = (n) => `c0000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

const breq = (n, o) => ({ kind: "extra_location", request_id: id(200 + n), line_id: null, what: "Extra location: Riverside", state: "requested", reason_code: null, price_minor: 3900,
  requested_as: "platform_admin", requested_at: at(-n * 300), can_decide: true, ...o });
const STANDING = {
  payment_failed: { word: "payment_failed", status: "past_due", days_unpaid: 1, unpaid_since: at(-1500), pauses_on: at(4 * 1440 - 1500), read_only_built: false },
  paid_up: { word: "paid_up", status: "active", read_only_built: false },
  paused: { word: "paused", status: "paused_nonpayment", days_unpaid: 6, unpaid_since: at(-6 * 1440), paused_since: at(-1440), read_only_built: false },
  suspended: { word: "suspended", status: "active", suspended_reason: "payment_dispute", suspended_on: at(-6 * 1440), dispute_open: true, in_dispute_minor: 50310, read_only_built: false },
  read_only: { word: "read_only", status: "past_due", days_unpaid: 3, unpaid_since: at(-3 * 1440), read_only_on: at(-60), pauses_on: at(2 * 1440), read_only_built: true },
  no_subscription: { word: "no_subscription", status: null, read_only_built: false },
};
const bill = (approver, o = {}) => ({ business_id: BIZ, currency: "USD", payments_live: S.live ?? true,
  standing: STANDING[S.word ?? "payment_failed"], owed_minor: (S.word ?? "payment_failed") === "paid_up" ? 0 : 51810,
  plan: { tier: "nova", version: 3, interval: "monthly", price_minor: 49900, discount_percent_bp: 1000, discount_minor: 4990, price_after_discount_minor: 44910, minutes: 600, texts: 800, emails: 2500 },
  stripe_price: { stripe_minor: 44910, expected_minor: 44910, match: true },
  lines: [{ line_id: id(306), kind: "extra_location", what: "Extra location: Bayview", price_minor: 3900, since: at(-12 * 1440), ends_at: null },
    { line_id: id(307), kind: "extra_phone_number", what: "Extra number for Main", price_minor: 1500, since: at(-12 * 1440), ends_at: "2027-01-01T05:00:00Z" }],
  monthly_total_minor: 50310, card: { has_card: true, brand: "Visa", words: "Visa ending 4242" },
  extras_open: { total: 4, limit: 20, offset: 0, items: [
    breq(1, { can_decide: approver }),
    breq(2, { kind: "extra_phone_number", line_id: id(302), request_id: null, what: "Extra number for Bayview", price_minor: 1500, requested_as: "business_owner", can_decide: approver }),
    breq(3, { line_id: id(303), what: "Extra location: Southside", state: "waiting_for_confirm", amount_today_minor: 3774, pay_by: at(6 * 1440), can_decide: false }),
    breq(5, { line_id: id(305), what: "Extra location: Northside", state: "failed", reason_code: "PAYMENT_FAILED", pay_by: at(4 * 1440), can_decide: false })] },
  extras_closed: { total: 6, limit: 20, offset: 0, items: [
    breq(6, { line_id: id(306), what: "Extra location: Bayview", state: "added", can_decide: false }),
    breq(7, { kind: "extra_phone_number", line_id: id(307), what: "Extra number for Main", state: "added", price_minor: 1500, ends_at: "2027-01-01T05:00:00Z", can_decide: false }),
    breq(8, { line_id: id(308), what: "Extra location: Lakeside", state: "expired", reason_code: "NOT_PAID", can_decide: false }),
    breq(9, { what: "Extra location: Westside", state: "declined", can_decide: false })] }, ...o });
const overview = (on) => ({
  plan: { tier: "nova", version: 3, billing_interval: "monthly", price_cents: 49900, minutes: 600, texts: 800, emails: 2500 },
  subscription: on ? { status: "active" } : null,
  period: on ? { from: "2026-12-01T05:00:00Z", to: "2027-01-01T05:00:00Z", days_left: 29, trial: false } : null,
  usage: {},
  balances: on ? [
    { resource: "minutes", kind: "rollover", granted: 38, used: 38, remaining: 0 },
    { resource: "minutes", kind: "plan", granted: 600, used: 14, remaining: 586 },
    { resource: "minutes", kind: "pack", pack: "minutes_250", granted: 250, used: 70, remaining: 180, expires_at: "2027-01-18T05:00:00Z" },
    { resource: "texts", kind: "plan", granted: 800, used: 41, remaining: 759 },
    { resource: "texts", kind: "buffer", granted: 40, used: 0, remaining: 40 },
    { resource: "emails", kind: "plan", granted: 2500, used: 212, remaining: 2288 }] : [],
  auto_reload: [{ resource: "minutes", enabled: true, threshold: 50, pack: "minutes_250", monthly_cap_cents: 30000 }],
  packs: [{ code: "minutes_250", resource: "minutes", quantity: 250, price_cents: 7000 }],
  packs_bought: on ? [{ pack: "minutes_250", resource: "minutes", quantity: 250, price_minor: 7000, source: "purchase", bought_at: "2026-10-20T14:00:00Z", expires_at: "2027-01-18T05:00:00Z", used: 70, left: 180, live: true },
    { pack: "minutes_100", resource: "minutes", quantity: 100, price_minor: 3000, source: "grant", bought_at: "2026-06-22T14:00:00Z", expires_at: "2026-09-20T04:00:00Z", used: 70, left: 30, live: false }] : [],
  rollover: on ? { carried_in: 38, used: 38, cap: 120 } : null,
  spend: { minutes_over: 0, rate_minor: 40, spent_above_plan_minor: 0, spend_cap_minor: 30000, cap_left_minor: 30000 },
});
const nextBill = () => (S.live === false ? { preview: "none", reason: "payments_off" } : S.word === "no_subscription" ? { preview: "none", reason: "no_subscription" }
  : { preview: "ready", fetched_at: at(0), stale: false, total_minor: 48810, period_start: "2027-01-01T05:00:00Z", period_end: "2027-02-01T05:00:00Z", lines: [] });
const DOCS = (n) => [{ kind: "stripe_pdf", url: "https://pay.stripe.com/invoice/test_only/pdf" }, { kind: "stripe_page", url: "https://invoice.stripe.com/i/test_only" },
  ...(n === 2 ? [{ kind: "plan_change", document_id: id(601), ref: "PC 2026 0001" }] : [])];
const inv = (n, o) => ({ kind: "invoice", id: id(400 + n), business_id: BIZ, business_name: "Glow Studio", number: `ZV-2026-04${n}`, state: "paid", billing_reason: "subscription_cycle",
  total_minor: 50310, amount_paid_minor: 50310, lines: [], documents: DOCS(n), at: at(-n * 30 * 1440), ...o });
const payments = (failedBill) => [
  ...(failedBill ? [inv(1, { number: "ZV-2026-0501", state: "payment_failed", total_minor: 51810, amount_paid_minor: 0, at: at(-1500) })] : []),
  inv(2, { number: "ZV-2026-0488", billing_reason: "subscription_update", total_minor: 550, amount_paid_minor: 550, at: at(-12 * 1440) }),
  { kind: "extra_line", id: id(450), business_id: BIZ, what: "Extra location: Southside", state: "waiting_for_payment", total_minor: 3774, monthly_minor: 3900, at: at(-60) },
  inv(3, { number: "ZV-2026-0462" }), inv(4, { number: "ZV-2026-0420" }), inv(5, { number: "ZV-2026-0399" }),
  { kind: "extra_line", id: id(451), business_id: BIZ, what: "Extra location: Lakeside", state: "expired_nothing_added", total_minor: 2210, monthly_minor: 3900, at: at(-6 * 1440) }];
const disputes = () => (S.word === "suspended" ? [{ id: id(700), business_id: BIZ, amount_minor: 50310, outcome: "open", respond_by: at(7 * 1440), respond_by_text: "Dec 9, 2026 at 10:12 AM, Chicago time", days_left: 7, created_at: at(-6 * 1440) }] : []);
const timeline = { total: 12, limit: 6, offset: 0, items: [
  { source: "audit", what: "billing.extra_line_approved", by: "Partner", at: at(-60) },
  { source: "audit", what: "billing.card_reminder_queued", by: "Billing Admin", at: at(-1500) },
  { source: "stripe", what: "invoice.payment_failed", outcome: "processed", by: "Stripe", at: at(-1500) },
  { source: "stripe", what: "invoice.paid", outcome: "processed", by: "Stripe", at: at(-12 * 1440) },
  { source: "audit", what: "billing.pack_granted", by: "Billing Admin", at: at(-40 * 1440) },
  { source: "stripe", what: "customer.subscription.updated", outcome: "processed", by: "Stripe", at: at(-41 * 1440) }] };
const costs = { business_id: BIZ, currency: "USD", costs_complete: true, missing_costs: [], periods: [
  { from: "2026-11-01T05:00:00Z", to: "2026-12-01T05:00:00Z", minutes: 512, texts: 600, emails: 1800, paid_minor: 50860, cost_minor: 9620, margin_minor: 41240, margin_percent: 81.1 }] };

let S = {};
const refuse = (code) => ({ __status: 400, body: { code: "P0001", message: code, details: null, hint: null } });
const ERR = { __status: 500, body: { code: "XX000", message: "Test outage from the server", details: null, hint: null } };
function rpcAnswer(name, args) {
  const k = S[name];
  if (k === "hang") return "hang";
  if (k === "error") return ERR;
  if (k !== undefined) return k;
  switch (name) {
    case "zella_billing_overview": return overview(S.word !== "no_subscription");
    case "zella_admin_business_billing": return bill(S.approver !== false, S.bill ?? {});
    case "zella_payments_live": return S.live ?? true;
    case "zella_admin_billing_next_bill": return nextBill();
    case "zella_admin_disputes": return disputes();
    case "zella_admin_billing_timeline": return S.word === "no_subscription" ? { total: 0, limit: 6, offset: 0, items: [] } : timeline;
    case "zella_owner_billing_costs": return S.approver === false ? refuse("NOT_ALLOWED") : costs;
    case "zella_admin_card_reminder": return { queued: false, email: "B2", last_queued_at: at(-60), last_queued_text: "Dec 2, 2026 at 8:12 AM, Chicago time", next_allowed_on: "2026-12-03" };
    case "zella_admin_document_link": return { document_id: id(601), ref: "PC 2026 0001", url: "https://example.com/documents?d=test&t=test_only", expires_in_days: 7, link_ready: true };
    case "zella_admin_billing_payments": {
      const all = (S.payments ?? payments(S.failedBill ?? (S.word ?? "payment_failed") !== "paid_up")).filter((x) => !args.p_state || x.state === args.p_state);
      const off = args.p_offset ?? 0, lim = args.p_limit ?? 50;
      return { total: all.length, limit: lim, offset: off, items: all.slice(off, off + lim), owed_minor: (S.word ?? "payment_failed") === "paid_up" ? 0 : 51810, in_dispute_minor: S.word === "suspended" ? 50310 : 0 };
    }
    case "zella_location_request_decide": case "zella_extra_line_decide": return refuse("OWN_REQUEST");
    default: return undefined;
  }
}

async function open(b, w) {
  const ctx = await b.newContext({ viewport: { width: w, height: w < 500 ? 812 : 900 }, deviceScaleFactor: 2, isMobile: w < 500, hasTouch: w < 500, reducedMotion: "reduce", timezoneId: "America/Chicago" });
  await ctx.route((u) => ["http:", "https:"].includes(u.protocol), async (r) => {
    const rq = r.request(), u = new URL(rq.url());
    if (u.hostname !== "zlocal.supabase.co") return ["localhost", "127.0.0.1", "fonts.googleapis.com", "fonts.gstatic.com"].includes(u.hostname) ? r.continue() : r.fulfill({ status: 200, body: "" });
    let args = {}; try { args = JSON.parse(rq.postData() ?? "{}") ?? {}; } catch { /* none */ }
    const rpc = (u.pathname.match(/\/rest\/v1\/rpc\/([a-z_0-9]+)/) ?? [])[1];
    if (rpc) {
      const a = rpcAnswer(rpc, args);
      if (a === "hang") return;
      if (a !== undefined) return r.fulfill({ status: a?.__status ?? 200, contentType: "application/json", headers: { "access-control-allow-origin": "*" }, body: JSON.stringify(a?.__status ? a.body : a) });
    }
    const t = new URL(BACKEND); t.pathname = u.pathname; t.search = u.search;
    try {
      const res = await fetch(t.href, { method: rq.method(), headers: rq.headers(), body: ["GET", "HEAD"].includes(rq.method()) ? undefined : rq.postDataBuffer() });
      let body = Buffer.from(await res.arrayBuffer());
      // a read only billing admin: the same person without billing.manage (the server would refuse a change anyway)
      if (S.readOnly && u.pathname.endsWith("/owner-provision-business") && args.action === "me_admin") {
        try { const j = JSON.parse(body.toString()); const strip = (o) => { if (o && Array.isArray(o.permissions)) o.permissions = o.permissions.filter((p) => p !== "billing.manage"); };
          strip(j); strip(j.me); strip(j.data); body = Buffer.from(JSON.stringify(j)); } catch { /* not json */ }
      }
      await r.fulfill({ status: res.status, headers: Object.fromEntries(res.headers.entries()), body });
    } catch { await r.abort(); }
  });
  const p = await ctx.newPage(); p.setDefaultTimeout(15000);
  p.errors = []; p.on("pageerror", (e) => p.errors.push(e.message));
  await p.goto(APP + "/"); await p.fill('input[type="email"]', "admin@zella.test");
  if (!(await p.$('input[type="password"]'))) await p.click('button[type="submit"]');
  await p.fill('input[type="password"]', "Test-pass-1"); await p.click('button[type="submit"]'); await p.waitForTimeout(2500);
  return { ctx, p };
}

const shots = [];
async function state(b, w, scen, name, after = null, { full = true } = {}) {
  S = scen; const { ctx, p } = await open(b, w);
  await p.goto(`${APP}/businesses/${BIZ}/billing`); await p.waitForTimeout(2600);
  if (after) await after(p);
  await p.waitForTimeout(400);
  const file = `${OUT}/5-billing-tab-${name}-${w}.png`;
  await p.screenshot({ path: file, fullPage: full }); shots.push(file);
  const txt = await p.evaluate(() => document.querySelector(".bt")?.innerText ?? document.body.innerText);
  const sw = await p.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  check(`${name} ${w}: no sideways page scroll`, sw <= 0, `${sw}px`);
  check(`${name} ${w}: no page errors`, p.errors.length === 0, p.errors.slice(0, 2).join(" | "));
  if (WHICH === "after") {
    check(`${name} ${w}: brand in full`, !/\bZella\b(?![  ]Voice)/.test(txt));
    check(`${name} ${w}: no internal codes or server text`, !/\b[A-Z]{3,}_[A-Z_]{3,}\b|\bzella_[a-z_]+|Test outage/.test(txt), (txt.match(/\b[A-Z]{3,}_[A-Z_]{3,}\b|\bzella_[a-z_]+|Test outage/) ?? [""])[0]);
    check(`${name} ${w}: the setup stepper is not on the Billing tab (AA37)`, (await p.locator(".sp-journey").count()) === 0);
  }
  await ctx.close(); return txt;
}

process.on("unhandledRejection", (e) => { console.log(out.slice(-4).join("\n")); console.log("STOPPED:", String(e).slice(0, 1500)); process.exit(1); });
(async () => {
  const b = await chromium.launch();
  for (const w of [1440, 375]) {
    if (WHICH === "before") { await state(b, w, { failedBill: true, status: "past_due" }, "before"); continue; }
    const t1 = await state(b, w, { word: "payment_failed" }, "payment-failed");
    check(`payment failed ${w}: the word, its dates, owed, the declined bill, the card and the decisions`, /Payment failed/.test(t1) && /Bill ZV-2026-0501 declined: \$518\.10/.test(t1)
      && /Visa ending 4242/.test(t1) && !/Expir(es|ed|y)/.test(t1.replace(/Pack[^\n]*/g, "")) && /Extra location: Riverside: \$39\.00 a month/.test(t1) && /\$488\.10/.test(t1) && !/Not built yet/.test(t1));
    const t2 = await state(b, w, { word: "paid_up" }, "paid-up");
    // on a phone the bill is a closed section, so its lines are checked at 1440 (MA5)
    check(`paid up ${w}: the word and the server's amounts`, /Paid up/.test(t2) && /\$449\.10/.test(t2) && (w < 500 || (/\$503\.10/.test(t2) && /Discount, 10%/.test(t2))));
    const t3 = await state(b, w, { word: "paused" }, "paused");
    check(`paused ${w}: the word and since when`, /Paused/.test(t3) && /Answering has been paused since/.test(t3));
    const t3b = await state(b, w, { word: "suspended" }, "suspended");
    check(`suspended ${w}: its own word with the reason and date, and the dispute in Needs attention`, /Suspended/.test(t3b) && /Suspended by Zella Voice on Nov 26, 2026 because of a payment dispute/.test(t3b)
      && /Dispute: \$503\.10/.test(t3b) && !/\bPaused\b/.test(t3b.split("Needs attention")[0]));
    const t3c = await state(b, w, { word: "read_only" }, "read-only-stage");
    check(`read only ${w}: shown only because the server returned it`, /Read only/.test(t3c));
    const t4 = await state(b, w, { live: false }, "payments-off");
    check(`payments off ${w}: a quiet strip, Approve as dry run, no preview`, /Nothing is charged yet: payments are off\./.test(t4) && /Approve as dry run/.test(t4) && /Payments are off, so Stripe isn't asked\./.test(t4));
    const t5 = await state(b, w, { word: "no_subscription", bill: { plan: null, lines: [], monthly_total_minor: null, owed_minor: 0, card: { has_card: false, words: "No card on file" }, extras_open: { total: 0, items: [] }, extras_closed: { total: 0, items: [] } }, payments: [] }, "new-business");
    check(`new business ${w}: says billing hasn't started`, /New business/.test(t5) && /Usage starts when the business goes live/.test(t5));
    await state(b, w, { zella_billing_overview: "hang", zella_admin_business_billing: "hang", zella_admin_billing_payments: "hang", zella_admin_billing_timeline: "hang", zella_admin_disputes: "hang", zella_admin_billing_next_bill: "hang", zella_owner_billing_costs: "hang" }, "loading", null, { full: false });
    const t7 = await state(b, w, { zella_billing_overview: "error", zella_admin_business_billing: "error", zella_admin_billing_payments: "error", zella_admin_billing_timeline: "error", zella_admin_disputes: "error", zella_admin_billing_next_bill: "error", zella_owner_billing_costs: "error" }, "error");
    check(`error ${w}: each part says nothing changed, with Try again`, (t7.match(/This part didn't load\. Nothing changed\./g) ?? []).length >= 4);
    const t8 = await state(b, w, { readOnly: true }, "read-only-admin");
    check(`read only admin ${w}: no Grant a pack, Change plan or card reminder`, !/Grant a pack|Change plan|Send card reminder/.test(t8));
    const t9 = await state(b, w, { approver: false }, "not-approver");
    check(`not approver ${w}: no Approve, says who decides, no owner-only box`, !/\bApprove\b/.test(t9.replace(/Approved/g, "")) && /Only a Zella Voice owner decides this\./.test(t9) && !/Zella Voice owners only: cost and margin/.test(t9), [/\bApprove\b/.test(t9.replace(/Approved/g, "")), /Only a Zella Voice owner decides this\./.test(t9), /Zella Voice owners only/.test(t9)].join(",") + " " + (t9.match(/.{0,60}\bApprove\b.{0,40}/s) ?? [""])[0].replace(/\n/g, " | "));
    await state(b, w, {}, "approve-popup", async (p) => {
      await p.locator(".bt-nrow.decide").getByRole("button", { name: "Approve", exact: true }).first().click(); await p.waitForTimeout(700);
      check(`approve ${w}: the shared pop-up opens`, (await p.locator(".zp").count()) === 1);
      await p.locator(".zp textarea, .zp input").first().fill("Lease checked, second shop"); await p.locator(".zp button[type=submit]").click(); await p.waitForTimeout(1200);
      const t = await p.evaluate(() => document.querySelector(".zp")?.innerText ?? "");
      check(`approve ${w}: a refusal says why and that nothing changed`, /other approver decides\. Nothing changed\./.test(t));
    }, { full: false });
    await state(b, w, {}, "card-reminder", async (p) => {
      await p.getByRole("button", { name: "Queue card reminder" }).click(); await p.waitForTimeout(600);
      await p.locator(".zp button[type=submit]").click(); await p.waitForTimeout(1200);
      const t = await p.evaluate(() => document.querySelector(".bt")?.innerText ?? "");
      check(`card reminder ${w}: the once a day refusal in words`, /Not queued: one was already queued today, Dec 2, 2026 at 8:12 AM, Chicago time\. At most one a day\./.test(t));
    });
    await state(b, w, {}, "document-link", async (p) => {
      const sec = p.locator(".bt details.bt-sect summary").filter({ hasText: "Invoices and payments" });
      if (await sec.count()) { await sec.click(); await p.waitForTimeout(400); }
      await p.getByRole("button", { name: "Confirmation" }).first().click(); await p.waitForTimeout(600);
      await p.locator(".zp textarea, .zp input").first().fill("Owner asked for a copy"); await p.locator(".zp button[type=submit]").click(); await p.waitForTimeout(1200);
      check(`document ${w}: a fresh link appears on the row`, (await p.locator('.bt a[href^="https://example.com/documents"]').count()) === 1);
    }, { full: false });
    if (w === 375) {
      await state(b, w, {}, "phone-sections", async (p) => {
        const n = await p.locator(".bt details.bt-sect").count();
        const openN = await p.locator(".bt details.bt-sect[open]").count();
        check("phone: everything below Needs attention is collapsible and starts closed (MA5)", n >= 6 && openN === 0, `${n} sections, ${openN} open`);
        await p.locator(".bt details.bt-sect summary").filter({ hasText: "Monthly bill" }).click(); await p.waitForTimeout(400);
        check("phone: a section opens", (await p.locator(".bt details.bt-sect[open]").count()) === 1);
      });
    }
  }
  if (WHICH === "after") {
    // the extras rows: the text keeps the flexible column; the chip sits beside it or wraps under it, never squeezes it
    for (const w of [1440, 1280, 375]) {
      S = {}; const { ctx, p } = await open(b, w);
      await p.goto(`${APP}/businesses/${BIZ}/billing`); await p.waitForTimeout(2600);
      const sec = p.locator(".bt details.bt-sect summary").filter({ hasText: "Extra locations and numbers" });
      if (await sec.count()) { await sec.click(); await p.waitForTimeout(400); }
      const rows = await p.evaluate(() => [...document.querySelectorAll(".bt .bt-xrow")].map((r) => {
        const t = r.querySelector("b").getBoundingClientRect(), row = r.getBoundingClientRect(), tag = r.querySelector(".bt-tag").getBoundingClientRect();
        return { text: t.width / row.width, overlap: !(tag.top >= t.bottom - 1 || tag.left >= t.right - 1) };
      }));
      check(`extras ${w}: every row's text has at least half the row and the chip never covers it`, rows.length >= 6 && rows.every((r) => r.text >= 0.5 && !r.overlap),
        rows.map((r) => r.text.toFixed(2)).join(" "));
      const el = p.locator(".bt .bt-sect").filter({ hasText: "Extra locations and numbers" }).first();
      const file = `${OUT}/5-billing-tab-extras-${w}.png`; await el.screenshot({ path: file }); shots.push(file);
      await ctx.close();
    }
  }
  await b.close();
  fs.writeFileSync(`${OUT}/checks-billing-tab-${WHICH}.txt`, out.join("\n") + "\n");
  if (out.some((l) => l.startsWith("FAIL"))) process.exitCode = 1;   // a failed check fails the run
  console.log(out.filter((l) => l.startsWith("FAIL")).join("\n")); console.log(`${out.filter((l) => l.startsWith("FAIL")).length} failed of ${out.length}; ${shots.length} screenshots`);
})();
