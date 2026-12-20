// The Plan and pricing step's rules for the screen (owner-approved design v2; owner decisions of 4 Dec 2026). Every
// price, limit and right comes from the server's read (zella_admin_plan_get); these only adapt it, put it into words
// and add up what the owner pays, in integer cents (DB-11, BIL-7). The server decides and enforces (NN-6): a label or
// a disabled button here is a courtesy, never the rule. Pure, no I/O: web/tests/planStep.test.mjs.

import { moneyText, decimalText } from "../lib/money.js";
import { formatInstant, viewerZone } from "../lib/time.js";
import { TIERS, tierLabel, hasWebCrm } from "../lib/tiers.js";
import { bpText } from "../admin/planDiscount.js";

export const READY = Object.freeze(TIERS.map(([k]) => k).filter((k) => k !== "custom"));
export const PLAN_KEYS = Object.freeze(TIERS.map(([k]) => k));
// the users column's own maximum: the price list's "no limit on users" (sql/zella_plan_catalog_lock.sql)
export const UNLIMITED_SEATS = 1000;
// the warning a Custom price below the minimum carries; its written reason is this acknowledgement (5 to 500 characters)
export const BELOW_MINIMUM = "custom_below_minimum";

const isInt = (v) => Number.isSafeInteger(v);
// characters as the database's length() counts them (code points), never UTF-16 units (CodeAnt on #227)
export const charCount = (v) => [...String(v ?? "").trim()].length;
const count = (v) => Number(v).toLocaleString("en-US");
const plural = (n, one, many) => `${count(n)} ${n === 1 ? one : many}`;

// ---------- the server's read, adapted once ----------

function readTier(t) {
  const ok = (o) => o && typeof o === "object" && isInt(o.price_cents) && isInt(o.setup_fee_cents);
  return t && ok(t.monthly) && ok(t.yearly) ? { monthly: t.monthly, yearly: t.yearly } : null;
}

// options.plans is a list ({ tier, name, monthly, yearly }), each interval priced by the server's own evaluator: what is
// shown is exactly what is saved. No current price list answers an empty list.
function readOptions(o) {
  if (!o || typeof o !== "object" || !Array.isArray(o.plans)) return null;
  const byTier = Object.fromEntries(o.plans.filter((p) => p && typeof p.tier === "string").map((p) => [p.tier, p]));
  const plans = {};
  for (const k of READY) {
    const t = readTier(byTier[k]);
    if (!t) return null;   // a price list missing a price didn't load: never a $0 plan
    plans[k] = t;
  }
  const c = o.custom && typeof o.custom === "object" ? o.custom : {};
  return {
    catalogVersion: o.catalog_version ?? null,
    currency: typeof o.currency === "string" ? o.currency : "USD",
    plans,
    custom: { needsApproval: c.needs_approval !== false, from: c.from ?? null, defaults: c.defaults ?? null, eligibility: c.eligibility ?? null },
  };
}

// zella_admin_plan_get, as the screen reads it. A read without the new fields fails closed (SEC-9): read only, with
// the reason "unverified", never editable by guess.
export function readPlanInfo(raw) {
  if (!raw || raw.denied) return { denied: true };
  let reason;
  if ("read_only_reason" in raw && raw.read_only_reason !== undefined) reason = raw.read_only_reason ?? null;
  else if (raw.stripe_managed === true) reason = "stripe_managed";
  else if (!raw.can_edit) reason = "no_permission";
  else if (raw.stripe_managed === false) reason = null;
  else reason = "unverified";
  if (reason === null && !raw.can_edit) reason = "no_permission";
  return {
    denied: false,
    canEdit: Boolean(raw.can_edit),
    costsVisible: raw.costs_visible === true,
    // only an approver may turn a trial on (zella_can_approve; owner decision, 4 Dec 2026); the server says who
    canTrial: raw.can_set_trial === true,
    readOnlyReason: reason,
    settings: raw.settings ?? {},
    plan: raw.plan ?? null,
    pending: raw.pending_request ?? null,
    customRequest: raw.custom_request ?? null,
    versions: Array.isArray(raw.versions) ? raw.versions : [],
    options: readOptions(raw.options),
    // the business's real size today ({ users, locations }, a count may be null), to prefill the Custom form's size
    actuals: raw.business_actuals && typeof raw.business_actuals === "object" ? raw.business_actuals : null,
    // "ok"; "none" when no price list is published (the server answers an empty list); "broken" when it is incomplete
    priceList: readOptions(raw.options) ? "ok" : noPriceList(raw.options) ? "none" : "broken",
  };
}

// only the server's own "no list" answer (zella_plan_step_options: catalog_version null, plans []); a read with no
// options, or options without these fields, is incomplete ("broken"), never "no price list"
const noPriceList = (o) => Boolean(o) && typeof o === "object" && (o.catalog_version === null || (Array.isArray(o.plans) && o.plans.length === 0));

// the step's identity: a new plan version or a new or decided Custom request starts the step again from the server
export const stepKey = (info) => `${info?.plan?.version ?? ""}:${info?.customRequest?.id ?? ""}:${info?.customRequest?.status ?? ""}`;

// Read only, the step shows the plan in force with its saved terms, never a request waiting (that can't be acted on
// here; CodeAnt on #227). Null without a plan (nothing chosen).
export function readOnlyStart({ plan }) {
  if (!plan || !PLAN_KEYS.includes(plan.tier)) return null;
  const langs = Array.isArray(plan.languages) && plan.languages.length ? [...plan.languages].sort() : ["en"];
  return { choice: { tier: plan.tier, interval: plan.billing_interval === "yearly" ? "yearly" : "monthly", languages: langs, trial: plan.trial_enabled === true },
    customStatus: plan.tier === "custom" ? "approved" : null };
}

// the step body's identity: stepKey, and whether it can be edited. Losing edit access (Stripe, a checkout, a permission)
// starts the body again from what the server holds, so no unsaved choice (a trial, a draft) shows as the plan; an
// ordinary editable refresh keeps the body and its draft (CodeRabbit on #227)
export const bodyKey = (info) => `${stepKey(info)}:${info?.readOnlyReason ? "ro" : "rw"}`;

// The prices the summary shows: the plan in force's own while the step only continues with it (read only, or nothing
// changed: Continue keeps the saved plan), the price list's when a save would send them (CodeAnt on #227). Custom
// is priced by its approved terms elsewhere.
export function summaryPrices(info, { tier, readOnly, dirty }) {
  const p = info?.plan;
  return p && p.tier === tier && tier !== "custom" && READY.includes(tier) && (readOnly || !dirty) ? p : null;
}

// the choices that go with a waiting (or declined) Custom request: its own billing, languages and trial, so opening it
// and sending again never changes terms by accident (CodeAnt on #227)
export function requestChoice(info) {
  const v = info?.customRequest?.values;
  if (!v) return null;
  const langs = Array.isArray(v.languages) && v.languages.length ? [...v.languages].sort() : ["en"];
  return { tier: "custom", interval: v.billing_interval === "yearly" ? "yearly" : "monthly", languages: langs, trial: v.trial_enabled === true };
}

// approved Custom terms were approved for one billing, languages and trial: another choice of any of them is a new
// request, never the approved total (CodeRabbit on #227)
export function approvedTermsChanged(values, { interval, languages, trial }) {
  if (!values) return false;
  const langs = (l) => JSON.stringify([...(Array.isArray(l) && l.length ? l : ["en"])].sort());
  return (values.billing_interval === "yearly" ? "yearly" : "monthly") !== interval || langs(values.languages) !== langs(languages)
    || (values.trial_enabled === true) !== Boolean(trial);
}

// a Custom request waiting while another plan is chosen: said on the page, with when it was sent, and that the plan in
// force stays until an approver decides (CodeRabbit on #227). No cost or price in it.
// Read only (readOnly true) it shows whatever plan is chosen, a Custom plan in force included, and says nothing about
// saving here.
export function pendingNotice(info, tier, readOnly = false) {
  const p = info?.pending;
  if (!p?.id || (tier === "custom" && !readOnly)) return null;
  const sent = p.requested_at ? formatInstant(p.requested_at, viewerZone()) : "";
  const inForce = info.plan?.tier === "custom" ? "The current Custom plan" : info.plan ? tierLabel(info.plan.tier) : "";
  const stays = info.plan && PLAN_KEYS.includes(info.plan.tier) ? ` ${inForce} stays this business's plan until an approver decides.` : " No plan is saved until an approver decides.";
  return { title: "A Custom request is waiting for approval.",
    text: `${sent ? `Sent on ${sent}.` : ""}${stays}${readOnly ? "" : " Saving another plan here withdraws the request, and you are asked first."}`.trim() };
}

// saving Core, Nova or Apex withdraws a waiting Custom request on the server: the admin confirms it first
export const needsWithdrawConfirm = (info, tier) => Boolean(info?.pending?.id) && READY.includes(tier);

// the saved plan was priced from an older list than the one on screen
export const priceListChanged = (info) => Boolean(info?.plan?.catalog_version && info?.options?.catalogVersion && info.plan.catalog_version !== info.options.catalogVersion);

// ---------- ready plan cards ----------

const wholeMoney = (cents, cur) => moneyText(cents, cur).replace(/\.0+$/, "");
const per = (interval) => (interval === "yearly" ? "/year" : "/month");          // beside a price: "$499/month"

// [["b"|"t", text], ...] per limit line: bold numbers, plain words. A limit the price list doesn't set is left out.
export function limitLines(o) {
  const lines = [];
  // monthly allowances, each with /month; account limits plain
  if (isInt(o.minutes)) lines.push([["b", count(o.minutes)], ["t", " AI minutes/month"]]);
  if (isInt(o.texts)) lines.push([["b", count(o.texts)], ["t", " texts/month"]]);
  if (isInt(o.emails)) lines.push([["b", count(o.emails)], ["t", " emails/month"]]);
  if (isInt(o.team_seats)) lines.push(o.team_seats >= UNLIMITED_SEATS ? [["b", "Unlimited"], ["t", " users"]] : [["b", count(o.team_seats)], ["t", o.team_seats === 1 ? " user" : " users"]]);
  const place = [];
  if (isInt(o.locations)) place.push([["b", count(o.locations)], ["t", o.locations === 1 ? " location" : " locations"]]);
  if (isInt(o.phone_numbers)) place.push([["b", count(o.phone_numbers)], ["t", o.phone_numbers === 1 ? " number" : " numbers"]]);
  if (place.length) lines.push(place.length === 2 ? [...place[0], ["t", ", "], ...place[1]] : place[0]);
  // the price list's own limit (zella_plan_step_options): "unlimited" is a word, never a number (CodeRabbit on #227)
  if (isInt(o.crm_contacts) || o.crm_contacts === "unlimited") lines.push([["b", o.crm_contacts === "unlimited" ? "Unlimited" : count(o.crm_contacts)], ["t", " CRM contacts"]]);
  return lines;
}

export function cardView(options, tier, interval) {
  const o = options?.plans?.[tier]?.[interval];
  if (!o) return null;
  const cur = options.currency;
  return { price: wholeMoney(o.price_cents, cur), per: per(interval), setup: `${wholeMoney(o.setup_fee_cents, cur)} setup fee`, limits: limitLines(o) };
}

// A tier's yearly saving from the server's own prices: "2 months free" only when the year is exactly ten months,
// otherwise the real saving against twelve months, or nothing when there is none
export function yearlyNote(options, tier) {
  const t = options?.plans?.[tier];
  const m = t?.monthly?.price_cents, y = t?.yearly?.price_cents;
  if (!isInt(m) || !isInt(y)) return "";
  if (y === m * 10) return "2 months free";
  return y < m * 12 ? `Save ${moneyText(m * 12 - y, options.currency)}/year` : "";
}
// the Billing choice's note: "2 months free" only when it is true of every ready plan
export const billingNote = (options) => (READY.every((k) => yearlyNote(options, k) === "2 months free") ? "2 months free" : "");

// "For 10+ users, with 4+ locations or 3,000+ minutes/month." (owner, 4 Dec 2026: users AND (locations OR minutes))
export function minimumText(e) {
  if (!e || !isInt(e.min_users) || !isInt(e.min_locations) || !isInt(e.min_minutes)) return "";
  return `For ${count(e.min_users)}+ users, with ${count(e.min_locations)}+ locations or ${count(e.min_minutes)}+ minutes/month.`;
}

// ---------- compare plans ----------

const cents = (cur) => (v) => moneyText(v, cur);
const FLAG = { true: "Included", false: "Not included", off_until_legal_review: "Off until legal review" };
const COMPARE = [
  ["Calls at the same time", "concurrent_calls", (v) => count(v)],
  ["Longest call", "max_call_minutes", (v) => plural(v, "minute", "minutes")],
  ["Automation runs per month", "automation_runs", (v) => count(v)],
  ["Custom fields", "custom_fields", (v) => count(v)],
  ["Overage rate", "overage_cents_per_minute", "money"],
  ["Default spending limit", "spend_limit_cents", "money"],
  ["Call recordings", "call_recordings", "flag"],
  ["AI callback", "ai_callback", "flag"],
];

// The limits that aren't on the cards, from the server's values for the billing shown. A cell the price list doesn't
// set is "" (shown blank, read out as "Not in the price list"), never 0; "unlimited" is "Unlimited"; a row blank in
// every column is left out.
export function compareRows(options, interval = "monthly") {
  const cols = PLAN_KEYS.map(tierLabel);
  const values = PLAN_KEYS.map((k) => (k === "custom" ? options?.custom?.defaults ?? {} : options?.plans?.[k]?.[interval] ?? {}));
  const money = cents(options?.currency ?? "USD");
  const rows = COMPARE.map(([label, key, show]) => ({
    label,
    cells: values.map((o) => {
      const v = o?.[key] ?? o?.limits?.[key];
      if (show === "flag") return Object.hasOwn(FLAG, String(v)) ? FLAG[String(v)] : "";
      // the price list says "unlimited" for a limit it doesn't cap (zella_plan_step_options); one it doesn't set is absent
      if (v === "unlimited") return "Unlimited";
      if (!isInt(v)) return "";
      return show === "money" ? money(v) : show(v);
    }),
  })).filter((r) => r.cells.some((c) => c !== ""));
  // not a price list limit: which plans get the web CRM (D-278)
  rows.push({ label: "Web CRM", cells: PLAN_KEYS.map((k) => FLAG[String(hasWebCrm(k))]) });
  return { cols, rows };
}

// ---------- options ----------

export function trialView({ canTrial, readOnly, settings }) {
  const s = settings ?? {};
  const facts = [s.trial_days, s.trial_minutes, s.trial_texts, s.trial_emails].every(isInt)
    ? ` ${plural(s.trial_days, "day", "days")} with ${count(s.trial_minutes)} AI minutes, ${count(s.trial_texts)} texts and ${count(s.trial_emails)} emails.` : "";
  return {
    text: `Offer only when the customer asks.${facts} The owner adds a card at signup; nothing is charged until the trial ends.`,
    locked: !readOnly && !canTrial ? "Only an approver (a Zella Voice owner or an admin the owners chose) can give a free trial." : "",
  };
}

export function languagesText(list) {
  const has = (c) => Array.isArray(list) && list.includes(c);
  return has("en") && has("es") ? "English and Spanish" : has("es") ? "Spanish" : has("en") ? "English" : "";
}

// The server's discount for the summary (business_plan_pricing): its own amount only when it is for exactly the plan
// on screen, with the list price it was worked out on (plan_fee.list_minor; summaryView takes it off only that same
// fee); otherwise its percent and "worked out once saved". Every discount needs an approver's approval.
export function discountForSummary(pricing, tier, interval) {
  const bp = pricing?.discount?.percent_bp;
  if (!isInt(bp) || bp <= 0) return null;
  const f = pricing?.plan_fee;
  const same = pricing?.plan?.tier === tier && pricing?.plan?.billing_interval === interval && isInt(f?.discount_minor) && isInt(f?.list_minor);
  return same ? { bp, minor: f.discount_minor, list: f.list_minor, matches: true } : { bp, matches: false };
}

// ---------- the summary: what the owner pays ----------

const NOTHING = {
  none: { title: "Choose a plan.", text: "What the owner pays shows here once a plan is chosen." },
  draft: { title: "Not sent yet.", text: "Nothing is due yet. Amounts show here once the Custom plan is approved." },
  waiting: { title: "Waiting for approval.", text: "Nothing is due yet. Amounts show here once the Custom plan is approved." },
  declined: { title: "Declined. Nothing is due.", text: "Change the terms and send them again." },
};

// state: { options, tier, interval, trial, trialDays, languages, discount,
// customStatus, customValues (an approved Custom plan's saved terms),
// savedValues (the plan in force, when the step shows it read only: its saved prices, never today's list) }
export function summaryView(st) {
  const custom = st.tier === "custom";
  // approved Custom terms are priced for the billing they were approved with: that billing is named, never the one
  // selected (a different billing is a new request; CodeRabbit on #227)
  const approved = custom && st.customStatus === "approved" && st.customValues;
  const sel = approved ? st.customValues.billing_interval : st.interval;
  const interval = sel === "yearly" ? "yearly" : "monthly";
  const cur = st.options?.currency ?? "USD";
  const base = { title: st.tier ? `${tierLabel(st.tier)}, billed ${interval}` : "", currency: cur, amounts: null, rows: [], total: null, nothing: null, nothingKey: "" };
  const none = (key, extra = {}) => ({ ...base, ...extra, nothing: NOTHING[key], nothingKey: key });
  if (!st.tier) return none("none");
  if (custom && st.customStatus !== "approved") return none(NOTHING[st.customStatus] ? st.customStatus : "draft", { title: `Custom plan, billed ${interval}` });
  const o = custom ? st.customValues : st.savedValues ?? st.options?.plans?.[st.tier]?.[interval];
  if (!o || !isInt(o.price_cents) || !isInt(o.setup_fee_cents)) return none("none");
  const $ = (c) => moneyText(c, cur);
  const d = st.discount ?? null;
  // a saved discount comes off only the fee it was worked out on: a price list changed since means "worked out once saved"
  const matches = Boolean(d?.matches) && d.list === o.price_cents;
  const off = matches ? d.minor : 0;
  const amounts = { planFee: o.price_cents, discount: off, after: o.price_cents - off, setup: o.setup_fee_cents };
  amounts.first = amounts.setup + amounts.after;
  const unit = per(interval);
  const rows = [{ label: "Plan fee", value: `${$(amounts.planFee)}${unit}` }];
  if (d) rows.push(matches ? { label: `Discount ${bpText(d.bp)}`, value: `−${$(off)}`, minus: true }
    : { label: `Discount ${bpText(d.bp)}`, value: "Worked out once the plan is saved", sub: true });
  rows.push({ label: "Setup fee (one-time)", value: $(amounts.setup) });
  // no refund line: "Refundable within 48 hours" is still waiting for the owner and counsel (design note, pending 4)
  const langs = languagesText(st.languages);
  if (langs) rows.push({ label: "Languages", value: `${langs}, included` });
  const first = interval === "yearly" ? "first year" : "first month";
  const renews = `Renews at ${$(amounts.after)}${unit}.`;
  let total;
  if (st.trial) {
    // no date: the trial starts when the owner signs up, which hasn't happened yet
    // "5-day" is one of the owner's billing words (4 Dec 2026); any other length keeps the words apart
    const trial = st.trialDays === 5 ? "the 5-day trial" : isInt(st.trialDays) ? `the ${st.trialDays} day trial` : "the trial";
    total = { label: "Due at signup", amount: $(0), lines: [`First charge when ${trial} ends: ${$(amounts.first)}`, `Setup fee plus ${first}, unless canceled during the trial. ${renews}`] };
  } else {
    total = { label: "Due at signup", amount: $(amounts.first), lines: [`Setup fee plus ${first}. ${renews}`] };
  }
  total.tax = "Plus applicable sales tax.";
  return { ...base, amounts, rows, total };
}

const BAR_WORD = { none: "Choose a plan", draft: "Not sent yet", waiting: "Waiting for approval", declined: "Declined" };
export function phoneBarView(s, { tier, interval, trial } = {}) {
  if (!tier) return { what: "Plan", amount: BAR_WORD.none };
  if (!s.amounts) return { what: tier === "custom" ? "Custom plan" : tierLabel(tier), amount: BAR_WORD[s.nothingKey] ?? BAR_WORD.none };
  const $ = (c) => moneyText(c, s.currency);
  return { what: `${tierLabel(tier)}, ${interval === "yearly" ? "yearly" : "monthly"}${trial ? ", trial on" : ""}`,
    amount: trial ? `${$(0)} due at signup` : `${$(s.amounts.after)}${per(interval)}` };
}

// ---------- the profit check (the owner and the partner only) ----------

export function marginView(check, { current, checking = false, target = null, idle = false } = {}) {
  // nothing to check (no plan chosen): said so, never left on "Checking…"
  if (idle) return { word: "Not checked", tone: "", note: "Choose a plan to see the margin." };
  if (!current || checking || !check) return { word: "Checking…", tone: "", note: "Checking these choices." };
  if (check.failed) return { word: "Unavailable", tone: "", note: "Couldn't check right now." };
  if (!check.ok) return { word: "Incomplete", tone: "", note: "Fill in the price and allowances to see the margin." };
  // D-72: costs are the owner's and the partner's only. When the server leaves them out, there is no profit check to
  // show: null hides it, never "No revenue", a blank or a 0 in place of an answer the server didn't give (UX-1)
  if (check.costs_visible === false || !check.estimate || typeof check.estimate !== "object") return null;
  const m = check.estimate.margin_percent;
  if (m === null || m === undefined) return { word: "No revenue", tone: "", note: "The plan has no price, so there is no margin." };
  if (!check.estimate.costs_complete) {
    return { word: "Incomplete estimate", tone: "caution", pct: m, note: "Some unit costs aren't set, so the margin isn't complete.",
      cost: isInt(check.estimate.monthly_cost_cents) ? moneyText(check.estimate.monthly_cost_cents, "USD") : null,
      revenue: isInt(check.estimate.monthly_revenue_cents) ? moneyText(check.estimate.monthly_revenue_cents, "USD") : null };
  }
  // the server's own monthly cost and revenue (REQ-BIL-55), only when it sent them; never a figure of our own
  const e = check.estimate;
  const money = { cost: isInt(e.monthly_cost_cents) ? moneyText(e.monthly_cost_cents, "USD") : null,
    revenue: isInt(e.monthly_revenue_cents) ? moneyText(e.monthly_revenue_cents, "USD") : null };
  if (m < 0) return { word: "Loses money", tone: "bad", pct: m, ...money };
  if (isInt(target) && m < target) return { word: "Below target", tone: "caution", pct: m, target, ...money };
  return { word: "Healthy", tone: "good", pct: m, target: isInt(target) ? target : null, ...money };
}

// ---------- the Custom form ----------

const EMPTY_CUSTOM = { price: "", setup: "", rate: "", minutes: "", texts: "", emails: "", users: "", noLimit: false, locations: "", numbers: "", below: "",
  bizUsers: "", bizLocations: "", bizMinutes: "", why: "" };
const intText = (v) => (isInt(v) ? String(v) : "");
const centsText = (v) => (isInt(v) ? decimalText(v, "USD") : "");

// a saved or waiting request's values (or the price list's Custom defaults) as the form's text; below: the request's
// written reason for being below the minimum; actuals: the business's real size from the server (options.custom
// business_actuals), to prefill "How big is this business?" (owner decision, 4 Dec 2026)
export function customFormFrom(values, defaults, below = "", actuals = null) {
  const v = values ?? defaults ?? {};
  const seats = isInt(v.team_seats) ? v.team_seats : null;
  return { ...EMPTY_CUSTOM,
    price: values ? centsText(v.price_cents) : "", setup: values ? centsText(v.setup_fee_cents) : "", rate: centsText(v.overage_cents_per_minute),
    minutes: intText(v.minutes), texts: intText(v.texts), emails: intText(v.emails),
    users: seats !== null && seats < UNLIMITED_SEATS ? String(seats) : "", noLimit: seats !== null && seats >= UNLIMITED_SEATS,
    locations: intText(v.locations), numbers: intText(v.phone_numbers), below: typeof below === "string" ? below : "",
    bizUsers: intText(values ? v.business_users : actuals?.users), bizLocations: intText(values ? v.business_locations : actuals?.locations),
    bizMinutes: intText(values ? v.business_minutes_per_month : actuals?.minutes_per_month),
    why: values && typeof v.custom_reason === "string" ? v.custom_reason : "" };
}

// "2,900.50" -> 290050, read as text so no floating point rounding; NaN when it isn't an amount
export function dollarsToCents(v) {
  const t = String(v ?? "").trim().replace(/,/g, "");
  if (!/^\d+(\.\d{1,2})?$/.test(t)) return NaN;
  const [w, f = ""] = t.split(".");
  return Number(w) * 100 + Number((f + "00").slice(0, 2));
}
const wholeNumber = (v) => { const t = String(v ?? "").trim().replace(/,/g, ""); return /^\d+$/.test(t) ? Number(t) : NaN; };

const MONEY_FIELDS = { price: "price_cents", setup: "setup_fee_cents", rate: "overage_cents_per_minute" };
const COUNT_FIELDS = { minutes: "minutes", texts: "texts", emails: "emails", users: "team_seats", locations: "locations", numbers: "phone_numbers",
  bizUsers: "business_users", bizLocations: "business_locations", bizMinutes: "business_minutes_per_month" };

// the business's real size, which the Custom minimum is checked against (never the allowances typed for the plan)
export function sizeOf(f) {
  return { team_seats: wholeNumber(f.bizUsers), locations: wholeNumber(f.bizLocations), minutes: wholeNumber(f.bizMinutes) };
}

// the fields that can't be read as numbers (the server checks everything else)
export function customFormErrors(f) {
  const bad = [];
  for (const k of Object.keys(MONEY_FIELDS)) if (!(k === "rate" && String(f.rate ?? "").trim() === "") && Number.isNaN(dollarsToCents(f[k]))) bad.push(k);
  for (const k of Object.keys(COUNT_FIELDS)) if (!(k === "users" && f.noLimit) && Number.isNaN(wholeNumber(f[k]))) bad.push(k);
  // why Custom: required, 5 to 1,000 characters (the server refuses INVALID_PLAN without it)
  const why = charCount(f.why);
  if (why < 5 || why > 1000) bad.push("why");
  return bad;
}

export function customValuesOf(f) {
  const v = {};
  for (const [k, key] of Object.entries(MONEY_FIELDS)) v[key] = dollarsToCents(f[k]);
  // an empty extra minute rate: not offered (null), never 0
  if (String(f.rate ?? "").trim() === "") v.overage_cents_per_minute = null;
  for (const [k, key] of Object.entries(COUNT_FIELDS)) v[key] = k === "users" && f.noLimit ? UNLIMITED_SEATS : wholeNumber(f[k]);
  return v;
}

export function customSavePayload(f, { interval, languages, trial }) {
  return { tier: "custom", billing_interval: interval, ...customValuesOf(f), languages: [...languages].sort(), trial_enabled: Boolean(trial),
    custom_reason: String(f.why ?? "").trim() };
}

// p_acknowledgements: each warning's written reason, the below minimum reason when below it, and the waiting request
// this one replaces when the admin confirmed it (never a silent withdraw)
export function saveAcknowledgements({ below = false, reason = "", warnings = {}, replaceId = null } = {}) {
  const out = {};
  if (below && String(reason).trim()) out[BELOW_MINIMUM] = String(reason).trim();
  for (const [k, v] of Object.entries(warnings ?? {})) if (k !== BELOW_MINIMUM && String(v ?? "").trim()) out[k] = String(v).trim();
  if (replaceId) out.replace_pending_request = replaceId;
  return out;
}

// whether these Custom terms are below the minimum: the server's warning when its answer is for exactly these values,
// otherwise the price list's rule, so the reason field shows while the server is asked
export function belowMinimum({ check, current, eligibility, values, forcedKey = null, key = null }) {
  // the server refused exactly these terms for a missing reason (CUSTOM_REASON_REQUIRED): below, until the terms change
  if (forcedKey !== null && forcedKey === key) return true;
  if (current && check && check.ok !== undefined && !check.failed) return (check.warnings ?? []).some((w) => w.code === BELOW_MINIMUM);
  return Boolean(eligibilityView(eligibility, values)?.below);
}

// plan_discount_save's answer in words: one mapper for every screen, kept with the discount's other rules
// (admin/planDiscount.js; CodeRabbit on #227)
export { discountSaveWords } from "../admin/planDiscount.js";

// Core, Nova and Apex send the admin's choices, the two prices the card showed and the price list version shown: the
// server fills in every limit from the price list and refuses a save from another list (PRICE_LOCKED: the list changed
// while the page was open, prices or allowances; CodeRabbit on #227).
export function readySavePayload({ tier, interval, languages, trial }, options) {
  const o = options?.plans?.[tier]?.[interval];
  const out = { tier, billing_interval: interval, languages: [...languages].sort(), trial_enabled: Boolean(trial) };
  if (o) { out.price_cents = o.price_cents; out.setup_fee_cents = o.setup_fee_cents; }
  if (typeof options?.catalogVersion === "string" && options.catalogVersion) out.catalog_version = options.catalogVersion;
  return out;
}

// "Below the Custom minimum. Custom is for ... These terms have 8 users, 3 locations and 2,500 minutes."
export function eligibilityView(e, v) {
  const min = minimumText(e);
  if (!min || !v || ![v.team_seats, v.locations, v.minutes].every(isInt)) return null;
  const big = v.team_seats >= e.min_users && (v.locations >= e.min_locations || v.minutes >= e.min_minutes);
  if (big) return { below: false, text: "" };
  return { below: true, text: belowText(min, v.team_seats, v.locations, v.minutes) };
}

const belowText = (min, users, locations, minutes) => `Below the Custom minimum. Custom is ${min.charAt(0).toLowerCase()}${min.slice(1)} This business has ${plural(users, "user", "users")}, ${plural(locations, "location", "locations")} and ${count(minutes)} minutes/month.`;

// The below minimum message: the server's own figures when its answer is for exactly these values (the warning's
// business_size counts the greater of the stated and the real size), otherwise the price list's rule with the figures typed
export function belowMinimumText({ check, current, eligibility, size }) {
  const w = current && check && !check.failed ? (check.warnings ?? []).find((x) => x.code === BELOW_MINIMUM) : null;
  const b = w?.business_size, m = w?.minimum;
  if (b && m && [b.users, b.locations, b.minutes_per_month].every(isInt)) {
    const min = minimumText(m);
    if (min) return belowText(min, b.users, b.locations, b.minutes_per_month);
  }
  return eligibilityView(eligibility, size)?.text || "Below the Custom minimum.";
}

// the live check's body: the save's body plus the business, so the server counts its real size (never business_actuals)
export const evaluatePayload = (body, businessId) => (body ? { ...body, business_id: businessId } : null);

// ---------- Custom status ----------

const when = (iso) => (iso ? formatInstant(iso, viewerZone()) : "");
// when a request was sent, in the viewer's zone ("Dec 4, 2026 at 10:42 AM"); "" when unknown
export const sentWhen = when;

// plan: the plan in force. An approved request is the current plan only while Custom is in force; after a later
// Core, Nova or Apex save it is history, and Custom is a new request (CodeRabbit on #227)
export function customStatusView({ customRequest, pending, plan }) {
  let r = customRequest ?? (pending?.id ? { ...pending, status: "pending" } : null);
  if (r?.status === "approved" && plan !== undefined && plan?.tier !== "custom") r = null;
  if (!r) return { status: "draft", title: "Not sent yet", text: "Nothing takes effect until an approver (a Zella Voice owner or an admin the owners chose) approves these terms." };
  if (r.status === "pending") {
    const sent = when(r.requested_at);
    return { status: "waiting", title: "Waiting for approval", requestedAt: r.requested_at,
      text: `${sent ? `You sent it on ${sent}. ` : ""}An approver (a Zella Voice owner or an admin the owners chose) approves it. You can't approve your own request. Setup can't finish until it is approved.` };
  }
  if (r.status === "approved") {
    const at = when(r.decided_at);
    return { status: "approved", title: "Approved", text: `Approved${at ? ` on ${at}` : ""}. These terms are now this business's plan.` };
  }
  if (r.status === "declined") {
    const at = when(r.decided_at);
    const note = typeof r.note === "string" && r.note.trim() ? ` Their reason: "${r.note.trim()}"` : "";
    return { status: "declined", title: "Declined", text: `Declined${at ? ` on ${at}` : ""}.${note}`, next: "Change the terms below and send them again. Nothing was charged." };
  }
  // withdrawn or anything else: a new request can be sent
  return { status: "draft", title: "Not sent yet", text: "Nothing takes effect until an approver (a Zella Voice owner or an admin the owners chose) approves these terms." };
}

// ---------- the one primary action ----------

// kind: "continue" (go to the next step), "save" (save a ready plan) or "send" (send a Custom request); the step acts
// on the kind, never on the label, which is only words (PR #227 review)
export function primaryAction({ phase, readOnly = false, tier = "", dirty = false, hasPlan = false, customStatus = "draft", editing = false, nextLabel = "Add-ons", justSaved = false }) {
  const save = { kind: "save", label: "Save plan and continue", phone: "Save and continue" };
  // the wizard names its step "Add ons"; the button uses the billing word "add-ons" (owner, 4 Dec 2026)
  const word = String(nextLabel).toLowerCase();
  const next = `Continue to ${word.replace(/\s+/g, "") === "addons" ? "add-ons" : word}`;
  if (phase === "loading") return { ...save, disabled: true, why: "Waiting for the price list." };
  if (phase === "error") return { ...save, disabled: true, why: "Prices didn't load. Try again above." };
  if (phase === "nolist") return { ...save, disabled: true, why: "No price list is published yet." };
  if (readOnly || justSaved) return { kind: "continue", label: next, phone: next, disabled: false, why: "" };
  if (!tier) return { ...save, disabled: true, why: "Choose a plan first." };
  if (tier === "custom") {
    if (customStatus === "waiting" && !editing) return { kind: "continue", label: next, phone: next, disabled: false, why: "You can carry on. Setup can finish once the Custom plan is approved." };
    if (customStatus === "approved" && !editing) return { kind: "continue", label: next, phone: next, disabled: false, why: "" };
    return { kind: "send", label: "Send for approval", phone: "Send for approval", disabled: false, why: "" };
  }
  if (!dirty && hasPlan) return { kind: "continue", label: next, phone: next, disabled: false, why: "" };
  return { ...save, disabled: false, why: "" };
}

// ---------- refusals and results ----------

const FIELD_TEXT = { tier: "plan", billing_interval: "billing", price_cents: "price", setup_fee_cents: "setup fee", minutes: "AI minutes", texts: "texts",
  emails: "emails", team_seats: "users", phone_numbers: "phone numbers", locations: "locations", languages: "languages", trial_enabled: "free trial",
  overage_cents_per_minute: "extra minute rate", business_users: "business's users", business_locations: "business's locations",
  business_minutes_per_month: "business's AI minutes per month", custom_reason: "why Custom",
  custom_below_minimum: "reason below the minimum (500 characters at most)" };
export const WARNING_TEXT = {
  loss: "This plan loses money.",
  below_target_margin: "The estimated margin is below the target.",
  minutes_high: "These minutes are higher than the usual limit.",
  price_zero: "The price is $0.",
  overage_below_cost: "The extra minute rate is below the cost of a minute.",
  costs_not_configured: "Some unit costs aren't set, so the margin can't be worked out fully.",
  custom_below_minimum: "These terms are below the Custom minimum.",
};
const LOST = "We couldn't confirm the save. Reload to see what was saved.";
const list = (details) => {
  try { const v = JSON.parse(details); return Array.isArray(v) ? v.map(String) : []; } catch { return []; }
};
const words = (keys) => keys.map((k) => FIELD_TEXT[k] ?? k.replace(/_/g, " ")).join(", ");

// A refusal from zella_admin_plan_save, in plain words with what to do next (UX-10). kind: "refused" (shown under the
// action), "mfa" (step up prompt), "replace" (confirm replacing the waiting request), "pricechanged" (reload the price
// list), "warning" (a reason is needed), "reason" (the below minimum reason) or "lost" (no answer: maybe saved).
export function refusalView(error, status) {
  const msg = String(error?.message ?? "");
  const code = (/\b([A-Z][A-Z_]{3,})\b/.exec(msg) ?? [])[1] ?? "";
  const details = error?.details ?? "";
  const r = (text, kind = "refused", extra = {}) => ({ kind, code, text, ...extra });
  switch (code) {
    case "NOT_ALLOWED": return r("Changing a plan needs billing permission. Nothing was saved.");
    case "PRICE_LOCKED": return r("The price list changed. Review the new prices before saving.", "pricechanged");
    case "INVALID_PLAN": {
      const bad = list(details);
      if (bad.includes("catalog") || bad.includes("catalog_version")) return r("The price list changed. Nothing was saved. Review the new prices, then save again.", "pricechanged");
      if (bad.includes("custom_reason")) return r("Add a short reason for Custom (at least 5 characters). Nothing was saved.", "why");
      return r(bad.length ? `Check the ${words(bad)}. Nothing was saved.` : "Some values aren't valid. Nothing was saved. Check the plan, then save again.");
    }
    case "BELOW_FROM_PRICE": return r("The price is below the Custom starting price. Nothing was saved. Raise the amounts to at least the ones shown under each field.");
    case "WARNING_NOT_ACKNOWLEDGED": return r(`${WARNING_TEXT[details] ?? "This plan has a warning."} Give a reason to save it. Nothing was saved yet.`, "warning", { code: String(details) });
    case "PENDING_REQUEST_EXISTS": return r("Another Custom request is waiting for approval. Nothing was saved. Choose whether this one replaces it.", "replace", { requestId: String(details) });
    case "STRIPE_PLAN_MANAGED": return r("This business now pays through Stripe. Nothing was saved. Change its plan from the business's Billing tab.");
    case "CHECKOUT_IN_PROGRESS": return r("A Stripe payment for this business is still in progress. Nothing was saved. Wait until it finishes or expires, then reload.");
    case "IDEMPOTENCY_CONFLICT": return r("This form changed after it was sent. Nothing was saved. Reload, then save again.");
    case "TIER_RETIRED": return r("That plan is no longer offered. Nothing was saved. Choose Core, Nova, Apex or Custom.");
    case "MFA_REQUIRED": return r("Saving a plan needs a second sign-in step. Nothing has been saved yet.", "mfa");
    case "BAD_IDEMPOTENCY_KEY": return r("The save couldn't be matched to this form. Nothing was saved. Reload, then save again.");
    case "TRIAL_OWNER_ONLY": return r("Only an approver (a Zella Voice owner or an admin the owners chose) can give a free trial. Nothing was saved. Turn the free trial off, or ask an approver to save it.");
    case "NOT_FOUND": return r("This business or its price list wasn't found. Nothing was saved. Reload, then try again.");
    case "BAD_BILLING_RULES": return r("The platform's billing rules aren't set correctly, so plans can't be saved yet. Nothing was saved. Tell the Zella Voice owner.");
    case "CUSTOM_REASON_REQUIRED": return r("These terms are below the Custom minimum, so a reason is needed. Nothing was saved. Fill in Why Custom below the minimum.", "reason");
    default: break;
  }
  // a refusal (a database code or a 4xx) said no; anything else is a lost answer
  const refused = /^[0-9A-Z]{5}$/.test(String(error?.code ?? "")) || (isInt(status) && status >= 400 && status < 500);
  if (error && refused) return r("This plan couldn't be saved. Nothing was saved. Reload, then try again.");
  return r(LOST, "lost");
}

// zella_admin_plan_save's answer. state "saved" only when a plan version is in force; a Custom price is a request
// ("pending") until an approver approves it; anything else is unconfirmed, never called saved (UX-2).
export function saveResultView(data) {
  const v = isInt(data?.version) ? data.version : null;
  const pending = { state: "pending", text: "Sent for approval. Nothing takes effect until an approver (a Zella Voice owner or an admin the owners chose) approves it." };
  if (data?.result === "pending_approval") return data.withdrawn_request_id ? { ...pending, text: `${pending.text} It replaces the request that was waiting.` } : pending;
  if (data?.result === "duplicate" && data.request_id) {
    // approved meanwhile: another plan may be in force since, so the plan is read again, never "saved and continue"
    // (CodeAnt on #227)
    if (data.status === "approved") return { state: "decided", text: "That request was already approved. The plan is read again to show what is in force." };
    if (data.status === "pending") return pending;
    if (data.status === "declined") return { state: "declined", text: "That request was declined. Change the terms and send them again." };
    if (data.status === "withdrawn") return { state: "declined", text: "That request was withdrawn. Send the terms again to ask for approval." };
    return { state: "unknown", text: LOST };
  }
  // a retry finding its version already saved: another admin may have saved a newer one since, so the plan is read
  // again, never "saved and continue" with terms that may no longer be in force (CodeAnt on #227)
  if (data?.result === "duplicate" && v !== null) return { state: "decided", text: `Version ${v} was already saved. The plan is read again to show what is in force.` };
  if (data?.result === "saved" && v !== null) return { state: "saved", text: `Plan saved as version ${v}.` };
  return { state: "unknown", text: LOST };
}

// the Custom form's hints from the price list's from prices: "Minimum $2,499/month", "Minimum $1,999"
export function customHints(custom, interval, currency = "USD") {
  const f = custom?.from ?? {};
  const price = interval === "yearly" ? f.yearly_price_cents : f.monthly_price_cents;
  return { price: isInt(price) ? `Minimum ${wholeMoney(price, currency)}${per(interval)}` : "", setup: isInt(f.setup_fee_cents) ? `Minimum ${wholeMoney(f.setup_fee_cents, currency)}` : "" };
}

// "Price list v11" (small admin text); "" when the server didn't name one
export const priceListLabel = (v) => (v === null || v === undefined || v === "" ? "" : `Price list ${/^\d+$/.test(String(v)) ? `v${v}` : v}`);

// "2900.50" -> "2,900.50" for a field that isn't focused (typed text is kept as typed while editing)
export function groupDigits(text) {
  const t = String(text ?? "");
  const m = /^(\d+)(\.\d*)?$/.exec(t.replace(/,/g, ""));
  if (!m) return t;
  return m[1].replace(/\B(?=(\d{3})+(?!\d))/g, ",") + (m[2] ?? "");
}
