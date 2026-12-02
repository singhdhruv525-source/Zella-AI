// The business Billing tab (owner decisions MA5, AA37; docs/admin billing tab mock-up): the words for each section,
// from the server's own answers (zella_billing_overview, zella_admin_business_billing, zella_admin_billing_payments).
// Nothing here adds money or decides anything (NN-6, DB-11): totals are the server's, states are the server's, and a
// fact no read gives yet says "Not built yet" (NN-11). Tested in web/tests/billingTab.test.mjs.
import { adminRequestView, usdCents, whoMayAct, zonedText, canDecide } from "../lib/extraLines.js";
import { INVOICE_STATUS } from "../admin/billingRecords.js";
import { humanize } from "../copy/labels.js";

export const NOT_BUILT = "Not built yet";
export const SECTION_ERROR = "This part didn't load. Nothing changed.";
export const STAGES = ["Paid up", "Payment failed", "Read only", "Paused"];

const num = (n) => Number(n ?? 0).toLocaleString("en-US");
const safeUrl = (u) => (typeof u === "string" && /^https:\/\//.test(u) ? u : null);
const tierName = (t) => (t ? humanize(t) : "");

// The standing word (BIL-6 words, AA37) from the subscription's status. The dates of the next stages (read only at 3
// days unpaid, paused at 5, P2) need the extended billing read, so they say so instead of being guessed.
export function standingView(overview, zone) {
  const s = overview?.subscription ?? null;
  const v = (word, tone, stage, text) => ({ word, tone, stage, text });
  if (!s) return v("New business", "neutral", -1, "Nothing is billed yet. Billing starts when it goes live and its first payment is taken.");
  switch (s.status) {
    case "active": case "renewal_due": return v("Paid up", "success", 0, "Every bill is paid.");
    case "past_due": case "grace_period":
      return v("Payment failed", "danger", 1, `A bill is unpaid. It goes read only at 3 days unpaid and pauses at 5. The dates: ${NOT_BUILT}.`);
    case "paused_nonpayment": return v("Paused", "danger", 3, "Answering is paused because a bill is unpaid. It resumes when the bill is paid.");
    case "suspended_dispute": return v("Paused", "danger", 3, "Service is suspended while a dispute is open.");
    case "cancelled": case "expired": return v("Canceled", "neutral", -1, "The subscription ended. Nothing more is billed.");
    case "trial": {
      const end = zonedText(s.trial_end_at, zone);
      return v("Free trial", "info", -1, end ? `The free trial ends ${end}. Nothing is charged before then.` : "On a free trial. Nothing is charged yet.");
    }
    case "pending_payment": case "none": return v("New business", "neutral", -1, "Nothing is billed yet. Billing starts when it goes live and its first payment is taken.");
    default: return v("Status not known", "neutral", -1, "The billing status isn't one this page knows.");
  }
}

const askedBy = { platform_admin: "a platform admin", business_owner: "the business owner" };

// Needs attention: problems (unpaid bills from the Payments read, no card, a Stripe price that differs), what the
// owner or the partner decides (AA1, the server's can_decide), and what waits on the business.
export function attentionView({ bill, owed = [], zone }) {
  const problems = [];
  for (const i of owed) {
    const date = zonedText(i.at, zone);
    if (i.state === "payment_failed") problems.push({ key: `i:${i.id}`, tone: "danger", icon: "credit_card", title: `Bill ${i.number ?? ""} declined: ${usdCents(i.total_minor)}`.replace("  ", " "), text: `Stripe declined the payment${date ? ` on ${date}` : ""}.` });
    else if (i.state === "open") problems.push({ key: `i:${i.id}`, tone: "warning", icon: "receipt_long", title: `Bill ${i.number ?? ""} not paid yet: ${usdCents(i.total_minor)}`.replace("  ", " "), text: `Billed${date ? ` ${date}` : ""}, not paid yet.` });
  }
  if (bill?.card && bill.card.has_card === false) problems.push({ key: "card", tone: "warning", icon: "credit_card", title: "No card on file", text: "The business owner adds a card in Billing settings. Stripe can't take the next bill without one." });
  const p = bill?.plan;
  if (p && p.stripe_price_minor != null && p.price_minor != null && Number(p.stripe_price_minor) !== Number(p.price_minor)) {
    problems.push({ key: "stripe", tone: "warning", icon: "sync_problem", title: "Stripe bills a different plan price",
      text: `Stripe bills ${usdCents(p.stripe_price_minor)} a month; the saved plan is ${usdCents(p.price_minor)}.` });
  }
  const reqs = Array.isArray(bill?.requests) ? bill.requests : [];
  const decide = reqs.filter((r) => r.state === "requested").map((r) => {
    const date = zonedText(r.requested_at, zone);
    const raw = { ...r, status: "requested" };
    return { key: r.line_id ?? r.request_id, raw, kind: r.kind, title: `${r.what}: ${usdCents(r.price_minor)} a month`,
      asked: `Asked${date ? ` ${date}` : ""}${askedBy[r.requested_as] ? ` by ${askedBy[r.requested_as]}` : ""}`,
      canDecide: canDecide(raw), who: whoMayAct(raw) };
  });
  const waiting = reqs.filter((r) => ["waiting_for_confirm", "waiting_for_payment", "failed"].includes(r.state)).map((r) => {
    const v = adminRequestView(r, zone);
    const title = r.state === "waiting_for_confirm" && r.amount_today_minor != null ? `${r.what}, ${usdCents(r.amount_today_minor)} to confirm`
      : r.state === "failed" ? `${r.what}: payment failed` : `${r.what}: waiting for payment`;
    return { key: r.line_id ?? r.request_id, title, text: v.next, label: v.label, tone: v.tone };
  });
  return { problems, decide, waiting, count: problems.length + decide.length + waiting.length };
}

// The monthly bill as the server sent it: the plan, each extra line with its quantity, and the server's total.
export function billView(bill) {
  const p = bill?.plan;
  const lines = [p ? { icon: "star", title: `${tierName(p.tier)} plan`, amount: usdCents(p.price_minor), note: `${p.interval === "yearly" ? "Yearly" : "Monthly"}, version ${p.version}` }
    : { icon: "star", title: "No plan saved yet", amount: "", note: "A billing admin saves one in Plan and pricing." }];
  let ending = 0;
  for (const l of Array.isArray(bill?.lines) ? bill.lines : []) {
    const n = Number(l.quantity ?? 0), e = Number(l.ending ?? 0);
    ending += e;
    lines.push({ icon: l.kind === "extra_location" ? "location_on" : "call", title: l.label ?? "Extra", amount: usdCents(l.line_total_minor),
      note: `${n} × ${usdCents(l.unit_price_minor)} a month${e > 0 ? `, ${e} ${e === 1 ? "ends" : "end"} at the period end` : ""}` });
  }
  const endingKinds = (Array.isArray(bill?.lines) ? bill.lines : []).filter((l) => Number(l.ending) > 0)
    .map((l) => `${l.ending} ${String(l.label ?? "extra").toLowerCase()}${Number(l.ending) === 1 ? "" : "s"}`);
  const stripe = !p ? "" : p.stripe_price_minor == null ? "Not linked to a Stripe price yet."
    : Number(p.stripe_price_minor) === Number(p.price_minor) ? "Stripe bills the plan at the saved price." : `Stripe bills ${usdCents(p.stripe_price_minor)}, not the saved ${usdCents(p.price_minor)}.`;
  return { lines, total: usdCents(bill?.monthly_total_minor), stripe, stripeTone: p && p.stripe_price_minor != null && Number(p.stripe_price_minor) === Number(p.price_minor) ? "ok" : "warn",
    endingNote: ending ? `${endingKinds.join(" and ")} ${ending === 1 ? "ends" : "end"} at the period end.` : "" };
}

const KIND = { rollover: "Carried over", buffer: "Reminder buffer" };
const RES = [["minutes", "Minutes"], ["texts", "Texts"], ["emails", "Emails"]];

// Usage this period: each resource's buckets in the order they are used (rollover, plan, packs, buffer), from the
// server's balances. The 80% mark sits on the plan bar, where the owner gets a usage alert (BIL-5).
export function usageView(overview, zone) {
  const per = overview?.period;
  const period = per ? `${zonedText(per.from, zone)} to ${zonedText(per.to, zone)}, ${per.days_left} ${per.days_left === 1 ? "day" : "days"} left`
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

// The packs this period, from the server's pack buckets (each lasts 90 days from purchase, P9).
export function packRows(overview, zone) {
  return (Array.isArray(overview?.balances) ? overview.balances : []).filter((b) => b.kind === "pack").map((b) => ({
    label: `${num(b.granted)} ${b.resource}`, note: `${num(b.used)} used, ${num(b.remaining)} left`, expires: b.expires_at ? `Expires ${zonedText(b.expires_at, zone)}` : "No end date",
  }));
}

export function autoReloadText(overview, resource) {
  const a = (Array.isArray(overview?.auto_reload) ? overview.auto_reload : []).find((x) => x.resource === resource);
  if (!a?.enabled) return "Off";
  const pack = (Array.isArray(overview?.packs) ? overview.packs : []).find((p) => p.code === a.pack);
  return `On: buys ${pack ? `${num(pack.quantity)} ${resource} for ${usdCents(pack.price_cents)}` : "a pack"} when ${num(a.threshold)} are left, up to ${usdCents(a.monthly_cap_cents)} a month.`;
}

const REASON = { subscription_cycle: "Monthly bill", subscription_create: "First bill", subscription_update: "Plan or extras change", manual: "Manual invoice" };
const ITEM_STATE = { waiting_for_payment: ["Waiting for payment", "info"], expired_nothing_added: ["Expired, nothing added", "neutral"] };

// One row of zella_admin_billing_payments for this business: an invoice, or a paid extra waiting or expired.
export function invoiceRow(x, zone) {
  const [status, tone] = ITEM_STATE[x.state] ?? INVOICE_STATUS[x.state] ?? ["Status not known", "neutral"];
  const docs = [];
  const page = safeUrl(x.hosted_invoice_url);
  if (page) docs.push({ label: "Stripe invoice", url: page });
  const unpaid = x.kind === "invoice" && ["open", "payment_failed", "uncollectible"].includes(x.state);
  return {
    key: `${x.kind}:${x.id}`, what: x.kind === "extra_line" ? x.what ?? "Paid extra" : REASON[x.billing_reason] ?? "Invoice",
    ref: x.kind === "invoice" ? x.number ?? "Draft" : "", date: zonedText(x.at, zone) || "Not available", status, tone,
    amount: usdCents(x.total_minor), paid: unpaid ? `${usdCents(x.amount_paid_minor ?? 0)} paid` : "", docs,
  };
}

const OPEN = ["requested", "waiting_for_confirm", "waiting_for_payment", "failed"];
export function extrasSplit(requests, zone) {
  const all = (Array.isArray(requests) ? requests : []).map((r) => ({ key: r.line_id ?? r.request_id, kind: r.kind, state: r.state, ...adminRequestView(r, zone) }));
  return { open: all.filter((x) => OPEN.includes(x.state)), closed: all.filter((x) => !OPEN.includes(x.state)) };
}
