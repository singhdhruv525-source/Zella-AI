// The Plan and pricing step (owner-approved design v2, owner decisions of 4 Dec 2026): the pure rules behind the
// screen. Every price comes from the server's read (zella_admin_plan_get options); these only shape it into words and
// work out the totals the owner pays, in integer cents (DB-11, BIL-7). The server decides (NN-6).
//   cd web && node --test tests/planStep.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  readPlanInfo, cardView, summaryView, compareRows, eligibilityView, minimumText, refusalView, saveResultView,
  readySavePayload, customSavePayload, customFormFrom, customFormErrors, customStatusView, primaryAction, marginView,
  discountForSummary, priceListChanged, languagesText, phoneBarView, trialView, saveAcknowledgements, belowMinimum, discountSaveWords,
} from "../src/plan/planModel.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const tier = (code, m, y, setup, extra = {}) => ({ tier: code, name: code[0].toUpperCase() + code.slice(1),
  monthly: { price_cents: m, setup_fee_cents: setup, minutes: 600, texts: 800, emails: 2500, team_seats: 5, phone_numbers: 1, locations: 1, overage_cents_per_minute: 40, ...extra },
  yearly: { price_cents: y, setup_fee_cents: setup, minutes: 600, texts: 800, emails: 2500, team_seats: 5, phone_numbers: 1, locations: 1, overage_cents_per_minute: 40, ...extra },
});
const OPTIONS = {
  catalog_version: "v11", currency: "USD",
  plans: [tier("core", 23900, 239000, 19900, { minutes: 200, texts: 400, emails: 1000, team_seats: 2 }), tier("nova", 49900, 499000, 34900),
    tier("apex", 109900, 1099000, 79900, { team_seats: 1000, locations: 3, phone_numbers: 3, minutes: 1750 })],
  custom: { needs_approval: true, from: { monthly_price_cents: 249900, yearly_price_cents: 2499000, setup_fee_cents: 199900 },
    defaults: { minutes: 3000, texts: 2000, emails: 8000, team_seats: 1000, locations: 4, phone_numbers: 4 },
    eligibility: { min_users: 10, min_locations: 4, min_minutes: 3000, rule: "(min_users and min_locations) or min_minutes" } },
};
const RAW = { can_edit: true, costs_visible: true, can_approve: true, can_set_trial: true, stripe_managed: false, read_only_reason: null, settings: { trial_days: 5, target_margin_percent: 60 },
  plan: null, pending_request: null, custom_request: null, versions: [], options: OPTIONS };

test("the server read is adapted once: read only reasons, trial rights and a price list that must be whole", () => {
  const i = readPlanInfo(RAW);
  assert.equal(i.readOnlyReason, null);
  assert.equal(i.canTrial, true);
  assert.equal(i.options.catalogVersion, "v11");
  assert.equal(readPlanInfo({ ...RAW, read_only_reason: "no_permission", can_edit: false }).readOnlyReason, "no_permission");
  assert.equal(readPlanInfo({ ...RAW, read_only_reason: "stripe_managed", stripe_managed: true }).readOnlyReason, "stripe_managed");
  // an older read without the new fields fails closed (SEC-9): never editable by guess
  const old = readPlanInfo({ can_edit: true, costs_visible: false, plan: null, versions: [] });
  assert.equal(old.readOnlyReason, "unverified");
  assert.equal(old.options, null);
  assert.equal(readPlanInfo({ ...RAW, can_edit: false, read_only_reason: undefined, stripe_managed: false }).readOnlyReason, "no_permission");
  // only the owner or the partner may give a trial: the server's can_set_trial, nothing else
  assert.equal(readPlanInfo({ ...RAW, can_set_trial: false }).canTrial, false);
  assert.equal(readPlanInfo({ ...RAW, can_set_trial: undefined }).canTrial, false);
  // a price list missing a price is a price list that didn't load, never a $0 plan
  const broken = structuredClone(OPTIONS); delete broken.plans[1].yearly.price_cents;
  assert.equal(readPlanInfo({ ...RAW, options: broken }).options, null);
  const unpriced = structuredClone(OPTIONS); unpriced.plans[0].monthly = null;
  assert.equal(readPlanInfo({ ...RAW, options: unpriced }).options, null);
  // no current price list: the server answers an empty list
  assert.equal(readPlanInfo({ ...RAW, options: { catalog_version: null, currency: "USD", plans: [], custom: null } }).options, null);
  assert.equal(readPlanInfo(RAW).options.plans.apex.monthly.price_cents, 109900);
  assert.deepEqual(readPlanInfo({ denied: true }), { denied: true });
});

test("a ready plan card reads the price list: whole dollars, a missing limit shows nothing (never 0), no limit on users", () => {
  const o = readPlanInfo(RAW).options;
  const nova = cardView(o, "nova", "monthly");
  assert.equal(nova.price, "$499");
  assert.equal(nova.per, "a month");
  assert.equal(nova.setup, "$349 setup fee, once");
  assert.deepEqual(nova.limits.map((l) => l.map(([, t]) => t).join("")),
    ["600 AI minutes a month", "800 texts, 2,500 emails", "5 users", "1 location, 1 number"]);
  const apexY = cardView(o, "apex", "yearly");
  assert.equal(apexY.price, "$10,990");
  assert.equal(apexY.per, "a year");
  assert.ok(apexY.limits.some((l) => l.map(([, t]) => t).join("") === "No limit on users"));
  assert.ok(apexY.limits.some((l) => l.map(([, t]) => t).join("") === "3 locations, 3 numbers"));
  const coreCrm = cardView({ ...o, plans: { ...o.plans, core: { monthly: { ...o.plans.core.monthly, crm_contacts: 1000, texts: undefined } } } }, "core", "monthly");
  assert.ok(coreCrm.limits.some((l) => l.map(([, t]) => t).join("") === "1,000 CRM contacts"));
  assert.ok(coreCrm.limits.some((l) => l.map(([, t]) => t).join("") === "1,000 emails"));
  assert.ok(!coreCrm.limits.flat().some(([, t]) => /\b0 texts/.test(t)));
});

test("summary amounts in cents: setup fee plus the first month, or the first year; trial lines; tax under every total", () => {
  const o = readPlanInfo(RAW).options;
  const base = { options: o, tier: "nova", interval: "monthly", trial: false, trialDays: 5, today: "2026-12-04", languages: ["en"], discount: null };
  const s = summaryView(base);
  assert.equal(s.title, "Nova, billed monthly");
  assert.equal(s.amounts.planFee, 49900);
  assert.equal(s.amounts.first, 84800);
  assert.deepEqual(s.rows.map((r) => [r.label, r.value]), [["Plan fee", "$499.00 a month"], ["Setup fee, once", "$349.00"], ["English", "Included"]]);
  assert.equal(s.total.label, "Due when the owner finishes setup");
  assert.equal(s.total.amount, "$848.00");
  assert.deepEqual(s.total.lines, ["The setup fee plus the first month. Then $499.00 a month."]);
  assert.equal(s.total.tax, "Plus sales tax where it applies.");

  const t = summaryView({ ...base, interval: "yearly", trial: true, languages: ["en", "es"] });
  assert.equal(t.amounts.first, 499000 + 34900);
  assert.equal(t.total.label, "Due today");
  assert.equal(t.total.amount, "$0.00");
  assert.deepEqual(t.total.lines, ["Charged on Dec 9, 2026, when the trial ends: $5,339.00", "That is the setup fee plus the first year. Then $4,990.00 a year."]);
  assert.ok(t.rows.some((r) => r.label === "Billed once a year"));
  assert.ok(t.rows.some((r) => r.label === "English and Spanish" && r.value === "Included"));
  assert.equal(t.total.tax, "Plus sales tax where it applies.");

  // the server's discount, only when it is for exactly this plan
  const d = summaryView({ ...base, discount: { bp: 1000, minor: 4990, matches: true } });
  assert.equal(d.amounts.after, 44910);
  assert.equal(d.amounts.first, 44910 + 34900);
  assert.ok(d.rows.some((r) => r.label === "Discount 10%" && r.value === "−$49.90"));
  const pending = summaryView({ ...base, discount: { bp: 1000, matches: false } });
  assert.equal(pending.amounts.first, 84800);
  assert.ok(pending.rows.some((r) => r.label === "Discount 10%" && /once the plan is saved/.test(r.value)));

  // nothing chosen, or a Custom plan not approved: no amounts at all
  assert.equal(summaryView({ ...base, tier: "" }).nothing.title, "Choose a plan.");
  const c = summaryView({ ...base, tier: "custom", customStatus: "waiting" });
  assert.equal(c.amounts, null);
  assert.equal(c.nothing.title, "Waiting for approval.");
  assert.equal(c.nothing.text, "Nothing is due yet. Amounts show here once the Custom plan is approved.");
  assert.equal(summaryView({ ...base, tier: "custom", customStatus: "declined" }).nothing.title, "Declined. Nothing is due.");
  // an approved Custom plan shows its own saved terms
  const ap = summaryView({ ...base, tier: "custom", customStatus: "approved", customValues: { price_cents: 290000, setup_fee_cents: 199900 } });
  assert.equal(ap.amounts.first, 489900);
  assert.equal(ap.title, "Custom, billed monthly");
});

test("trial: off by default; only the owner or the partner can turn it on; others read why", () => {
  assert.deepEqual(trialView({ canTrial: false, readOnly: false, settings: { trial_days: 5, trial_minutes: 20, trial_texts: 5, trial_emails: 5 } }).locked,
    "Only the Zella Voice owner or the partner can give a free trial.");
  assert.equal(trialView({ canTrial: true, readOnly: false, settings: {} }).locked, "");
  assert.match(trialView({ canTrial: true, readOnly: false, settings: { trial_days: 5, trial_minutes: 20, trial_texts: 5, trial_emails: 5 } }).text,
    /^Turn it on only when the customer asks for one\. 5 days with 20 AI minutes, 5 texts and 5 emails\./);
  // no settings: no invented numbers
  assert.doesNotMatch(trialView({ canTrial: true, readOnly: false, settings: {} }).text, /\d/);
});

test("compare plans: from the server values; a limit the price list doesn't set is blank, never 0; empty rows are left out", () => {
  const o = readPlanInfo({ ...RAW, options: { ...OPTIONS, plans: [tier("core", 23900, 239000, 19900, { concurrent_calls: 2, max_call_minutes: 10 }),
    tier("nova", 49900, 499000, 34900, { concurrent_calls: 5, max_call_minutes: 10 }), OPTIONS.plans[2]] } }).options;
  const c = compareRows(o, "monthly");
  assert.deepEqual(c.cols, ["Core", "Nova", "Apex", "Custom"]);
  const calls = c.rows.find((r) => r.label === "Calls at the same time");
  assert.deepEqual(calls.cells, ["2", "5", "", ""]);
  assert.deepEqual(c.rows.find((r) => r.label === "Longest call").cells, ["10 minutes", "10 minutes", "", ""]);
  // Custom's rate is agreed per business: the price list has none, so its cell is blank
  assert.deepEqual(c.rows.find((r) => r.label === "Extra minute rate").cells, ["$0.40", "$0.40", "$0.40", ""]);
  assert.equal(c.rows.find((r) => r.label === "Custom fields"), undefined);
  assert.ok(!c.rows.some((r) => r.cells.includes("0")));
});

test("the Custom minimum: the card's line and the form's check, from the server's eligibility", () => {
  const e = OPTIONS.custom.eligibility;
  assert.equal(minimumText(e), "For 10 or more users and 4 or more locations, or 3,000 or more minutes a month.");
  assert.equal(minimumText(null), "");
  const below = eligibilityView(e, { team_seats: 8, locations: 3, minutes: 2500 });
  assert.equal(below.below, true);
  assert.equal(below.text, "Below the Custom minimum. Custom is for 10 or more users and 4 or more locations, or 3,000 or more minutes a month. These terms have 8 users, 3 locations and 2,500 minutes.");
  assert.equal(eligibilityView(e, { team_seats: 12, locations: 4, minutes: 100 }).below, false);
  assert.equal(eligibilityView(e, { team_seats: 1, locations: 1, minutes: 3000 }).below, false);
  assert.equal(eligibilityView(e, { team_seats: 1, locations: 1, minutes: NaN }), null);
  assert.equal(eligibilityView(null, { team_seats: 1, locations: 1, minutes: 1 }), null);
});

test("every refusal in plain words, with what to do next; a lost answer never says saved or not saved", () => {
  const r = (message, details = null) => refusalView({ message, code: "P0001", details });
  assert.equal(r("NOT_ALLOWED").text, "Changing a plan needs billing permission. Nothing was saved.");
  assert.match(r("PRICE_LOCKED").text, /come from the price list.*Nothing was saved/);
  assert.match(r("INVALID_PLAN", '["minutes"]').text, /AI minutes.*Nothing was saved/);
  assert.equal(r("INVALID_PLAN", '["catalog"]').kind, "pricechanged");
  assert.match(r("BELOW_FROM_PRICE").text, /below the Custom starting price/);
  const w = r("WARNING_NOT_ACKNOWLEDGED", "minutes_high");
  assert.equal(w.kind, "warning");
  assert.equal(w.code, "minutes_high");
  assert.equal(r("PENDING_REQUEST_EXISTS", "r9").kind, "replace");
  assert.match(r("STRIPE_PLAN_MANAGED").text, /pays through Stripe/);
  assert.match(r("IDEMPOTENCY_CONFLICT").text, /Reload/);
  assert.match(r("TIER_RETIRED").text, /no longer offered/);
  assert.equal(r("MFA_REQUIRED").kind, "mfa");
  assert.match(r("BAD_IDEMPOTENCY_KEY").text, /Nothing was saved/);
  assert.equal(r("TRIAL_OWNER_ONLY").text, "Only the Zella Voice owner or the partner can give a free trial. Nothing was saved. Turn the free trial off, or ask one of them to save it.");
  assert.equal(r("CUSTOM_REASON_REQUIRED").kind, "reason");
  assert.match(r("NOT_FOUND").text, /Nothing was saved/);
  assert.match(r("BAD_BILLING_RULES").text, /billing rules.*Nothing was saved/);
  assert.match(r("CUSTOM_REASON_REQUIRED").text, /Why Custom below the minimum/);
  // the connection failed or the server broke: the save may or may not have happened
  for (const lost of [refusalView({ message: "TypeError: Failed to fetch", code: "" }), refusalView({ message: "boom" }, 503), refusalView(null)]) {
    assert.equal(lost.kind, "lost");
    assert.equal(lost.text, "We couldn't confirm the save. Reload to see what was saved.");
  }
  // a refusal the page doesn't know still says nothing was saved
  assert.match(refusalView({ message: "SOMETHING_NEW", code: "P0001" }).text, /Nothing was saved/);
});

test("save results: saved, duplicate and pending_approval each say what happened; anything else is unconfirmed", () => {
  assert.deepEqual(saveResultView({ result: "saved", version: 3 }), { state: "saved", text: "Plan saved as version 3." });
  assert.deepEqual(saveResultView({ result: "duplicate", version: 3 }), { state: "saved", text: "Version 3 was already saved." });
  const p = saveResultView({ result: "pending_approval", request_id: "r1", status: "pending" });
  assert.equal(p.state, "pending");
  assert.match(p.text, /Sent for approval\. Nothing takes effect until the Zella Voice owner or the partner approves it\./);
  assert.equal(saveResultView({ result: "duplicate", request_id: "r1", status: "pending" }).state, "pending");
  assert.equal(saveResultView({ result: "duplicate", request_id: "r1", status: "approved" }).state, "saved");
  assert.equal(saveResultView({}).state, "unknown");
  assert.equal(saveResultView({}).text, "We couldn't confirm the save. Reload to see what was saved.");
});

test("Core, Nova and Apex send only their choices; the server fills in the prices", () => {
  const p = readySavePayload({ tier: "nova", interval: "yearly", languages: ["es", "en"], trial: false });
  assert.deepEqual(Object.keys(p).sort(), ["billing_interval", "languages", "tier", "trial_enabled"]);
  assert.deepEqual(p.languages, ["en", "es"]);
  assert.equal("price_cents" in p, false);
});

test("the Custom form: typed text to whole cents, no limit is the column's 1,000, the below minimum reason as its acknowledgement", () => {
  const f = customFormFrom(null, OPTIONS.custom.defaults);
  assert.equal(f.minutes, "3000");
  assert.equal(f.price, "");
  assert.equal(f.noLimit, true);
  const filled = { ...f, price: "2,900", setup: "1999", rate: "0.30", users: "8", noLimit: false, locations: "3", numbers: "3", minutes: "2500", below: "A fourth opens soon" };
  assert.deepEqual(customFormErrors(filled), []);
  const v = customSavePayload(filled, { interval: "monthly", languages: ["en"], trial: false });
  assert.deepEqual(Object.keys(v).sort(), ["billing_interval", "emails", "languages", "locations", "minutes", "overage_cents_per_minute", "phone_numbers",
    "price_cents", "setup_fee_cents", "team_seats", "texts", "tier", "trial_enabled"]);
  assert.equal(v.tier, "custom");
  assert.equal(v.price_cents, 290000);
  assert.equal(v.setup_fee_cents, 199900);
  assert.equal(v.overage_cents_per_minute, 30);
  assert.equal(v.team_seats, 8);
  // an empty extra minute rate is "not offered" (null), never 0
  assert.equal(customSavePayload({ ...filled, rate: "" }, { interval: "monthly", languages: ["en"], trial: false }).overage_cents_per_minute, null);
  assert.equal(customSavePayload({ ...filled, noLimit: true }, { interval: "monthly", languages: ["en"], trial: false }).team_seats, 1000);
  assert.deepEqual(customFormErrors({ ...filled, price: "12.345", minutes: "lots" }).sort(), ["minutes", "price"]);
  // the reason goes in the acknowledgements, only when below the minimum, with a confirmed replace
  assert.deepEqual(saveAcknowledgements({ below: true, reason: " A fourth opens soon ", warnings: { minutes_high: "Busy season" } }),
    { custom_below_minimum: "A fourth opens soon", minutes_high: "Busy season" });
  assert.deepEqual(saveAcknowledgements({ below: false, reason: "x", replaceId: "r9" }), { replace_pending_request: "r9" });
  // a saved request reads back into the form exactly
  const back = customFormFrom({ price_cents: 290000, setup_fee_cents: 199900, overage_cents_per_minute: 30, minutes: 2500, texts: 2000, emails: 8000, team_seats: 1000, locations: 3, phone_numbers: 3 }, null, "x");
  assert.equal(back.price, "2900.00");
  assert.equal(back.noLimit, true);
  assert.equal(back.below, "x");
});

test("below the Custom minimum: the server's warning when its answer is current, else the price list's rule", () => {
  const e = OPTIONS.custom.eligibility;
  const v = { team_seats: 8, locations: 3, minutes: 2500 };
  assert.equal(belowMinimum({ check: null, current: false, eligibility: e, values: v }), true);
  assert.equal(belowMinimum({ check: { ok: true, warnings: [] }, current: true, eligibility: e, values: v }), false);
  assert.equal(belowMinimum({ check: { ok: true, warnings: [{ code: "custom_below_minimum" }] }, current: true, eligibility: e, values: { team_seats: 20, locations: 9, minutes: 9000 } }), true);
});

test("the discount save in words: above 0% it waits for approval, never called saved", () => {
  assert.equal(discountSaveWords({ result: "saved", approval: { id: "a1", status: "pending" } }).text,
    "Waiting for approval. The discount applies once the Zella Voice owner or the partner approves it.");
  assert.equal(discountSaveWords({ result: "saved", approval: { id: "a1", status: "pending" } }).waiting, true);
  assert.equal(discountSaveWords({ result: "saved", approval: null }).text, "Discount saved.");
  assert.equal(discountSaveWords({ result: "unchanged" }).text, "That discount was already set.");
  assert.equal(discountSaveWords({}).text, "");
});

test("Custom status bands: not sent, waiting, approved, declined, from the server's request", () => {
  assert.equal(customStatusView({ customRequest: null, pending: null }).status, "draft");
  assert.equal(customStatusView({ customRequest: { id: "r", status: "pending", requested_at: "2026-12-04T15:42:00Z" } }).status, "waiting");
  assert.equal(customStatusView({ customRequest: null, pending: { id: "r", requested_at: "2026-12-04T15:42:00Z" } }).status, "waiting");
  const d = customStatusView({ customRequest: { id: "r", status: "declined", decided_at: "2026-12-04T20:05:00Z", note: "Too low for four sites." } });
  assert.equal(d.status, "declined");
  assert.match(d.text, /Their reason: "Too low for four sites\."/);
  assert.equal(customStatusView({ customRequest: { id: "r", status: "approved", decided_at: "2026-12-04T19:15:00Z" } }).title, "Approved");
  // a withdrawn request leaves a new one to send
  assert.equal(customStatusView({ customRequest: { id: "r", status: "withdrawn" } }).status, "draft");
});

test("one primary action per state, disabled with its reason", () => {
  assert.deepEqual(primaryAction({ phase: "loading" }), { label: "Save plan and continue", phone: "Save and continue", disabled: true, why: "Waiting for the price list." });
  assert.equal(primaryAction({ phase: "error" }).why, "Prices didn't load. Try again above.");
  assert.equal(primaryAction({ phase: "ready", readOnly: true }).label, "Continue to add ons");
  assert.equal(primaryAction({ phase: "ready", tier: "" }).disabled, true);
  assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: true }).label, "Save plan and continue");
  assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: false, hasPlan: true }).label, "Continue to add ons");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "draft" }).label, "Send for approval");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "declined" }).label, "Send for approval");
  const w = primaryAction({ phase: "ready", tier: "custom", customStatus: "waiting" });
  assert.equal(w.label, "Continue to add ons");
  assert.equal(w.why, "You can carry on. Setup can finish once the Custom plan is approved.");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "waiting", editing: true }).label, "Send for approval");
  assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: true, nextLabel: "Locations" }).label, "Save plan and continue");
  assert.equal(primaryAction({ phase: "ready", readOnly: true, nextLabel: "Locations" }).label, "Continue to locations");
});

test("profit check: a label only from a current, complete server answer", () => {
  assert.equal(marginView(null, { current: false }).word, "Checking…");
  assert.equal(marginView({ failed: "x" }, { current: true }).word, "Unavailable");
  assert.equal(marginView({ ok: false, errors: ["price_cents"] }, { current: true }).word, "Incomplete");
  const good = marginView({ ok: true, estimate: { margin_percent: 68, costs_complete: true } }, { current: true, target: 60 });
  assert.deepEqual([good.word, good.tone, good.pct], ["Healthy", "good", 68]);
  assert.equal(marginView({ ok: true, estimate: { margin_percent: 41, costs_complete: true } }, { current: true, target: 60 }).word, "Below target");
  assert.equal(marginView({ ok: true, estimate: { margin_percent: -3, costs_complete: true } }, { current: true, target: 60 }).word, "Loses money");
  assert.equal(marginView({ ok: true, estimate: { margin_percent: 70, costs_complete: false } }, { current: true, target: 60 }).word, "Incomplete estimate");
  // no target set: never "below target"
  assert.equal(marginView({ ok: true, estimate: { margin_percent: 10, costs_complete: true } }, { current: true, target: null }).word, "Healthy");
});

test("small words: languages, the phone bar, the discount for the summary, a changed price list", () => {
  assert.equal(languagesText(["en"]), "English");
  assert.equal(languagesText(["es", "en"]), "English and Spanish");
  const pricing = { plan: { tier: "nova", billing_interval: "monthly" }, plan_fee: { discount_minor: 4990 }, discount: { percent_bp: 1000 } };
  assert.deepEqual(discountForSummary(pricing, "nova", "monthly"), { bp: 1000, minor: 4990, matches: true });
  assert.deepEqual(discountForSummary(pricing, "core", "monthly"), { bp: 1000, matches: false });
  assert.equal(discountForSummary({ ...pricing, discount: null }, "nova", "monthly"), null);
  assert.equal(discountForSummary(null, "nova", "monthly"), null);
  assert.equal(priceListChanged({ plan: { catalog_version: "v10" }, options: { catalogVersion: "v11" } }), true);
  assert.equal(priceListChanged({ plan: { catalog_version: "v11" }, options: { catalogVersion: "v11" } }), false);
  assert.equal(priceListChanged({ plan: null, options: { catalogVersion: "v11" } }), false);
  const o = readPlanInfo(RAW).options;
  const s = summaryView({ options: o, tier: "nova", interval: "monthly", trial: true, trialDays: 5, today: "2026-12-04", languages: ["en"] });
  assert.deepEqual(phoneBarView(s, { tier: "nova", interval: "monthly", trial: true }), { what: "Nova, monthly, trial on", amount: "$0.00 today" });
  assert.deepEqual(phoneBarView(summaryView({ options: o, tier: "custom", customStatus: "draft", interval: "monthly" }), { tier: "custom" }), { what: "Custom plan", amount: "Not sent yet" });
});

test("the step's source: old copy and hand typed ready plan prices are gone; one tier list; one money formatter", () => {
  const s = src("PlanStep.jsx") + src("plan/PlanCards.jsx") + src("plan/PlanSummary.jsx") + src("plan/CustomForm.jsx") + src("plan/PlanOptions.jsx");
  assert.doesNotMatch(s, /labels only; they fill in nothing/);
  assert.doesNotMatch(s, /num\("Price per month"|"Price per year", "price"/);
  assert.doesNotMatch(s, /\/ 100\)/);
  assert.doesNotMatch(s, /`\$\$\{/);
  assert.doesNotMatch(s, /contact_limits/);
  assert.match(src("plan/planModel.js"), /TIERS/);
  assert.match(src("PlanStep.jsx"), /zella_admin_plan_save/);
  assert.match(src("PlanStep.jsx"), /saveResultView\(data\)/);
});

test("Custom hints from the price list's from prices, and the price list's name", async () => {
  const { customHints, priceListLabel } = await import("../src/plan/planModel.js");
  assert.deepEqual(customHints(OPTIONS.custom, "monthly"), { price: "At least $2,499 a month", setup: "At least $1,999" });
  assert.deepEqual(customHints(OPTIONS.custom, "yearly"), { price: "At least $24,990 a year", setup: "At least $1,999" });
  assert.deepEqual(customHints(null, "monthly"), { price: "", setup: "" });
  assert.equal(priceListLabel("v11"), "Price list v11");
  assert.equal(priceListLabel(11), "Price list v11");
  assert.equal(priceListLabel(null), "");
});
