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
    eligibility: { min_users: 10, min_locations: 4, min_minutes: 3000, rule: "min_users and (min_locations or min_minutes)" } },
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
  assert.equal(readPlanInfo({ ...RAW, read_only_reason: "checkout_in_progress" }).readOnlyReason, "checkout_in_progress");
  // an older read without the new fields fails closed (SEC-9): never editable by guess
  const old = readPlanInfo({ can_edit: true, costs_visible: false, plan: null, versions: [] });
  assert.equal(old.readOnlyReason, "unverified");
  assert.equal(old.options, null);
  assert.equal(readPlanInfo({ ...RAW, can_edit: false, read_only_reason: undefined, stripe_managed: false }).readOnlyReason, "no_permission");
  // only an approver (zella_can_approve) may give a trial: the server's can_set_trial, nothing else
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
  assert.equal(nova.per, "/month");
  assert.equal(nova.setup, "$349 setup fee");
  assert.deepEqual(nova.limits.map((l) => l.map(([, t]) => t).join("")),
    ["600 AI minutes/month", "800 texts/month", "2,500 emails/month", "5 users", "1 location, 1 number"]);
  const apexY = cardView(o, "apex", "yearly");
  assert.equal(apexY.price, "$10,990");
  assert.equal(apexY.per, "/year");
  assert.ok(apexY.limits.some((l) => l.map(([, t]) => t).join("") === "Unlimited users"));
  assert.ok(apexY.limits.some((l) => l.map(([, t]) => t).join("") === "3 locations, 3 numbers"));
  const coreCrm = cardView({ ...o, plans: { ...o.plans, core: { monthly: { ...o.plans.core.monthly, crm_contacts: 1000, texts: undefined } } } }, "core", "monthly");
  assert.ok(coreCrm.limits.some((l) => l.map(([, t]) => t).join("") === "1,000 CRM contacts"));
  assert.ok(coreCrm.limits.some((l) => l.map(([, t]) => t).join("") === "1,000 emails/month"));
  assert.ok(!coreCrm.limits.flat().some(([, t]) => /\b0 texts/.test(t)));
});

test("summary amounts in cents: setup fee plus the first month, or the first year; trial lines; tax under every total", () => {
  const o = readPlanInfo(RAW).options;
  const base = { options: o, tier: "nova", interval: "monthly", trial: false, trialDays: 5, languages: ["en"], discount: null };
  const s = summaryView(base);
  assert.equal(s.title, "Nova, billed monthly");
  assert.equal(s.amounts.planFee, 49900);
  assert.equal(s.amounts.first, 84800);
  assert.deepEqual(s.rows.map((r) => [r.label, r.value]), [["Plan fee", "$499.00/month"], ["Setup fee (one-time)", "$349.00"], ["Languages", "English, included"]]);
  assert.equal(s.total.label, "Due at signup");
  assert.equal(s.total.amount, "$848.00");
  assert.deepEqual(s.total.lines, ["Setup fee plus first month. Renews at $499.00/month."]);
  assert.equal(s.total.tax, "Plus applicable sales tax.");

  const t = summaryView({ ...base, interval: "yearly", trial: true, languages: ["en", "es"] });
  assert.equal(t.amounts.first, 499000 + 34900);
  assert.equal(t.total.label, "Due at signup");
  assert.equal(t.total.amount, "$0.00");
  assert.ok(!t.rows.some((r) => /Billed/.test(r.label)));
  assert.ok(t.rows.some((r) => r.label === "Languages" && r.value === "English and Spanish, included"));
  assert.equal(t.total.tax, "Plus applicable sales tax.");

  // the server's discount, only when it is for exactly this plan
  const d = summaryView({ ...base, discount: { bp: 1000, minor: 4990, list: 49900, matches: true } });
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

test("trial: off by default; only an approver can turn it on; others read why", () => {
  assert.deepEqual(trialView({ canTrial: false, readOnly: false, settings: { trial_days: 5, trial_minutes: 20, trial_texts: 5, trial_emails: 5 } }).locked,
    "Only an approver (a Zella Voice owner or an admin the owners chose) can give a free trial.");
  assert.equal(trialView({ canTrial: true, readOnly: false, settings: {} }).locked, "");
  assert.match(trialView({ canTrial: true, readOnly: false, settings: { trial_days: 5, trial_minutes: 20, trial_texts: 5, trial_emails: 5 } }).text,
    /^Offer only when the customer asks\. 5 days with 20 AI minutes, 5 texts and 5 emails\. The owner adds a card at signup; nothing is charged until the trial ends\.$/);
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
  assert.deepEqual(c.rows.find((r) => r.label === "Overage rate").cells, ["$0.40", "$0.40", "$0.40", ""]);
  assert.equal(c.rows.find((r) => r.label === "Custom fields"), undefined);
  assert.ok(!c.rows.some((r) => r.cells.includes("0")));
});

test("the Custom minimum: the card's line and the form's check, from the server's eligibility", () => {
  // owner, 4 Dec 2026 (price list v11): 10+ users AND (4+ locations OR 3,000+ minutes a month)
  const e = OPTIONS.custom.eligibility;
  assert.equal(minimumText(e), "For 10+ users, with 4+ locations or 3,000+ minutes/month.");
  assert.equal(minimumText(null), "");
  const below = eligibilityView(e, { team_seats: 8, locations: 3, minutes: 2500 });
  assert.equal(below.below, true);
  assert.equal(below.text, "Below the Custom minimum. Custom is for 10+ users, with 4+ locations or 3,000+ minutes/month. This business has 8 users, 3 locations and 2,500 minutes/month.");
  // meets it: 10+ users with 4+ locations, or 10+ users with 3,000+ minutes
  assert.equal(eligibilityView(e, { team_seats: 12, locations: 4, minutes: 100 }).below, false);
  assert.equal(eligibilityView(e, { team_seats: 10, locations: 1, minutes: 3000 }).below, false);
  // the old reading ((10 users AND 4 locations) OR 3,000 minutes alone) is refused: minutes never stand in for users
  const oldReading = eligibilityView(e, { team_seats: 1, locations: 1, minutes: 3000 });
  assert.equal(oldReading.below, true);
  assert.equal(oldReading.text, "Below the Custom minimum. Custom is for 10+ users, with 4+ locations or 3,000+ minutes/month. This business has 1 user, 1 location and 3,000 minutes/month.");
  assert.equal(eligibilityView(e, { team_seats: 9, locations: 4, minutes: 3000 }).below, true);
  assert.equal(eligibilityView(e, { team_seats: 10, locations: 3, minutes: 2999 }).below, true);
  assert.equal(eligibilityView(e, { team_seats: 1, locations: 1, minutes: NaN }), null);
  assert.equal(eligibilityView(null, { team_seats: 1, locations: 1, minutes: 1 }), null);
});

test("every refusal in plain words, with what to do next; a lost answer never says saved or not saved", () => {
  const r = (message, details = null) => refusalView({ message, code: "P0001", details });
  assert.equal(r("NOT_ALLOWED").text, "Changing a plan needs billing permission. Nothing was saved.");
  assert.equal(r("PRICE_LOCKED").kind, "pricechanged");
  assert.match(r("INVALID_PLAN", '["minutes"]').text, /AI minutes.*Nothing was saved/);
  assert.equal(r("INVALID_PLAN", '["catalog"]').kind, "pricechanged");
  assert.match(r("BELOW_FROM_PRICE").text, /still has a Custom minimum price/);
  const w = r("WARNING_NOT_ACKNOWLEDGED", "minutes_high");
  assert.equal(w.kind, "warning");
  assert.equal(w.code, "minutes_high");
  assert.equal(r("PENDING_REQUEST_EXISTS", "r9").kind, "replace");
  assert.match(r("STRIPE_PLAN_MANAGED").text, /pays through Stripe/);
  // a Stripe Checkout in flight for this business: nothing saved; wait for it to finish or expire, then reload
  assert.equal(r("CHECKOUT_IN_PROGRESS").text, "A Stripe payment for this business is still in progress. Nothing was saved. Wait until it finishes or expires, then reload.");
  assert.match(r("IDEMPOTENCY_CONFLICT").text, /Reload/);
  assert.match(r("TIER_RETIRED").text, /no longer offered/);
  assert.equal(r("MFA_REQUIRED").kind, "mfa");
  assert.match(r("BAD_IDEMPOTENCY_KEY").text, /Nothing was saved/);
  assert.equal(r("TRIAL_OWNER_ONLY").text, "Only an approver (a Zella Voice owner or an admin the owners chose) can give a free trial. Nothing was saved. Turn the free trial off, or ask an approver to save it.");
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
  // a retry finding a version already saved: read again, never "saved and continue" (a newer version may be in force; CodeAnt on #227)
  assert.deepEqual(saveResultView({ result: "duplicate", version: 3 }), { state: "decided", text: "Version 3 was already saved. The plan is read again to show what is in force." });
  const p = saveResultView({ result: "pending_approval", request_id: "r1", status: "pending" });
  assert.equal(p.state, "pending");
  assert.match(p.text, /Sent for approval\. Nothing takes effect until an approver \(a Zella Voice owner or an admin the owners chose\) approves it\./);
  assert.equal(saveResultView({ result: "duplicate", request_id: "r1", status: "pending" }).state, "pending");
  // approved meanwhile: read again, never "saved" (another plan may be in force since; CodeAnt on #227)
  assert.equal(saveResultView({ result: "duplicate", request_id: "r1", status: "approved" }).state, "decided");
  assert.equal(saveResultView({}).state, "unknown");
  assert.equal(saveResultView({}).text, "We couldn't confirm the save. Reload to see what was saved.");
});

test("Core, Nova and Apex send only their choices; the server fills in the prices", () => {
  const p = readySavePayload({ tier: "nova", interval: "yearly", languages: ["es", "en"], trial: false }, readPlanInfo(RAW).options);
  // the choices, plus the two prices the card showed so a changed list is refused (PRICE_LOCKED); never limits
  // and the price list version shown (CodeRabbit review 6201866631): a list that changed only allowances is refused too
  assert.deepEqual(Object.keys(p).sort(), ["billing_interval", "catalog_version", "languages", "price_cents", "setup_fee_cents", "tier", "trial_enabled"]);
  assert.equal(p.catalog_version, "v11");
  assert.deepEqual(p.languages, ["en", "es"]);
  assert.equal("minutes" in p, false);
});

test("the Custom form: typed text to whole cents, no limit is the column's 1,000, the below minimum reason as its acknowledgement", () => {
  const f = customFormFrom(null, OPTIONS.custom.defaults);
  assert.equal(f.minutes, "3000");
  assert.equal(f.price, "");
  assert.equal(f.noLimit, true);
  const filled = { ...f, price: "2,900", setup: "1999", rate: "0.30", users: "8", noLimit: false, locations: "3", numbers: "3", minutes: "2500", below: "A fourth opens soon",
    bizUsers: "8", bizLocations: "3", bizMinutes: "2500", why: "Three clinics, one contract" };
  assert.deepEqual(customFormErrors(filled), []);
  const v = customSavePayload(filled, { interval: "monthly", languages: ["en"], trial: false });
  assert.deepEqual(Object.keys(v).sort(), ["billing_interval", "business_locations", "business_minutes_per_month", "business_users", "custom_reason", "emails", "languages",
    "locations", "minutes", "overage_cents_per_minute", "phone_numbers", "price_cents", "setup_fee_cents", "team_seats", "texts", "tier", "trial_enabled"]);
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
    "Waiting for approval. The discount applies once an approver (a Zella Voice owner or an admin the owners chose) approves it.");
  assert.equal(discountSaveWords({ result: "saved", approval: { id: "a1", status: "pending" } }).waiting, true);
  assert.equal(discountSaveWords({ result: "saved", approval: null }).text, "Discount saved.");
  assert.equal(discountSaveWords({ result: "unchanged" }).text, "That discount was already set.");
  assert.equal(discountSaveWords({}).text, "");
});

test("Custom status bands: not sent, waiting, approved, declined, from the server's request", () => {
  assert.equal(customStatusView({ customRequest: null, pending: null }).status, "draft");
  // who approves: zella_can_approve (owner decision, 4 Dec 2026), the same words everywhere
  assert.equal(customStatusView({ customRequest: null, pending: null }).text, "Nothing takes effect until an approver (a Zella Voice owner or an admin the owners chose) approves these terms.");
  assert.equal(customStatusView({ customRequest: { id: "r", status: "pending" } }).text, "An approver (a Zella Voice owner or an admin the owners chose) approves it. You can't approve your own request. Setup can't finish until it is approved.");
  assert.equal(customStatusView({ customRequest: { id: "r", status: "withdrawn" } }).text, "Nothing takes effect until an approver (a Zella Voice owner or an admin the owners chose) approves these terms.");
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
  assert.deepEqual(primaryAction({ phase: "loading" }), { kind: "save", label: "Save plan and continue", phone: "Save and continue", disabled: true, why: "Waiting for the price list." });
  assert.equal(primaryAction({ phase: "error" }).why, "Prices didn't load. Try again above.");
  assert.equal(primaryAction({ phase: "ready", readOnly: true }).label, "Continue to add-ons");
  assert.equal(primaryAction({ phase: "ready", tier: "" }).disabled, true);
  assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: true }).label, "Save plan and continue");
  assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: false, hasPlan: true }).label, "Continue to add-ons");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "draft" }).label, "Send for approval");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "declined" }).label, "Send for approval");
  const w = primaryAction({ phase: "ready", tier: "custom", customStatus: "waiting" });
  assert.equal(w.label, "Continue to add-ons");
  assert.equal(w.why, "You can carry on. Setup can finish once the Custom plan is approved.");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "waiting", editing: true }).label, "Send for approval");
  assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: true, nextLabel: "Locations" }).label, "Save plan and continue");
  assert.equal(primaryAction({ phase: "ready", readOnly: true, nextLabel: "Locations" }).label, "Continue to locations");
});

test("profit check: a label only from a current, complete server answer", () => {
  assert.equal(marginView(null, { current: false }).word, "Checking…");
  // nothing to check (no plan chosen): never stuck on "Checking…"
  assert.equal(marginView(null, { current: false, idle: true }).word, "Not checked");
  assert.equal(marginView({ failed: "x" }, { current: true }).note, "Couldn't check right now.");
  assert.equal(marginView({ failed: "x" }, { current: true }).word, "Unavailable");
  assert.equal(marginView({ ok: false, errors: ["price_cents"] }, { current: true }).word, "Incomplete");
  const good = marginView({ ok: true, estimate: { margin_percent: 68, costs_complete: true } }, { current: true, target: 60 });
  assert.deepEqual([good.word, good.tone, good.pct], ["Healthy", "good", 68]);
  assert.equal(marginView({ ok: true, estimate: { margin_percent: 41, costs_complete: true } }, { current: true, target: 60 }).word, "Below target");
  assert.equal(marginView({ ok: true, estimate: { margin_percent: -3, costs_complete: true } }, { current: true, target: 60 }).word, "Loses money");
  assert.equal(marginView({ ok: true, estimate: { margin_percent: 70, costs_complete: false } }, { current: true, target: 60 }).word, "Incomplete estimate");
  // no target set: never "below target"
  assert.equal(marginView({ ok: true, estimate: { margin_percent: 10, costs_complete: true } }, { current: true, target: null }).word, "Healthy");
  // D-72: when the server leaves the costs out (costs_visible false, or no estimate), the profit check is hidden: never
  // "No revenue", a blank margin or a 0 standing in for an answer it didn't give (UX-1)
  assert.equal(marginView({ ok: true, costs_visible: false, values: {} }, { current: true, target: 60 }), null);
  assert.equal(marginView({ ok: true, values: {} }, { current: true, target: 60 }), null);
  assert.equal(marginView({ ok: true, estimate: null }, { current: true, target: 60 }), null);
  // an estimate with no price is still an answer: "No revenue"
  assert.equal(marginView({ ok: true, estimate: { margin_percent: null, costs_complete: true } }, { current: true }).word, "No revenue");
});

test("D-72 the profit check renders only with costs_visible and a server estimate", () => {
  assert.equal(readPlanInfo({ ...RAW, costs_visible: false }).costsVisible, false);
  assert.equal(readPlanInfo({ ...RAW, costs_visible: undefined }).costsVisible, false);
  assert.equal(readPlanInfo({ ...RAW, costs_visible: "true" }).costsVisible, false);
  const sum = src("plan/PlanSummary.jsx");
  assert.match(sum, /\{costsVisible && phase === "ready" && margin && <Profit m=\{margin\} \/>\}/);
});

test("small words: languages, the phone bar, the discount for the summary, a changed price list", () => {
  assert.equal(languagesText(["en"]), "English");
  assert.equal(languagesText(["es", "en"]), "English and Spanish");
  const pricing = { plan: { tier: "nova", billing_interval: "monthly" }, plan_fee: { list_minor: 49900, discount_minor: 4990 }, discount: { percent_bp: 1000 } };
  assert.deepEqual(discountForSummary(pricing, "nova", "monthly"), { bp: 1000, minor: 4990, list: 49900, matches: true });
  assert.deepEqual(discountForSummary(pricing, "core", "monthly"), { bp: 1000, matches: false });
  assert.equal(discountForSummary({ ...pricing, discount: null }, "nova", "monthly"), null);
  assert.equal(discountForSummary(null, "nova", "monthly"), null);
  assert.equal(priceListChanged({ plan: { catalog_version: "v10" }, options: { catalogVersion: "v11" } }), true);
  assert.equal(priceListChanged({ plan: { catalog_version: "v11" }, options: { catalogVersion: "v11" } }), false);
  assert.equal(priceListChanged({ plan: null, options: { catalogVersion: "v11" } }), false);
  const o = readPlanInfo(RAW).options;
  const s = summaryView({ options: o, tier: "nova", interval: "monthly", trial: true, trialDays: 5, languages: ["en"] });
  assert.deepEqual(phoneBarView(s, { tier: "nova", interval: "monthly", trial: true }), { what: "Nova, monthly, trial on", amount: "$0.00 due at signup" });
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

test("Custom hints: no minimum price (D-318), and the price list's name", async () => {
  const { customHints, priceListLabel } = await import("../src/plan/planModel.js");
  assert.deepEqual(customHints(OPTIONS.custom, "monthly"), { price: "The amount agreed with the business, per month", setup: "The amount agreed, 0 for none" });
  assert.deepEqual(customHints(OPTIONS.custom, "yearly"), { price: "The amount agreed with the business, per year", setup: "The amount agreed, 0 for none" });
  assert.doesNotMatch(JSON.stringify(customHints(OPTIONS.custom, "monthly")), /Minimum|2,499/);
  assert.deepEqual(customHints(null, "monthly"), { price: "", setup: "" });
  assert.equal(priceListLabel("v11"), "Price list v11");
  assert.equal(priceListLabel(11), "Price list v11");
  assert.equal(priceListLabel(null), "");
});

// ---------- review fixes (4 Dec 2026) ----------
import { yearlyNote, billingNote, needsWithdrawConfirm, stepKey } from "../src/plan/planModel.js";

test("R1 the trial lines name no date and no today: $0 when the owner signs up, then the amount when the trial ends", () => {
  const o = readPlanInfo(RAW).options;
  const t = summaryView({ options: o, tier: "nova", interval: "yearly", trial: true, trialDays: 5, languages: ["en"] });
  assert.equal(t.total.label, "Due at signup");
  assert.equal(t.total.amount, "$0.00");
  assert.deepEqual(t.total.lines, ["First charge when the 5-day trial ends: $5,339.00", "Setup fee plus first year, unless canceled during the trial. Renews at $4,990.00/year."]);
  assert.ok(!t.total.lines.join(" ").match(/today|Dec|2026/));
  // no trial length from the server: no number is made up
  assert.equal(summaryView({ options: o, tier: "nova", interval: "monthly", trial: true, languages: ["en"] }).total.lines[0], "First charge when the trial ends: $848.00");
  assert.equal(summaryView({ options: o, tier: "nova", interval: "monthly", trial: false, languages: ["en"] }).total.label, "Due at signup");
  const bar = phoneBarView(summaryView({ options: o, tier: "nova", interval: "monthly", trial: true, languages: ["en"] }), { tier: "nova", interval: "monthly", trial: true });
  assert.equal(bar.amount, "$0.00 due at signup");
  assert.doesNotMatch(src("PlanStep.jsx"), /zoneDay|today/);
});

test("R2 a ready plan also sends the prices the card showed, so a changed price list is refused, and PRICE_LOCKED reads as a changed list", () => {
  const o = readPlanInfo(RAW).options;
  const p = readySavePayload({ tier: "nova", interval: "yearly", languages: ["en"], trial: false }, o);
  // and the price list version shown (CodeRabbit review 6201866631)
  assert.deepEqual(Object.keys(p).sort(), ["billing_interval", "catalog_version", "languages", "price_cents", "setup_fee_cents", "tier", "trial_enabled"]);
  assert.equal(p.catalog_version, "v11");
  assert.equal(p.price_cents, 499000);
  assert.equal(p.setup_fee_cents, 34900);
  const v = refusalView({ message: "PRICE_LOCKED", code: "P0001", details: '["price_cents"]' });
  assert.equal(v.kind, "pricechanged");
  assert.equal(v.text, "The price list changed. Review the new prices before saving.");
});

test("R3 saving Core, Nova or Apex while a Custom request waits asks first (the server withdraws it)", () => {
  const info = { pending: { id: "r9" } };
  assert.equal(needsWithdrawConfirm(info, "nova"), true);
  assert.equal(needsWithdrawConfirm(info, "custom"), false);
  assert.equal(needsWithdrawConfirm({ pending: null }, "nova"), false);
  assert.match(src("plan/PlanDialogs.jsx"), /This withdraws the Custom request waiting for approval\. Nothing has been saved yet\./);
});

test("R4 '2 months free' only when the server's yearly price is exactly ten months; otherwise the real saving, or nothing", () => {
  const o = readPlanInfo(RAW).options;
  assert.equal(yearlyNote(o, "nova"), "2 months free");
  const odd = structuredClone(o); odd.plans.nova.yearly.price_cents = 538920;   // 12 x 49900 = 598800, saves 59880
  assert.equal(yearlyNote(odd, "nova"), "Save $598.80/year");
  const none = structuredClone(o); none.plans.nova.yearly.price_cents = 598800;
  assert.equal(yearlyNote(none, "nova"), "");
  assert.equal(billingNote(o), "2 months free");
  assert.equal(billingNote(odd), "");
  assert.doesNotMatch(src("plan/PlanCards.jsx"), />2 months free</);
});

test("R5 the step starts again from a reloaded request, so it isn't left unsaved after sending", () => {
  const a = stepKey({ plan: null, customRequest: null });
  const b = stepKey({ plan: null, customRequest: { id: "r2", status: "pending" } });
  assert.notEqual(a, b);
  assert.notEqual(b, stepKey({ plan: null, customRequest: { id: "r2", status: "declined" } }));
  assert.equal(stepKey({ plan: { version: 3 }, customRequest: null }), "3::");
});

test("R6 no current price list is its own state, never 'check your connection'", () => {
  const i = readPlanInfo({ ...RAW, options: { catalog_version: null, currency: "USD", plans: [], custom: null } });
  assert.equal(i.options, null);
  assert.equal(i.priceList, "none");
  assert.equal(readPlanInfo({ ...RAW, options: { ...OPTIONS, plans: [] } }).priceList, "none");
  assert.equal(readPlanInfo(RAW).priceList, "ok");
  const broken = structuredClone(OPTIONS); delete broken.plans[1].yearly.price_cents;
  assert.equal(readPlanInfo({ ...RAW, options: broken }).priceList, "broken");
  assert.equal(primaryAction({ phase: "nolist" }).why, "No price list is published yet.");
  assert.match(src("plan/PlanCards.jsx"), /No price list is published yet\. Tell the Zella Voice owner\./);
});

test("R7 a repeated save of a declined request says it was declined", () => {
  const d = saveResultView({ result: "duplicate", request_id: "r1", status: "declined" });
  assert.equal(d.state, "declined");
  assert.equal(d.text, "That request was declined. Change the terms and send them again.");
  assert.equal(saveResultView({ result: "duplicate", request_id: "r1", status: "withdrawn" }).text, "That request was withdrawn. Send the terms again to ask for approval.");
});

test("R8 the server's 'reason required' holds only for the terms it refused", () => {
  const e = OPTIONS.custom.eligibility;
  const big = { team_seats: 20, locations: 9, minutes: 9000 };
  assert.equal(belowMinimum({ check: null, current: false, eligibility: e, values: big, forcedKey: "k1", key: "k1" }), true);
  assert.equal(belowMinimum({ check: null, current: false, eligibility: e, values: big, forcedKey: "k1", key: "k2" }), false);
});

test("R9, R10 profit check wording; the discount card isn't removed on Custom (not an owner decision yet)", () => {
  // D-72 (owner, 4 Dec 2026) replaces "and approvers they choose": costs are the owner's and the partner's only
  assert.match(src("plan/PlanSummary.jsx"), /Visible only to the two owners\./);
  assert.match(src("plan/PlanSummary.jsx"), /Target margin: \$\{m\.target\}%/);
  assert.doesNotMatch(src("plan/PlanSummary.jsx"), /Only you and the partner see this|Only approvers see this/);
  assert.doesNotMatch(src("plan/PlanOptions.jsx"), /Custom plans have no discount/);
});

// ---------- owner decision, 4 Dec 2026: the Custom minimum is checked against the business's real size ----------
import { sizeOf } from "../src/plan/planModel.js";

test("O2 the business's size is its own group, prefilled from the server's actuals, sent with the request and used for the minimum", () => {
  const custom = { ...OPTIONS.custom, business_actuals: { users: 8, locations: 3 } };
  const f = customFormFrom(null, custom.defaults, "", custom.business_actuals);
  assert.equal(f.bizUsers, "8");
  assert.equal(f.bizLocations, "3");
  assert.equal(f.bizMinutes, "");
  // the allowances keep the price list's defaults; the size is separate
  assert.equal(f.minutes, "3000");
  const filled = { ...f, price: "2900", setup: "1999", bizMinutes: "2500", users: "", noLimit: true, why: "Three clinics, one contract" };
  const v = customSavePayload(filled, { interval: "monthly", languages: ["en"], trial: false });
  assert.equal(v.business_users, 8);
  assert.equal(v.business_locations, 3);
  assert.equal(v.business_minutes_per_month, 2500);
  assert.equal(v.team_seats, 1000);
  // the minimum reads the size, never the allowances (1,000 users allowed is not 1,000 users)
  const size = sizeOf(filled);
  assert.deepEqual(size, { team_seats: 8, locations: 3, minutes: 2500 });
  const e = eligibilityView(custom.eligibility, size);
  assert.equal(e.below, true);
  assert.match(e.text, /This business has 8 users, 3 locations and 2,500 minutes\/month\.$/);
  assert.equal(belowMinimum({ check: null, current: false, eligibility: custom.eligibility, values: size }), true);
  // every size field is a whole number; a missing one is marked
  assert.deepEqual(customFormErrors({ ...filled, bizMinutes: "" }), ["bizMinutes"]);
  // a saved request reads its size back
  const back = customFormFrom({ ...CUSTOM_BACK, business_users: 12, business_locations: 4, business_minutes_per_month: 900 }, null, "", null);
  assert.deepEqual([back.bizUsers, back.bizLocations, back.bizMinutes], ["12", "4", "900"]);
});
const CUSTOM_BACK = { price_cents: 290000, setup_fee_cents: 199900, minutes: 2500, texts: 2000, emails: 8000, team_seats: 1000, locations: 3, phone_numbers: 3 };

// ---------- the final size contract (backend c73d15b0) ----------
import { belowMinimumText, evaluatePayload } from "../src/plan/planModel.js";

test("C1 the actuals come from plan_get's top level business_actuals; a null count prefills nothing", () => {
  const i = readPlanInfo({ ...RAW, business_actuals: { users: 8, locations: null } });
  assert.deepEqual(i.actuals, { users: 8, locations: null });
  const f = customFormFrom(null, OPTIONS.custom.defaults, "", i.actuals);
  assert.equal(f.bizUsers, "8");
  assert.equal(f.bizLocations, "");
  assert.equal(readPlanInfo(RAW).actuals, null);
});

test("C2 the live check sends business_id; the save never does, and nobody sends business_actuals", () => {
  const body = { tier: "custom", business_users: 8 };
  assert.deepEqual(evaluatePayload(body, "b1"), { tier: "custom", business_users: 8, business_id: "b1" });
  assert.equal(evaluatePayload(null, "b1"), null);
  assert.equal("business_actuals" in customSavePayload(customFormFrom(null, OPTIONS.custom.defaults, "", { users: 8, locations: 3 }), { interval: "monthly", languages: ["en"], trial: false }), false);
  assert.match(src("PlanStep.jsx"), /evaluatePayload\(/);
});

test("C3 the below minimum message uses the server's business_size and minimum when its answer is current", () => {
  const check = { ok: true, warnings: [{ code: "custom_below_minimum", business_size: { users: 9, locations: 3, minutes_per_month: 2500 }, minimum: { min_users: 10, min_locations: 4, min_minutes: 3000 } }] };
  assert.equal(belowMinimumText({ check, current: true, eligibility: OPTIONS.custom.eligibility, size: { team_seats: 8, locations: 3, minutes: 2500 } }),
    "Below the Custom minimum. Custom is for 10+ users, with 4+ locations or 3,000+ minutes/month. This business has 9 users, 3 locations and 2,500 minutes/month.");
  // before the server answers: the price list's rule with the figures typed
  assert.match(belowMinimumText({ check: null, current: false, eligibility: OPTIONS.custom.eligibility, size: { team_seats: 8, locations: 3, minutes: 2500 } }), /This business has 8 users/);
  assert.equal(belowMinimumText({ check: null, current: false, eligibility: null, size: {} }), "Below the Custom minimum.");
});

test("C4 a size the server refuses reads in plain words", () => {
  assert.match(refusalView({ message: "INVALID_PLAN", code: "P0001", details: '["business_users","business_minutes_per_month"]' }).text,
    /Check the business's users, business's AI minutes per month\. Nothing was saved\./);
});

test("W the step's billing words are standard: /month and /year beside a price, per month in sentences, no 'a month' or 'once'", () => {
  const files = ["PlanStep.jsx", "plan/planModel.js", "plan/PlanCards.jsx", "plan/CustomForm.jsx", "plan/PlanOptions.jsx", "plan/PlanSummary.jsx", "plan/PlanDialogs.jsx"];
  const code = (f) => src(f).replace(/\/\/[^\n]*/g, "").replace(/\/\*[\s\S]*?\*\//g, "");
  for (const f of files) {
    assert.doesNotMatch(code(f), /\ba (month|year)\b/, f);
    assert.doesNotMatch(code(f), /\b(each|every) month\b|Each month|setup fee, once|"once"|Extra minute rate|Billed once a year/, f);
  }
  const o = readPlanInfo(RAW).options;
  const s = summaryView({ options: o, tier: "nova", interval: "monthly", trial: false, languages: ["en"] });
  assert.equal(phoneBarView(s, { tier: "nova", interval: "monthly" }).amount, "$499.00/month");
  assert.match(src("plan/CustomForm.jsx"), /Monthly allowances/);
  assert.match(src("plan/CustomForm.jsx"), /"Overage rate"/);
});

// ---------- UX and design review (4 Dec 2026) ----------
import { groupDigits } from "../src/plan/planModel.js";

test("U3 Why Custom is required and sent as custom_reason, beside the below minimum reason", () => {
  const f = { ...customFormFrom(null, OPTIONS.custom.defaults, "", { users: 8, locations: 3 }), price: "2900", setup: "1999", bizMinutes: "2500", locations: "3", why: " Three clinics and a fourth in March " };
  assert.equal(customSavePayload(f, { interval: "monthly", languages: ["en"], trial: false }).custom_reason, "Three clinics and a fourth in March");
  assert.deepEqual(customFormErrors({ ...f, why: "abc" }), ["why"]);
  assert.deepEqual(customFormErrors(f), []);
  assert.equal(customFormFrom({ ...CUSTOM_BACK, custom_reason: "x y z" }, null, "", null).why, "x y z");
  const why = refusalView({ message: "INVALID_PLAN", code: "P0001", details: '["custom_reason"]' });
  assert.equal(why.text, "Add a short reason for Custom (at least 5 characters). Nothing was saved.");
  assert.equal(why.kind, "why");
});

test("U12 numbers show thousands separators when the field isn't focused", () => {
  assert.equal(groupDigits("2900"), "2,900");
  assert.equal(groupDigits("2900.5"), "2,900.5");
  assert.equal(groupDigits("1234567.00"), "1,234,567.00");
  assert.equal(groupDigits("abc"), "abc");
  assert.equal(groupDigits(""), "");
});

test("U1 right after a save, the summary says saved and offers Continue, never 'Not saved yet'", () => {
  assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: true, justSaved: true }).label, "Continue to add-ons");
  assert.match(src("plan/PlanSummary.jsx"), /justSaved/);
});

test("U18 no 'server' in what people read", () => {
  for (const f of ["plan/planModel.js", "plan/PlanSummary.jsx", "plan/PlanOptions.jsx", "plan/PlanCards.jsx", "plan/CustomForm.jsx", "PlanStep.jsx", "plan/PlanDialogs.jsx"]) {
    const strings = src(f).replace(/\/\/[^\n]*/g, "").match(/"[^"\n]*"|`[^`]*`|>[^<>{}\n]+</g) ?? [];
    assert.ok(!strings.some((t) => /\bserver\b/i.test(t)), `${f}: ${strings.filter((t) => /\bserver\b/i.test(t)).join(" | ")}`);
  }
  assert.equal(refusalView({ message: "SOMETHING_NEW", code: "P0001" }).text, "This plan couldn't be saved. Nothing was saved. Reload, then try again.");
});

test("U4, U9, U13 labels: business size, included in the plan, the Custom card, the discount", () => {
  const c = src("plan/CustomForm.jsx");
  for (const t of ["Business size", "Current users", "Current locations", "Expected AI minutes/month", "Included in the plan", "Users included", "Locations included",
    "Phone numbers included", "Unlimited users (up to 1,000)", "Optional. Leave blank for no overage.", "Why Custom"]) assert.ok(c.includes(t), t);
  assert.ok(c.includes("Filled in from this business's setup. The Custom minimum is checked against these figures."));
  const cards = src("plan/PlanCards.jsx");
  for (const t of ["Every plan includes the AI receptionist and the Zella Voice app with its CRM.", "For larger businesses", "Custom pricing", "Billed annually. Minutes, texts and emails reset monthly."]) assert.ok(cards.includes(t), t);
  assert.ok(!cards.includes("Billed yearly"));
  const o = src("plan/PlanOptions.jsx");
  for (const t of ["English, Spanish or both, included in every plan.", "Request discount", "Amounts appear after the plan is saved.", "Saved plan: ", "Discounts aren't available yet."]) assert.ok(o.includes(t), t);
});

// ---------- final design review fixes (4 Dec 2026) ----------
const css = () => readFileSync(new URL("../src/plan/planStep.css", import.meta.url), "utf8");
// the body of the first "@container ps (<query>) { ... }" block, braces balanced
function containerBlock(text, query) {
  const at = text.indexOf(`@container ps (${query})`);
  if (at < 0) return null;
  let i = text.indexOf("{", at) + 1, depth = 1;
  const start = i;
  for (; depth && i < text.length; i++) depth += text[i] === "{" ? 1 : text[i] === "}" ? -1 : 0;
  return text.slice(start, i - 1);
}

test("F1 the pinned bar and the hidden summary action start under 900px (the wizard's 760px step); one column of plans under 760px", () => {
  // "width < 900px", not "max-width: 899px": a fractional width such as 899.5px is under 900 too (PR #227 review)
  const mid = containerBlock(css(), "width < 900px"), narrow = containerBlock(css(), "max-width: 640px");
  assert.ok(mid, "an @container ps (width < 900px) block");
  assert.doesNotMatch(css(), /max-width: 899px/);
  assert.match(mid, /\.ps-bar \{ display: flex;/);
  assert.match(mid, /\.ps-summary \.ps-act \{ display: none; \}/);
  assert.doesNotMatch(narrow, /\.ps-bar \{|\.ps-summary \.ps-act/, "moved, not copied");
  // the action's reason and the save's answer go with the action, or a refusal would be hidden at 640 to 899px
  assert.match(mid, /\.ps-phone-note \{ display: block; \}/);
  // the plan list beside the chosen plan's card replaced the card track (owner approved mock-up create-plan, 15 Dec 2026):
  // one column under 760px, no sideways scroll
  for (const kept of [".ps-grid, .ps-disc { grid-template-columns: minmax(0, 1fr); }"]) assert.ok(narrow.includes(kept), `640 keeps ${kept}`);
  assert.doesNotMatch(css(), /scroll-snap-type|\.ps-track-nav/);
  assert.ok(containerBlock(css(), "min-width: 760px")?.includes(".ps-pick { grid-template-columns: minmax(0, 2fr) minmax(0, 3fr); }"));
  // CodeAnt on #848: the plan list is one column below 760px: the only rule that sets its columns is the wide one
  assert.equal((css().match(/\.ps-pick \{[^}]*grid-template-columns/g) ?? []).length, 1);
  // room for the bar: content scrolled into view stops above it (and above the wizard's footer)
  assert.match(mid, /scroll-margin-bottom: calc\(var\(--ps-bar-h\) \+ var\(--ps-bar-bottom\)/);
  // inside the wizard the bar sits above the wizard's own pinned footer (Back), never on top of it
  assert.match(css(), /\.wiz \.ps \{[^}]*--ps-bar-bottom: var\(--wiz-footer-h, 0px\)/);
  assert.match(mid, /\.ps-bar \{[^}]*bottom: var\(--ps-bar-bottom\)/);
  assert.match(src("CreateBusinessWizard.jsx"), /--wiz-footer-h/);
});

test("F2, F3 who sees the profit check, and the warning dialog without 'the server'", () => {
  // D-72 (owner, 4 Dec 2026): costs and profit are the owner's and the partner's only, never a delegated approver's
  assert.match(src("plan/PlanSummary.jsx"), />Visible only to the two owners\.</);
  assert.ok(!src("plan/PlanSummary.jsx").includes("approvers they choose"));
  assert.ok(src("plan/PlanDialogs.jsx").includes("It can be saved only with a written reason, kept in the audit record. Nothing has been saved yet."));
  assert.ok(!src("plan/PlanDialogs.jsx").includes("The server saves it only"));
});

test("F4 the plan step uses the owner's billing words (4 Dec 2026): add-ons, one-time, 6-digit code, 5-day trial, sign-in step", () => {
  assert.equal(primaryAction({ phase: "ready", readOnly: true }).label, "Continue to add-ons");
  // the wizard names the next step "Add ons"; the button still reads the billing word
  assert.equal(primaryAction({ phase: "ready", readOnly: true, nextLabel: "Add ons" }).label, "Continue to add-ons");
  assert.equal(primaryAction({ phase: "ready", readOnly: true, nextLabel: "Review" }).label, "Continue to review");
  assert.match(src("PlanStep.jsx"), /can change the add-ons this business has\./);
  assert.match(src("plan/CustomForm.jsx"), /suffix: "one-time"/);
  const d = src("plan/PlanDialogs.jsx");
  assert.ok(d.includes("Saving a plan needs a second sign-in step. Enter the 6-digit code from your authenticator app."), "the step up words");
  assert.ok(d.includes('label="6-digit code"'));
  assert.equal(refusalView({ message: "MFA_REQUIRED", code: "P0001" }).text, "Saving a plan needs a second sign-in step. Nothing has been saved yet.");
  // only "5-day" is an allowed word: another trial length keeps the words apart
  const o = readPlanInfo(RAW).options;
  const t7 = summaryView({ options: o, tier: "nova", interval: "monthly", trial: true, trialDays: 7, languages: ["en"] });
  assert.match(t7.total.lines[0], /^First charge when the 7 day trial ends: /);
  const t5 = summaryView({ options: o, tier: "nova", interval: "monthly", trial: true, trialDays: 5, languages: ["en"] });
  assert.match(t5.total.lines[0], /^First charge when the 5-day trial ends: /);
  for (const f of ["PlanStep.jsx", "plan/planModel.js", "plan/PlanCards.jsx", "plan/CustomForm.jsx", "plan/PlanOptions.jsx", "plan/PlanSummary.jsx", "plan/PlanDialogs.jsx"])
  {
    // what people read: quoted strings and JSX text (the "add ons" step name the wizard passes in is matched in code)
    const strings = src(f).replace(/\/\/[^\n]*/g, "").match(/"[^"\n]*"|`[^`]*`|>[^<>{}\n]+</g) ?? [];
    assert.ok(!strings.some((t) => /\badd ons\b|\bone time\b|\b6 digit\b|second sign in step/.test(t)), `${f}: ${strings.filter((t) => /\badd ons\b|\bone time\b|\b6 digit\b|second sign in step/.test(t)).join(" | ")}`);
  }
});

// PR #227 review (CodeRabbit 4800698494): the step continues on the action's kind, never on its words. The wizard
// names the next step "Add ons" and the button says "Continue to add-ons", so comparing labels saved instead.
test("the primary action says what it does: continue or save, whatever its words", () => {
  for (const nextLabel of ["Add ons", "Add-ons", "Locations", "Review"]) {
    assert.equal(primaryAction({ phase: "ready", readOnly: true, nextLabel }).kind, "continue");
    assert.equal(primaryAction({ phase: "ready", tier: "nova", hasPlan: true, nextLabel }).kind, "continue");
    assert.equal(primaryAction({ phase: "ready", tier: "nova", justSaved: true, nextLabel }).kind, "continue");
    assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "waiting", nextLabel }).kind, "continue");
    assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "approved", nextLabel }).kind, "continue");
    assert.equal(primaryAction({ phase: "ready", tier: "nova", dirty: true, nextLabel }).kind, "save");
    assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "draft", nextLabel }).kind, "send");
  }
  const step = src("PlanStep.jsx");
  assert.match(step, /action\.kind === "continue"/);
  assert.doesNotMatch(step, /action\.label ===/);
});

// PR #227 review (CodeRabbit 4800698473): "no price list" only when the server says so; a read with no options is
// incomplete (an error with Try again), never "no price list is published"
test("a read without options is broken, not 'no price list'", () => {
  const { options, ...noOptions } = RAW;
  assert.equal(options, OPTIONS);
  assert.equal(readPlanInfo(noOptions).priceList, "broken");
  assert.equal(readPlanInfo({ ...RAW, options: null }).priceList, "broken");
  assert.equal(readPlanInfo({ ...RAW, options: { currency: "USD" } }).priceList, "broken");
  assert.equal(readPlanInfo({ ...RAW, options: { catalog_version: null, currency: "USD", plans: [], custom: null } }).priceList, "none");
});

// PR #227 review (CodeRabbit 4800698567): the saved discount is taken off only the fee it was worked out on. When the
// price list changed since (Nova $499.00 then, $529.00 now), the summary says "worked out once the plan is saved"
test("a saved discount is subtracted only from the list price it was worked out on", () => {
  const pricing = { plan: { tier: "nova", billing_interval: "monthly" }, plan_fee: { list_minor: 49900, discount_minor: 4990 }, discount: { percent_bp: 1000 } };
  const d = discountForSummary(pricing, "nova", "monthly");
  assert.equal(d.list, 49900);
  const now = structuredClone(OPTIONS); now.plans[1].monthly.price_cents = 52900;
  const s = summaryView({ options: readPlanInfo({ ...RAW, options: now }).options, tier: "nova", interval: "monthly", languages: ["en"], discount: d });
  assert.equal(s.amounts.after, 52900);
  assert.equal(s.amounts.discount, 0);
  assert.deepEqual(s.rows.find((r) => r.label.startsWith("Discount")), { label: "Discount 10%", value: "Worked out once the plan is saved", sub: true });
  // the same list price: taken off as before
  const same = summaryView({ options: readPlanInfo(RAW).options, tier: "nova", interval: "monthly", languages: ["en"], discount: d });
  assert.equal(same.amounts.after, 44910);
  // a pricing answer without its base is never subtracted
  const noBase = discountForSummary({ ...pricing, plan_fee: { discount_minor: 4990 } }, "nova", "monthly");
  assert.equal(noBase.matches, false);
});

// Design review (owner rule 14, UX-13): spacing comes from the tokens; the narrow card track's gap was a raw 10px
test("the plan step's spacing uses tokens: no raw gap, padding or margin in px", () => {
  const raw = [...css().replace(/\/\*[\s\S]*?\*\//g, "").matchAll(/(?<![\w-])(gap|row-gap|column-gap|padding(?:-[a-z]+)?|margin(?:-[a-z]+)?)\s*:\s*([^;}]+)/g)]
    .filter(([, , v]) => /(?<![\w.-])[1-9]\d*(\.\d+)?px/.test(v.replace(/var\([^)]*\)/g, "")) && !/-11px/.test(v))
    .map(([m]) => m.trim());
  assert.deepEqual(raw, []);
});

// ---------- CodeRabbit review 6201866631 on PR #227 (efae0b5e) ----------
import { limitLines, pendingNotice, approvedTermsChanged, bodyKey } from "../src/plan/planModel.js";

// Major: a retried discount request (lost answer, same key) or an "unchanged" one that still waits keeps the waiting
// words and the percent typed; "saved" words only when the answer shows that discount in force (UX-2)
test("a discount retry or an unchanged answer that still waits for approval is never called saved", () => {
  const prices = (bp) => ({ discount: bp ? { percent_bp: bp } : null });
  for (const result of ["duplicate", "unchanged"]) {
    const w = discountSaveWords({ result, percent_bp: 500, approval: { id: "a1", status: "pending" }, prices: prices(0) });
    assert.equal(w.waiting, true, result);
    assert.match(w.text, /^Waiting for approval\./);
  }
  // in force: the saved words, as before
  assert.equal(discountSaveWords({ result: "duplicate", percent_bp: 500, approval: { id: "a1", status: "approved" }, prices: prices(500) }).text, "That discount was already saved.");
  // declined, withdrawn or expired: said so, never saved
  for (const status of ["declined", "withdrawn", "expired"]) {
    const w = discountSaveWords({ result: "duplicate", percent_bp: 500, approval: { id: "a1", status }, prices: prices(0) });
    assert.equal(w.waiting, false);
    assert.doesNotMatch(w.text, /saved|already set/, status);
    assert.match(w.text, new RegExp(status));
  }
  // an older server that sends no approval: a percent that isn't the one in force is never called saved
  const old = discountSaveWords({ result: "duplicate", percent_bp: 500, prices: prices(0) });
  assert.doesNotMatch(old.text, /saved/);
  // removing a discount (0%): in force at once, said so
  assert.equal(discountSaveWords({ result: "saved", percent_bp: 0, approval: null, prices: prices(0) }).text, "Discount saved.");
});

// Major: a plan shown read only (Stripe, no permission) is the plan in force: its saved prices, never today's list
test("a read only summary shows the saved plan's prices, not the current price list's", () => {
  const now = structuredClone(OPTIONS); now.plans[1].monthly.price_cents = 52900;
  const options = readPlanInfo({ ...RAW, options: now }).options;
  const saved = { tier: "nova", billing_interval: "monthly", price_cents: 49900, setup_fee_cents: 34900 };
  const s = summaryView({ options, tier: "nova", interval: "monthly", languages: ["en"], savedValues: saved });
  assert.equal(s.amounts.planFee, 49900);
  assert.equal(s.total.lines[0], "Setup fee plus first month. Renews at $499.00/month.");
  // the discount is worked out on that same saved fee
  const d = { bp: 1000, minor: 4990, list: 49900, matches: true };
  assert.equal(summaryView({ options, tier: "nova", interval: "monthly", languages: ["en"], savedValues: saved, discount: d }).amounts.after, 44910);
  // editable: the price list's price
  assert.equal(summaryView({ options, tier: "nova", interval: "monthly", languages: ["en"] }).amounts.planFee, 52900);
});

// Major: an approved Custom request followed by a saved Core plan is history: Custom is a new request again
test("a historic Custom approval is not the plan in force", () => {
  const approved = { id: "r", status: "approved", decided_at: "2026-12-04T19:15:00Z" };
  assert.equal(customStatusView({ customRequest: approved, plan: { tier: "core" } }).status, "draft");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: customStatusView({ customRequest: approved, plan: { tier: "core" } }).status }).kind, "send");
  // the Custom plan in force: Approved, Continue
  assert.equal(customStatusView({ customRequest: approved, plan: { tier: "custom" } }).status, "approved");
  assert.equal(primaryAction({ phase: "ready", tier: "custom", customStatus: "approved", hasPlan: true }).kind, "continue");
});

// Major: approved Custom terms are tied to their billing, languages and trial; another choice is a new request
test("approved Custom terms changed in billing, languages or trial are a new request, never the approved total", () => {
  const v = { billing_interval: "monthly", languages: ["en"], trial_enabled: false, price_cents: 290000, setup_fee_cents: 199900 };
  assert.equal(approvedTermsChanged(v, { interval: "monthly", languages: ["en"], trial: false }), false);
  assert.equal(approvedTermsChanged(v, { interval: "yearly", languages: ["en"], trial: false }), true);
  assert.equal(approvedTermsChanged(v, { interval: "monthly", languages: ["en", "es"], trial: false }), true);
  assert.equal(approvedTermsChanged(v, { interval: "monthly", languages: ["en"], trial: true }), true);
  assert.equal(approvedTermsChanged(null, { interval: "yearly", languages: ["en"], trial: false }), false);
  // the approved summary names the saved billing, never the one selected
  const s = summaryView({ options: readPlanInfo(RAW).options, tier: "custom", interval: "yearly", languages: ["en"], customStatus: "approved", customValues: v });
  assert.equal(s.title, "Custom, billed monthly");
  assert.equal(s.rows[0].value, "$2,900.00/month");
});

// Major: Core, Nova and Apex send the price list version the admin reviewed, so a list that changed only allowances is
// refused (PRICE_LOCKED) instead of saving terms that weren't shown
test("a ready plan save names the price list version shown", () => {
  const p = readySavePayload({ tier: "core", interval: "monthly", languages: ["en"], trial: false }, readPlanInfo(RAW).options);
  assert.equal(p.catalog_version, "v11");
  assert.equal(readySavePayload({ tier: "core", interval: "monthly", languages: ["en"], trial: false }, null).catalog_version, undefined);
});

// Major: a waiting Custom request stays visible while a standard plan is in force
test("a waiting Custom request is named while another plan is in force", () => {
  const info = { plan: { tier: "nova" }, pending: { id: "r", requested_at: "2026-12-04T15:42:00Z" } };
  const n = pendingNotice(info, "nova");
  assert.match(n.title, /A Custom request is waiting for approval\./);
  // the time as the viewer's zone shows it (any zone, half-hour ones included; CodeAnt on #227)
  const at = formatInstant("2026-12-04T15:42:00Z", viewerZone());
  assert.ok(n.text.startsWith(`Sent on ${at}. Nova stays this business's plan until an approver decides.`), n.text);
  assert.equal(pendingNotice(info, "custom"), null, "the Custom form shows it");
  assert.equal(pendingNotice({ plan: { tier: "nova" }, pending: null }, "nova"), null);
  assert.equal(pendingNotice({ plan: null, pending: info.pending }, "nova").title, "A Custom request is waiting for approval.");
});

// Major: losing edit access starts the step again from the server (the draft and its trial dropped), while an ordinary
// editable refresh keeps the same key
test("the step body starts again when edit access is lost, and only then", () => {
  const editable = { plan: { version: 2 }, customRequest: null, readOnlyReason: null };
  assert.equal(bodyKey(editable), bodyKey({ ...editable }));
  assert.notEqual(bodyKey(editable), bodyKey({ ...editable, readOnlyReason: "stripe_managed" }));
});

// Minor: limits the price list publishes beyond the evaluator's values (concurrent calls, CRM contacts); unlimited is a
// word, a limit not set is left out
test("published limits: unlimited is a word, absent is left out, zero is zero", () => {
  assert.deepEqual(limitLines({ crm_contacts: 1000 }).at(-1), [["b", "1,000"], ["t", " CRM contacts"]]);
  assert.deepEqual(limitLines({ crm_contacts: "unlimited" }).at(-1), [["b", "Unlimited"], ["t", " CRM contacts"]]);
  assert.deepEqual(limitLines({}), []);
  const o = structuredClone(OPTIONS);
  o.plans[0].monthly.concurrent_calls = 2; o.plans[1].monthly.concurrent_calls = 5; o.plans[2].monthly.custom_fields = "unlimited"; o.plans[0].monthly.custom_fields = 0;
  const c = compareRows(readPlanInfo({ ...RAW, options: o }).options, "monthly");
  assert.deepEqual(c.rows.find((r) => r.label === "Calls at the same time").cells, ["2", "5", "", ""]);
  assert.deepEqual(c.rows.find((r) => r.label === "Custom fields").cells, ["0", "", "Unlimited", ""]);
});

// Minor: the owner's profit check keeps the server's monthly cost and revenue (REQ-BIL-55); none when not sent
test("the profit check carries the monthly cost and revenue the server sent", () => {
  const m = marginView({ ok: true, estimate: { margin_percent: 68, costs_complete: true, monthly_cost_cents: 15000, monthly_revenue_cents: 49900 } }, { current: true, target: 60 });
  assert.equal(m.cost, "$150.00");
  assert.equal(m.revenue, "$499.00");
  const none = marginView({ ok: true, estimate: { margin_percent: 68, costs_complete: true } }, { current: true, target: 60 });
  assert.equal(none.cost, null);
  assert.equal(none.revenue, null);
  assert.equal(marginView({ ok: true, costs_visible: false }, { current: true }), null);
});

test("the step's wiring for the review round: warning dialog per code, focus in forced colors, the bar's safe area", () => {
  const s = src("PlanStep.jsx");
  assert.match(s, /<WarningDialog key=\{dialog\.code\}/);
  const c = css().replace(/\/\*[\s\S]*?\*\//g, "");
  assert.match(c, /@media \(forced-colors: active\) \{[^}]*\.ps :focus-visible \{[^}]*outline:/);
  assert.match(c, /scroll-margin-bottom: calc\([^;]*env\(safe-area-inset-bottom\)/);
});

// ---------- CodeAnt review on PR #227 (26951402) ----------
import { formatInstant, viewerZone } from "../src/lib/time.js";
import { readOnlyStart } from "../src/plan/planModel.js";

// a retried Custom request that was approved meanwhile: never "saved and continue" (another plan may be in force since);
// the plan is read again and the step shows what is in force
test("a retry answering an approved Custom request reads the plan again instead of saying it is saved", () => {
  const r = saveResultView({ result: "duplicate", request_id: "r1", status: "approved" });
  assert.notEqual(r.state, "saved");
  assert.equal(r.state, "decided");
  assert.equal(r.text, "That request was already approved. The plan is read again to show what is in force.");
});

// read only, the step shows the plan in force, even a Custom plan with a newer Custom request waiting
test("read only, the step starts from the plan in force and its saved terms", () => {
  const plan = { tier: "custom", billing_interval: "monthly", languages: ["en"], trial_enabled: false, price_cents: 290000, setup_fee_cents: 199900 };
  const st = readOnlyStart({ plan, customRequest: { id: "r2", status: "pending", values: { billing_interval: "yearly" } }, pending: { id: "r2" } });
  assert.deepEqual(st.choice, { tier: "custom", interval: "monthly", languages: ["en"], trial: false });
  assert.equal(st.customStatus, "approved");
  assert.equal(readOnlyStart({ plan: null, customRequest: null, pending: null }), null);
  const s = summaryView({ options: readPlanInfo(RAW).options, tier: "custom", interval: "monthly", languages: ["en"], customStatus: st.customStatus, customValues: plan });
  assert.equal(s.amounts.planFee, 290000);
});

test("the MFA code field's own style matches the field (input.ps-code)", () => {
  const c = css().replace(/\/\*[\s\S]*?\*\//g, "");
  assert.match(c, /input\.ps-code \{[^}]*letter-spacing/);
  assert.doesNotMatch(c, /\.ps-code input/);
});

test("keyboard focus: a solid primary outline as well as the ring; forced colors keep their own outline", () => {
  const c = css().replace(/\/\*[\s\S]*?\*\//g, "");
  assert.match(c, /\.ps :focus-visible \{ outline: 2px solid var\(--zella-primary\); outline-offset: 2px; box-shadow: var\(--zella-focus\); \}/);
  assert.match(c, /@media \(forced-colors: active\) \{[^}]*\.ps :focus-visible \{[^}]*CanvasText/);
});

test("a below-minimum reason the server refuses as too long says which field (CodeAnt on #227)", () => {
  const v = refusalView({ message: "INVALID_PLAN", code: "P0001", details: '["custom_below_minimum"]' });
  assert.equal(v.text, "Check the reason below the minimum (500 characters at most). Nothing was saved.");
});

test("read only with a Custom plan in force, the notice names it as the current Custom plan", () => {
  const n = pendingNotice({ plan: { tier: "custom" }, pending: { id: "r", requested_at: "2026-12-04T17:05:00Z" } }, "custom", true);
  assert.match(n.text, /The current Custom plan stays this business's plan until an approver decides\.$/);
});

// ---------- CodeAnt full review at 95a3bc1c ----------
import { summaryPrices, requestChoice, charCount } from "../src/plan/planModel.js";

test("the summary prices the plan in force while the step only continues (read only, or nothing changed); the list when saving", () => {
  const plan = { tier: "nova", billing_interval: "monthly", price_cents: 49900, setup_fee_cents: 34900 };
  const info = { plan };
  assert.equal(summaryPrices(info, { tier: "nova", readOnly: true, dirty: false }), plan);
  assert.equal(summaryPrices(info, { tier: "nova", readOnly: false, dirty: false }), plan);
  assert.equal(summaryPrices(info, { tier: "nova", readOnly: false, dirty: true }), null);
  assert.equal(summaryPrices(info, { tier: "apex", readOnly: false, dirty: true }), null);
  assert.equal(summaryPrices({ plan: { ...plan, tier: "custom" } }, { tier: "custom", readOnly: false, dirty: false }), null);
  assert.equal(summaryPrices({ plan: null }, { tier: "nova", readOnly: false, dirty: false }), null);
});

test("opening a waiting Custom request takes its billing, languages and trial with it", () => {
  const info = { customRequest: { status: "pending", values: { billing_interval: "monthly", languages: ["en"], trial_enabled: false } }, pending: { id: "r" } };
  assert.deepEqual(requestChoice(info), { tier: "custom", interval: "monthly", languages: ["en"], trial: false });
  assert.deepEqual(requestChoice({ customRequest: { status: "pending", values: { billing_interval: "yearly", languages: ["es", "en"], trial_enabled: true } } }),
    { tier: "custom", interval: "yearly", languages: ["en", "es"], trial: true });
  assert.equal(requestChoice({ customRequest: null }), null);
});

test("reasons are counted in characters, as the database counts them", () => {
  assert.equal(charCount("\u{1F600}\u{1F600}"), 2);
  assert.equal(charCount("  abc "), 3);
  const f = customFormFrom(null, OPTIONS.custom.defaults);
  for (const [k, v] of [["price", "2900"], ["setup", "1999"], ["minutes", "3000"], ["texts", "1"], ["emails", "1"], ["users", "12"], ["locations", "4"], ["numbers", "1"],
    ["bizUsers", "12"], ["bizLocations", "4"], ["bizMinutes", "3000"]]) f[k] = v;
  f.why = "\u{1F600}".repeat(1000);
  assert.deepEqual(customFormErrors(f), [], "1,000 emoji are 1,000 characters");
  f.why = "\u{1F600}".repeat(1001);
  assert.deepEqual(customFormErrors(f), ["why"]);
  f.why = "\u{1F600}".repeat(4);
  assert.deepEqual(customFormErrors(f), ["why"]);
  const cf = src("plan/CustomForm.jsx");
  assert.doesNotMatch(cf, /maxLength=\{max\}/, "no UTF-16 maxLength on the reasons");
  assert.match(cf, /charCount\(/);
  assert.doesNotMatch(src("admin/PlansHome.jsx"), /<textarea rows=\{3\} maxLength=\{500\}/);
});

// CodeAnt on #848 (PlanStep.jsx:61): a banner's title wraps on a phone instead of being cut to one line
test("the plan step's banner titles wrap", () => {
  assert.match(src("PlanStep.jsx"), /<AlertTitle className="tw:line-clamp-none">\{title\}<\/AlertTitle>/);
});

// CodeAnt on #848 (PlanCards.jsx:31): Monthly or Yearly is a choice, so it is a radio group (role radiogroup, arrow keys
// move and choose), drawn exactly as the approved mock-up's tabs (the kit's tab list and trigger classes)
test("Billing is a radio group that looks like the mock-up's tabs", () => {
  const cards = src("plan/PlanCards.jsx");
  const fn = cards.slice(cards.indexOf("export function BillingChoice"), cards.indexOf("\n}\n", cards.indexOf("export function BillingChoice")));
  assert.doesNotMatch(fn, /<Tabs|<TabsTrigger/);
  assert.match(fn, /<RadioGroupPrimitive\.Root value=\{value\} onValueChange=\{\(v\) => \{ if \(!disabled\) onPick\(v\); \}\} aria-label="Billing"/);
  assert.match(fn, /<RadioGroupPrimitive\.Item value="monthly" disabled=\{disabled\} className=\{SEGMENT\}>Monthly<\/RadioGroupPrimitive\.Item>/);
  assert.match(cards, /const SEGMENT = cn\(/);
  assert.match(cards, /tw:data-\[state=checked\]:bg-\[var\(--zella-nav-active\)\] tw:data-\[state=checked\]:font-semibold tw:data-\[state=checked\]:text-foreground/);
});

// CodeAnt on #848 (PlanCards.jsx:175): every alert title in the plan step wraps on a phone, never cut to one line
test("no plan step alert title is cut to one line", () => {
  for (const f of ["PlanStep.jsx", "plan/PlanCards.jsx", "plan/PlanSummary.jsx", "plan/CustomForm.jsx", "plan/PlanOptions.jsx", "plan/PlanDialogs.jsx"]) {
    assert.doesNotMatch(src(f), /<AlertTitle>/, f);
  }
});
