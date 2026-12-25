// The business Billing tab (owner decisions MA5, AA37; the approved mock-up): the words for each section, from the
// server's reads (sql/zella_billing_tab_reads.sql): zella_admin_business_billing, zella_admin_billing_next_bill,
// zella_admin_billing_payments, zella_admin_disputes, zella_admin_billing_timeline, zella_billing_overview,
// zella_admin_card_reminder and zella_owner_billing_costs. Nothing here adds money or decides anything (NN-6, DB-11):
// the standing word, every total and every date are the server's. Tested in web/tests/billingTab.test.mjs.
import { adminRequestView, usdCents, whoMayAct, zonedText, canDecide } from "../lib/extraLines.js";
import { INVOICE_STATUS } from "../admin/billingRecords.js";
import { humanize } from "../copy/labels.js";
import { actionLabel } from "../copy/auditActions.js";
import { tierLabel } from "../lib/tiers.js";
import { EMPTY } from "../lib/format.js";

// what is shown where an amount needs something saved or entered first (owner, 25 Dec 2026): not "Not available",
// which is only for an amount that couldn't be read
const NOT_SET_UP = "Not set up";

export const SECTION_ERROR = "This part didn't load. Nothing changed.";

const num = (n) => Number(n ?? 0).toLocaleString("en-US");
const safeUrl = (u) => (typeof u === "string" && /^https:\/\//.test(u) ? u : null);
// plan names come from the one list (lib/tiers.js tierLabel), never written here (BIZ-7)
const tierName = (t) => tierLabel(t);
const plural = (n, one, many = `${one}s`) => `${n} ${Number(n) === 1 ? one : many}`;

// ---------- the standing band (BIL-6 words, AA37): the server's word, never derived here ----------
const WORDS = {
  paid_up: ["Paid up", "success"], payment_failed: ["Payment failed", "danger"], read_only: ["Read only", "danger"], paused: ["Paused", "danger"],
  canceled: ["Canceled", "neutral"], suspended: ["Suspended", "danger"], no_subscription: ["New business", "neutral"],
  waiting_for_first_payment: ["Waiting for the first payment", "neutral"],
};
const STAGE_KEYS = ["paid_up", "payment_failed", "read_only", "paused"];
// the reason category the server gives for a suspension (sql/zella_billing_tab_reads.sql), in words
const SUSPENDED_WHY = { payment_dispute: " because of a payment dispute", payment_overdue: " because a payment is overdue", policy: " for a policy reason" };

export function standingView(bill, zone) {
  const st = bill?.standing;
  const [word, tone] = WORDS[st?.word] ?? ["Status not known", "neutral"];
  const d = (v) => zonedText(v, zone);
  const days = st?.days_unpaid != null ? ` (${plural(st.days_unpaid, "day")})` : "";
  let text = "";
  switch (st?.word) {
    case "paid_up": text = st.status === "trial" ? "On a free trial. Nothing is charged yet." : "Every bill is paid."; break;
    case "payment_failed": text = `A bill has been unpaid${st.unpaid_since ? ` since ${d(st.unpaid_since)}` : ""}${days}.${st.pauses_on ? ` If it's still unpaid, answering pauses on ${d(st.pauses_on)}.` : ""}`; break;
    case "read_only": text = `A bill is unpaid${days}. The business is read only until it is paid.${st.pauses_on ? ` Answering pauses on ${d(st.pauses_on)} if it's still unpaid.` : ""}`; break;
    case "paused": text = `Answering has been paused${st.paused_since ? ` since ${d(st.paused_since)}` : ""} because a bill is unpaid${days}. It resumes when the bill is paid.`; break;
    case "canceled": text = "The subscription ended. Nothing more is billed."; break;
    case "suspended": {
      const on = st.suspended_on ? ` on ${d(st.suspended_on)}` : "";
      const why = SUSPENDED_WHY[st.suspended_reason] ?? "";
      text = `Suspended by Zella Voice${on}${why}. Calls and messages are stopped until it is lifted.`;
      break;
    }
    case "no_subscription": text = "Nothing is billed yet. Billing starts when the business goes live and its first payment is taken."; break;
    case "waiting_for_first_payment": text = "The first payment hasn't gone through yet."; break;
    default: text = "The billing status isn't one this page knows.";
  }
  // the stage bar only for the stages the server builds; Read only only when the server says it exists
  const keys = STAGE_KEYS.filter((k) => k !== "read_only" || st?.read_only_built === true || st?.word === "read_only");
  const at = keys.indexOf(st?.word);
  const dates = { payment_failed: st?.unpaid_since ? d(st.unpaid_since) : "", read_only: st?.read_only_on ? `${d(st.read_only_on)}${st.word === "read_only" ? "" : ", if unpaid"}` : "", paused: st?.paused_since ? d(st.paused_since) : st?.pauses_on ? `${d(st.pauses_on)}, if unpaid` : "" };
  const stages = at < 0 ? [] : keys.map((k, i) => ({ key: k, word: WORDS[k][0], state: i < at ? "past" : i === at ? "now" : "", date: dates[k] ?? "" }));
  return { word, tone, text, stages };
}

// ---------- Needs attention ----------
const askedBy = { platform_admin: "a platform admin", business_owner: "the business owner" };

export function attentionView({ bill, owed = [], disputes = [], zone }) {
  const problems = [];
  for (const i of owed) {
    const date = zonedText(i.at, zone);
    const n = i.number ? `Bill ${i.number}` : "A bill";
    if (i.state === "payment_failed") problems.push({ key: `i:${i.id}`, tone: "danger", icon: "credit_card", reminder: true, title: `${n} declined: ${usdCents(i.total_minor)}`, text: `Stripe declined the payment${date ? ` on ${date}` : ""}.` });
    else if (i.state === "open") problems.push({ key: `i:${i.id}`, tone: "warning", icon: "receipt_long", title: `${n} not paid yet: ${usdCents(i.total_minor)}`, text: `Billed${date ? ` ${date}` : ""}, not paid yet.` });
  }
  const c = bill?.card;
  if (c && c.has_card === false) problems.push({ key: "card", tone: "warning", icon: "credit_card", reminder: true, title: "No card on file", text: "The business owner adds a card in Billing settings. Stripe can't take the next bill without one." });
  // the card is brand and last 4 only (NN-9): no expiry is kept, so none is read or shown
  for (const d of disputes.filter((x) => x.outcome === "open")) {
    problems.push({ key: `d:${d.id}`, tone: "warning", icon: "gavel", stripe: true, title: `Dispute: ${usdCents(d.amount_minor)}`,
      text: `${d.respond_by_text ? `Respond in Stripe by ${d.respond_by_text}${d.days_left != null ? ` (${plural(d.days_left, "day")} left)` : ""}.` : "Respond in Stripe."} Until it's settled, Stripe holds the money.` });
  }
  const sp = bill?.stripe_price;
  if (sp && sp.match === false) problems.push({ key: "stripe", tone: "warning", icon: "sync_problem", title: "Stripe bills a different plan price",
    text: `Stripe bills ${usdCents(sp.stripe_minor)} a month; the plan after its discount is ${usdCents(sp.expected_minor)}.` });
  const open = Array.isArray(bill?.extras_open?.items) ? bill.extras_open.items : [];
  const decide = open.filter((r) => r.state === "requested").map((r) => {
    const date = zonedText(r.requested_at, zone);
    const raw = { ...r, status: "requested" };
    return { key: r.line_id ?? r.request_id, raw, kind: r.kind, title: `${r.what}: ${usdCents(r.price_minor)} a month`,
      asked: `Asked${date ? ` ${date}` : ""}${askedBy[r.requested_as] ? ` by ${askedBy[r.requested_as]}` : ""}`, canDecide: canDecide(raw), who: whoMayAct(raw) };
  });
  const waiting = open.filter((r) => ["waiting_for_confirm", "waiting_for_payment", "failed"].includes(r.state)).map((r) => {
    const v = adminRequestView(r, zone);
    const title = r.state === "waiting_for_confirm" && r.amount_today_minor != null ? `${r.what}, ${usdCents(r.amount_today_minor)} to confirm`
      : r.state === "failed" ? `${r.what}: payment failed` : `${r.what}: waiting for payment`;
    return { key: r.line_id ?? r.request_id, title, text: v.next, label: v.label, tone: v.tone };
  });
  return { problems, decide, waiting, count: problems.length + decide.length + waiting.length };
}

// ---------- the monthly bill: the server's plan, discount, lines and total ----------
const pct = (bp) => `${Number(bp) / 100}%`;
export function billView(bill, zone) {
  const p = bill?.plan;
  const lines = [];
  if (p) {
    lines.push({ icon: "star", title: `${tierName(p.tier)} plan`, amount: usdCents(p.price_minor), note: `${p.interval === "yearly" ? "Yearly" : "Monthly"}, version ${p.version}`, tone: "" });
    if (p.discount_percent_bp) lines.push({ icon: "sell", title: `Discount, ${pct(p.discount_percent_bp)}`, amount: `−${usdCents(p.discount_minor)}`, note: "On the plan fee only", tone: "discount" });
  } else lines.push({ icon: "star", title: "No plan saved yet", amount: "", note: "A billing admin saves one in Plan and pricing.", tone: "" });
  for (const l of Array.isArray(bill?.lines) ? bill.lines : []) {
    const since = zonedText(l.since, zone), ends = zonedText(l.ends_at, zone);
    lines.push({ icon: l.kind === "extra_location" ? "location_on" : "call", title: l.what ?? "Extra", amount: usdCents(l.price_minor),
      note: ends ? `${usdCents(l.price_minor)} a month. Ends ${ends}` : `${usdCents(l.price_minor)} a month${since ? ` since ${since}` : ""}`, tone: ends ? "ending" : "" });
  }
  const sp = bill?.stripe_price;
  const stripe = !p ? "" : sp?.match === true ? "Stripe bills the same plan price Zella Voice saved." : sp?.match === false
    ? `Stripe bills ${usdCents(sp.stripe_minor)}, not the saved ${usdCents(sp.expected_minor)}.` : "Not linked to a Stripe price yet.";
  return { lines, total: !p && bill?.monthly_total_minor == null ? NOT_SET_UP : usdCents(bill?.monthly_total_minor), stripe, stripeTone: sp?.match === true ? "ok" : "warn" };
}

// ---------- the next bill: Stripe's preview, cached with its time ----------
const NO_PREVIEW = { payments_off: "Payments are off, so Stripe isn't asked.", no_subscription: "No Stripe subscription yet." };
export function nextBillView(n, zone) {
  if (n?.preview === "ready") {
    const when = zonedText(n.fetched_at, zone, { time: true });
    return { amount: usdCents(n.total_minor), note: `Stripe's preview${when ? `, ${when}` : ""}`, canFetch: n.stale === true };
  }
  if (n?.reason === "not_fetched") return { amount: "Not fetched yet", note: "Ask Stripe for the preview.", canFetch: true };
  return { amount: "No preview", note: NO_PREVIEW[n?.reason] ?? "Stripe's preview isn't available.", canFetch: false };
}

// ---------- usage ----------
const KIND = { rollover: "Carried over", buffer: "Reminder buffer" };
const RES = [["minutes", "Minutes"], ["texts", "Texts"], ["emails", "Emails"]];
export function usageView(overview, zone) {
  const per = overview?.period;
  const period = per ? `${zonedText(per.from, zone)} to ${zonedText(per.to, zone)}, ${plural(per.days_left, "day")} left`
    : "No billing period yet. Usage starts when the business goes live.";
  const tier = tierName(overview?.plan?.tier);
  const balances = Array.isArray(overview?.balances) ? overview.balances : [];
  const resources = RES.map(([key, name]) => ({
    key, name,
    bars: balances.filter((b) => b.resource === key).map((b) => {
      const granted = Number(b.granted ?? 0), used = Number(b.used ?? 0);
      const label = b.kind === "plan" ? `${tier || "The"} plan` : b.kind === "pack" ? `Pack, ${num(granted)} ${key}` : KIND[b.kind] ?? humanize(b.kind);
      const note = b.kind === "pack" ? `${num(b.remaining)} left${b.expires_at ? `, expires ${zonedText(b.expires_at, zone)}` : ""}` : `${num(used)} of ${num(granted)} used`;
      return { label, note, pct: granted > 0 ? Math.min(100, Math.round((used / granted) * 100)) : 0, mark: b.kind === "plan" ? 80 : null, kind: b.kind };
    }),
  }));
  return { period, resources };
}

export function rolloverText(overview) {
  const r = overview?.rollover;
  if (!r) return "";
  return `${num(r.carried_in)} minutes carried in, up to ${num(r.cap)} on this plan.`;
}

export function spendView(overview) {
  const s = overview?.spend ?? {};
  return { above: usdCents(s.spent_above_plan_minor), aboveNote: s.rate_minor != null ? `${usdCents(s.rate_minor)} a minute after the plan and packs` : "No pay as you go rate on this plan",
    cap: s.spend_cap_minor == null ? "No cap set" : `${usdCents(s.spent_above_plan_minor)} of ${usdCents(s.spend_cap_minor)}`,
    capNote: s.spend_cap_minor == null ? "The business can set one." : `${usdCents(s.cap_left_minor)} left this period` };
}

// packs bought or granted, with their 90 day expiry (P9), from the server
export function packRows(overview, zone) {
  return (Array.isArray(overview?.packs_bought) ? overview.packs_bought : []).map((p) => ({
    label: `${num(p.quantity)} ${p.resource}, ${p.source === "grant" ? "granted" : "bought"} ${zonedText(p.bought_at, zone)}`,
    note: p.live ? `${num(p.used)} used, ${num(p.left)} left` : `${num(p.used)} used, ${num(p.left)} expired unused`,
    tag: p.expires_at ? `${p.live ? "Expires" : "Expired"} ${zonedText(p.expires_at, zone)}` : "No end date", tone: p.live ? "warning" : "", live: Boolean(p.live),
  }));
}

export function autoReloadText(overview, resource) {
  const a = (Array.isArray(overview?.auto_reload) ? overview.auto_reload : []).find((x) => x.resource === resource);
  if (!a?.enabled) return "Off";
  const pack = (Array.isArray(overview?.packs) ? overview.packs : []).find((p) => p.code === a.pack);
  return `On: buys ${pack ? `${num(pack.quantity)} ${resource} for ${usdCents(pack.price_cents)}` : "a pack"} when ${num(a.threshold)} are left, up to ${usdCents(a.monthly_cap_cents)} a month.`;
}

// ---------- invoices and payments ----------
export const PAYMENT_FILTERS = [[null, "All"], ["payment_failed", "Payment failed"], ["open", "Open"], ["paid", "Paid"], ["waiting_for_payment", "Waiting for payment"], ["expired_nothing_added", "Expired, nothing added"]];
const REASON = { subscription_cycle: "Monthly bill", subscription_create: "First bill", subscription_update: "Plan or extras change", manual: "Manual invoice" };
const ITEM_STATE = { waiting_for_payment: ["Waiting for payment", "info"], expired_nothing_added: ["Expired, nothing added", "neutral"] };
const DOC = { receipt: "Receipt", plan_change: "Confirmation", location_change: "Confirmation" };

export function invoiceRow(x, zone) {
  const [status, tone] = ITEM_STATE[x.state] ?? INVOICE_STATUS[x.state] ?? ["Status not known", "neutral"];
  const docs = [];
  const all = Array.isArray(x.documents) ? x.documents : [];
  const pdf = all.find((d) => d.kind === "stripe_pdf" && safeUrl(d.url));
  const page = all.find((d) => d.kind === "stripe_page" && safeUrl(d.url));
  if (pdf) docs.push({ label: "Stripe PDF", url: pdf.url });
  else if (page) docs.push({ label: "Stripe invoice", url: page.url });
  for (const d of all) if (DOC[d.kind] && d.document_id) docs.push({ label: DOC[d.kind], documentId: d.document_id, ref: d.ref });
  const unpaid = x.kind === "invoice" && ["open", "payment_failed", "uncollectible"].includes(x.state);
  return {
    key: `${x.kind}:${x.id}`, what: x.kind === "extra_line" ? x.what ?? "Paid extra" : REASON[x.billing_reason] ?? "Invoice",
    ref: x.kind === "invoice" ? x.number ?? "Draft" : "", date: zonedText(x.at, zone) || "Not available", status, tone,
    amount: usdCents(x.total_minor), paid: unpaid ? `${usdCents(x.amount_paid_minor ?? 0)} paid` : "", docs,
  };
}

// ---------- extras ----------
export function extraRow(r, zone) {
  const v = adminRequestView(r, zone);
  return { key: r.line_id ?? r.request_id, kind: r.kind, what: v.what, next: v.next, label: v.label, tone: v.tone, decide: extraDecision(r) };
}
// a requested extra carries its own decision, so one on any page can be decided where it shows (the server checks it
// again); the row the Decide popup takes, as Needs attention builds it
export function extraDecision(r) {
  if (r?.state !== "requested") return null;
  const raw = { ...r, status: "requested" };
  return { canDecide: canDecide(raw), who: whoMayAct(raw), row: { kind: r.kind === "extra_location" && !r.line_id ? "location" : "number", raw, view: { what: r.what } } };
}
// every row of both lists: the first page with the bill, then the pages added below it
export function extrasRows(b, added = {}, zone) {
  const rows = (x, more) => [...(Array.isArray(x?.items) ? x.items : []), ...(Array.isArray(more) ? more : [])].map((r) => extraRow(r, zone));
  return { open: rows(b?.extras_open, added.open), closed: rows(b?.extras_closed, added.closed) };
}

// ---------- the billing timeline: what happened in words, who acted as a role (B4) ----------
const STRIPE_WORDS = { "invoice.paid": ["Invoice paid", "good"], "invoice.payment_failed": ["Payment failed", "bad"], "invoice.payment_action_required": ["The bank asked the owner to confirm", "bad"],
  "invoice.finalized": ["Invoice issued", ""], "invoice.voided": ["Invoice canceled", ""], "charge.refunded": ["Refunded", ""], "charge.dispute.created": ["Dispute opened", "bad"],
  "charge.dispute.closed": ["Dispute closed", ""], "customer.subscription.updated": ["Subscription changed", ""], "customer.subscription.deleted": ["Subscription ended", ""] };
export function timelineRow(e, zone) {
  const when = zonedText(e.at, zone, { time: true }).replace(/, [^,]+ time$/, "");
  if (e.source === "stripe") {
    const [what, tone] = STRIPE_WORDS[e.what] ?? [humanize(String(e.what ?? "").replace(/\./g, " ")) || "Stripe event", ""];
    return { what, by: e.by ?? "Stripe", when, tone };
  }
  return { what: actionLabel(e.what, e.entity), by: e.by ?? "", when, tone: "" };
}

// ---------- the card reminder ----------
export function reminderText(result, { last } = {}) {
  // zella_admin_card_reminder queues the email; the outbox delivers it later, so the words say queued (NN-11, UX-2)
  if (result?.queued === true) return `Queued. The business owner gets the "update your card" email from the email queue.${result.last_queued_text ? ` Last queued ${result.last_queued_text}.` : ""}`;
  if (result?.queued === false) return `Not queued: one was already queued today${result.last_queued_text ? `, ${result.last_queued_text}` : ""}. At most one a day.`;
  return `At most once a day.${last ? ` Last queued ${last}.` : ""}`;
}

// ---------- owner only costs (O3) ----------
const COST_NAMES = { voice_minute: "voice minutes", sms_part: "texts", email: "emails" };
export function costRows(c, zone) {
  const missing = (Array.isArray(c?.missing_costs) ? c.missing_costs : []).map((k) => COST_NAMES[k] ?? humanize(k));
  // a cost the server left out because a unit cost isn't entered is "Not set up" (the note names which); the margin
  // that depends on it is an empty value. Anything else missing is still "Not available".
  const unset = (v) => v == null && missing.length > 0;
  const rows = (Array.isArray(c?.periods) ? c.periods : []).map((p) => ({
    period: `${zonedText(p.from, zone)} to ${zonedText(p.to, zone)}`, paid: usdCents(p.paid_minor), cost: unset(p.cost_minor) ? NOT_SET_UP : usdCents(p.cost_minor),
    margin: unset(p.margin_minor) ? EMPTY : `${usdCents(p.margin_minor)}${p.margin_percent != null ? `, ${p.margin_percent}%` : ""}`,
  }));
  return { rows, note: missing.length ? `Not counted until the owner sets their cost: ${missing.join(", ")}.` : "" };
}

// ---------- the plan box in the band (review of #188) ----------
// a plan read that failed is said, with a retry; an unknown permission shows nothing (fail closed)
export function planInfoView(info) {
  if (!info) return { kind: "loading" };
  if (info.unavailable) return { kind: "unavailable" };
  if (info.denied) return { kind: "hidden" };
  if (info.stripe_managed === true) return { kind: "stripe" };
  // owner, 20 Dec 2026 (D-290): no admin plan change from this tab; before a subscription the plan is part of setup
  if (info.stripe_managed === false && info.can_edit === true) return { kind: "setup" };
  return { kind: "hidden" };
}

// ---------- extras paging: open and closed, each with its own "Show more" (review of #188) ----------
// the first page comes with the bill; later pages of each list (by offset, at most 100 a page, SCL-1) are added below it
export function extrasPaging(b, added = {}) {
  const part = (x, more) => {
    const shown = (Array.isArray(x?.items) ? x.items.length : 0) + (Array.isArray(more) ? more.length : 0);
    const total = Number(x?.total ?? shown);
    return { shown, total, more: total > shown };
  };
  return { open: part(b?.extras_open, added.open), closed: part(b?.extras_closed, added.closed) };
}
export const EXTRAS_PAGE = 100;
// the next page of one list: its offset is how many of that list are shown already
export function extrasPageArgs(businessId, which, b, added = {}) {
  return { p_business_id: businessId, p_limit: EXTRAS_PAGE, p_offset: extrasPaging(b, added)[which].shown };
}
