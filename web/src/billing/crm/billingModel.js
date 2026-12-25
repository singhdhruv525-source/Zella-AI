// The Billing page's rules (D-379; the owner approved the design on 25 Dec 2026): which tabs a person has, and what the server's answers become on screen. No screen code,
// so every rule is tested without a browser (web/tests/billingPage.test.mjs). The database decides who may read and change what (NN-6); these only decide what is shown.
import { tierLabel } from "../../lib/tiers.js";

export const BILLING_PAGES = ["billing", "money"];
const WORK = ["owner", "admin", "manager", "staff"];
// Plan and usage is the owner's alone (TEN-9: zella_billing_overview answers nobody else in the business). Customer payments are for whoever works with money.
// pages: the page keys this person's menu holds (navConfig.js), so a tab never shows for a page the menu refused.
export const tabsFor = (pages) => [["billing", "Plan and usage"], ["money", "Customer payments"]].filter(([k]) => pages.includes(k));
export const mayRecordPayments = (role) => ["owner", "admin", "manager"].includes(role);
export const mayRefund = (role) => ["owner", "admin"].includes(role);
export const mayAddCharges = (role) => WORK.includes(role);

const RES = { minutes: ["Minutes", "minutes", "call", "info"], texts: ["Texts", "texts", "sms", "warning"], emails: ["Emails", "emails", "mail", "success"] };
export const RESOURCES = Object.keys(RES);
export const resourceWords = (r) => ({ title: RES[r][0], unit: RES[r][1], icon: RES[r][2], tint: RES[r][3] });
// a number the server sent, or null: nothing, an empty text and words are never read as 0
const whole = (n) => (n === null || n === undefined || n === "" || typeof n === "boolean" || !Number.isFinite(Number(n)) ? null : Number(n));
export const count = (n) => (whole(n) == null ? "–" : whole(n).toLocaleString("en-US", { maximumFractionDigits: 1 }));
// US dollars from integer cents, exactly; a missing amount is a dash, never $0 (UX-1)
export const usd = (cents, { always = false } = {}) => (whole(cents) == null ? "–"
  : `${cents < 0 ? "-" : ""}$${(Math.abs(cents) / 100).toLocaleString("en-US", { minimumFractionDigits: always || cents % 100 ? 2 : 0, maximumFractionDigits: 2 })}`);

// One usage card: what is left of what, how full the bar is, and the warning at 80% and 100% (the same lines as the notices, usageBanner.js)
export function usageCard(resource, u) {
  const w = resourceWords(resource);
  if (!u?.configured) return { ...w, ready: false, note: "Starts with your first billing period." };
  const used = whole(u.used) ?? 0, included = whole(u.included) ?? 0, left = Math.max(0, whole(u.remaining) ?? included - used), over = whole(u.over) ?? 0;
  const percent = included > 0 ? Math.min(100, Math.round((used / included) * 100)) : 0;
  const out = included > 0 && used >= included;
  return { ...w, ready: true, left, included, used, over, percent, tint: out ? "danger" : w.tint,
    badge: out ? ["danger", "Used up"] : percent >= 80 ? ["warning", `${percent}% used`] : null };
}

// Where the minutes (or texts, or emails) left come from, in the order they are used: rolled over, the plan, then packs by their end date.
// The reminder buffer is the server's reserve for booking reminders and is not the business's to spend, so it is left out.
const KIND_ORDER = { rollover: 0, plan: 1, pack: 2 };
export function sources(overview, resource, dayOf = (v) => v) {
  const rows = (Array.isArray(overview?.balances) ? overview.balances : []).filter((b) => b?.resource === resource && b.kind in KIND_ORDER)
    .map((b) => ({ kind: b.kind, left: Math.max(0, whole(b.remaining) ?? 0), granted: whole(b.granted) ?? 0, expires: b.expires_at ?? null, pack: b.pack ?? null }))
    .sort((a, b) => KIND_ORDER[a.kind] - KIND_ORDER[b.kind] || String(a.expires ?? "").localeCompare(String(b.expires ?? "")));
  const tints = { rollover: "ink", plan: "info", pack: "coral" };
  return rows.map((r) => ({ ...r, tint: tints[r.kind],
    label: r.kind === "rollover" ? "Rolled over" : r.kind === "plan" ? `${tierLabel(overview?.plan?.tier) || "Your"} plan` : `Pack of ${count(r.granted)}`,
    note: r.kind === "rollover" ? "Used first" : r.expires ? `${r.kind === "plan" ? "Renews" : "Expires"} ${dayOf(r.expires)}` : "" }));
}

// "At 26 a day, your minutes last about 15 days. This period has 16 days left." Said only when there is something to go on: at least 3 days counted and some use.
export function pace(days, left, daysLeft, unit = "minutes") {
  const list = (Array.isArray(days) ? days : []).map((d) => whole(d?.[unit]) ?? 0);
  if (list.length < 3 || whole(left) == null) return null;
  const average = list.reduce((a, b) => a + b, 0) / list.length;
  if (!(average > 0)) return null;
  const last = Math.floor(left / average), perDay = Math.round(average);
  const period = whole(daysLeft) == null ? "" : ` This period has ${count(daysLeft)} ${daysLeft === 1 ? "day" : "days"} left.`;
  return { perDay, last, short: whole(daysLeft) != null && last < daysLeft,
    text: left <= 0 ? `Your ${unit} are used up.${period}` : `At ${count(Math.max(1, perDay))} a day, your ${unit} last about ${count(last)} ${last === 1 ? "day" : "days"}.${period}` };
}

// The plan card: the name, its status in words and what the line under the price says
const SUB = { active: ["success", "Active"], trial: ["info", "Free trial"], past_due: ["danger", "Payment overdue"], canceled: ["plain", "Canceled"], cancelled: ["plain", "Canceled"], paused_nonpayment: ["danger", "Paused"] };
export function planCard(overview, dayOf = (v) => v) {
  const p = overview?.plan, s = overview?.subscription;
  if (!p) return null;
  const [tone, label] = !s ? ["plain", "Not started"] : SUB[s.status] ?? ["warning", String(s.status).replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase())];
  const overdue = s?.status === "past_due" || s?.status === "paused_nonpayment";
  return { name: `${tierLabel(p.tier) || "Your"} plan`, price: usd(p.price_cents), per: p.billing_interval === "yearly" ? "a year" : "a month", tone, label, overdue,
    // a date is promised only when the server has one, and never as a deadline once it has passed (UX-1)
    line: !s ? "Your first payment starts it." : s.status === "trial" && s.trial_end_at ? `Free until ${dayOf(s.trial_end_at)}`
      : overdue ? "Payment is due now." : s.current_period_end ? `Next payment on ${dayOf(s.current_period_end)}` : "" };
}

// Zella Voice's own invoices: the status in words, and which one can be paid here
const INVOICE = { paid: ["success", "Paid"], open: ["info", "Open"], payment_failed: ["danger", "Payment failed"], void: ["plain", "Canceled"], uncollectible: ["warning", "Not collected"] };
export function invoiceRows(invoices, descriptions, dayOf = (v) => v) {
  const words = new Map((Array.isArray(descriptions) ? descriptions : []).map((d) => [d.id, d.description]));
  return (Array.isArray(invoices) ? invoices : []).map((i) => { const [tone, label] = INVOICE[i.status] ?? ["plain", String(i.status ?? "")];
    return { id: i.id, number: i.number || "–", date: dayOf(i.created_at), description: words.get(i.id) || "–", tone, label, amount: usd(i.total_minor, { always: true }), payable: i.payable === true, pdf: safeLink(i.invoice_pdf) }; });
}
// only Stripe's own https addresses are ever opened from an invoice row
export const safeLink = (url) => (typeof url === "string" && /^https:\/\/[a-z0-9.-]+\.stripe\.com\//i.test(url) ? url : null);
// the bill that failed, for the notice at the top: the newest invoice whose payment failed
export const failedInvoice = (invoices) => (Array.isArray(invoices) ? invoices : []).find((i) => i.status === "payment_failed" && whole(i.amount_due_minor) > 0) ?? null;

// Automatic top up, one row for each kind: on or off, what it buys and when, and how much of its monthly limit this month's automatic packs used.
// bought: overview.packs_bought (the last purchases the server lists); only automatic ones of this calendar month, in the business's zone, count.
export function topUps(overview, { monthOf = () => "", now = null } = {}) {
  const packs = Array.isArray(overview?.packs) ? overview.packs : [], saved = Array.isArray(overview?.auto_reload) ? overview.auto_reload : [];
  const bought = Array.isArray(overview?.packs_bought) ? overview.packs_bought : null, month = now ? monthOf(now) : "";
  return RESOURCES.map((r) => { const s = saved.find((a) => a?.resource === r), pack = packs.find((p) => p.code === s?.pack), w = resourceWords(r), on = Boolean(s?.enabled && pack);
    const spent = on && bought && month ? bought.filter((b) => b?.source === "auto_reload" && b.resource === r && monthOf(b.bought_at) === month).reduce((n, b) => n + (whole(b.price_minor) ?? 0), 0) : null;
    return { resource: r, ...w, on, pack: pack ?? null, threshold: s?.threshold ?? null, cap: s?.monthly_cap_cents ?? null, spent,
      note: on ? `At ${count(s.threshold)} left, buys ${count(pack.quantity)} for ${usd(pack.price_cents)}` : "No automatic top up", canOffer: packs.some((p) => p.resource === r) }; });
}

/* ---------- Customer payments ---------- */
export const KINDS = [["invoice", "Invoice"], ["estimate", "Estimate"], ["deposit", "Deposit"], ["no_show_fee", "No show fee"], ["gift_card", "Gift card"]];
export const KIND_LABEL = Object.fromEntries(KINDS);
export const METHODS = [["cash", "Cash"], ["card_terminal", "Card terminal"], ["bank_transfer", "Bank transfer"], ["check", "Check"], ["other", "Other"]];
export const METHOD_LABEL = { ...Object.fromEntries(METHODS), gift_card: "Gift card", provider: "Payment provider" };
const CHARGE = { proposed: ["plain", "Proposed"], accepted: ["success", "Accepted"], declined: ["plain", "Declined"], open: ["warning", "Unpaid"], partially_paid: ["info", "Part paid"], paid: ["success", "Paid"], refunded: ["plain", "Refunded"], void: ["plain", "Void"] };
// "Overdue" isn't stored: it is an unpaid or part paid charge whose due date is before the business's own today
export function chargeStatus(c, today) {
  const late = ["open", "partially_paid"].includes(c?.status) && c.kind !== "gift_card" && c.due_on && today && String(c.due_on) < String(today);
  if (late) return ["danger", "Overdue"];
  return CHARGE[c?.status] ?? ["plain", String(c?.status ?? "")];
}
export const FILTERS = [["all", "All"], ["unpaid", "Unpaid"], ["overdue", "Overdue"], ["estimates", "Estimates"], ["paid", "Paid"]];
// What a filter asks the database for: { status: [...], kind, dueBefore }. The page sends exactly this, so the count and the pages are the database's
export function filterQuery(filter, today) {
  if (filter === "unpaid") return { status: ["open", "partially_paid"], notKind: "gift_card" };
  if (filter === "overdue") return { status: ["open", "partially_paid"], notKind: "gift_card", dueBefore: today };
  if (filter === "estimates") return { kind: "estimate" };
  if (filter === "paid") return { status: ["paid"] };
  return {};
}
const AGE = { not_due: ["info", "Not due yet"], "1_7": ["warning", "1 to 7 days overdue"], "8_30": ["danger", "8 to 30 days overdue"], over_30: ["ink", "Over 30 days overdue"] };
export function aging(summary, money) {
  const got = new Map((Array.isArray(summary?.aging) ? summary.aging : []).map((a) => [a.bucket, a]));
  return Object.entries(AGE).map(([k, [tint, label]]) => { const a = got.get(k), n = whole(a?.count) ?? 0;
    return { bucket: k, tint: n ? tint : "plain", label, minor: whole(a?.minor) ?? 0, amount: money(whole(a?.minor) ?? 0), note: n ? `${count(n)} ${n === 1 ? "item" : "items"}` : "None" }; });
}
export function methodParts(summary, money) {
  const tints = ["info", "success", "warning", "coral", "ink", "plain"];
  const rows = (Array.isArray(summary?.methods) ? summary.methods : []).filter((m) => whole(m?.minor) > 0).sort((a, b) => b.minor - a.minor);
  const total = rows.reduce((n, m) => n + m.minor, 0);
  return rows.map((m, i) => ({ key: m.method, label: METHOD_LABEL[m.method] ?? "Other", minor: m.minor, tint: tints[Math.min(i, tints.length - 1)], amount: money(m.minor), share: total ? `${Math.round((m.minor / total) * 100)}%` : "" }));
}
// "12.5% more than November": only with a month to compare with (never a percentage of nothing)
export function monthChange(thisMinor, lastMinor, lastName) {
  const a = whole(thisMinor), b = whole(lastMinor);
  if (a == null || b == null || b <= 0) return null;
  const pct = Math.round(((a - b) / b) * 1000) / 10;
  return pct === 0 ? { up: true, strong: "The same", rest: ` as ${lastName}` } : { up: pct > 0, strong: `${Math.abs(pct).toLocaleString("en-US")}% ${pct > 0 ? "more" : "less"}`, rest: ` than ${lastName}` };
}
