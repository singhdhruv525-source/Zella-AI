// Paid extra locations and numbers on the billing screens (owner decisions AA1, AA3, AA18, AA24, AA27, P9, MA4;
// docs/PAYMENTS_ARCHITECTURE.md §6.6a; sql/zella_location_number_billing.sql). Words only: every state, amount, date
// and "who may decide" comes from the server's answer (NN-6, ARC-2). The words match the billing emails E10 to E13
// (web/supabase/functions/_shared/businessEmails.js). Tested in web/tests/extraLines.test.mjs.
import { moneyText } from "./money.js";
import { INVOICE_STATUS } from "../admin/billingRecords.js";
import { DOCUMENT_KINDS } from "../emails/businessDocuments.js";

export const PAYMENTS_OFF = "Nothing is charged yet: payments are off.";
export const NOT_BUILT = "Not built yet";
export const NOT_AVAILABLE = "Not available";
// owner decision P9 (sql/zella_pack_90_days.sql): every pack ends 90 days after purchase; only plan minutes roll over
export const PACK_LIFETIME = "Packs last 90 days from purchase and never roll over.";

const cents = (v) => {
  if (v === null || v === undefined || (typeof v === "string" && !/^-?\d+$/.test(v.trim()))) return null;
  const n = Number(v);
  return Number.isSafeInteger(n) ? n : null;
};

// Integer cents in, "$39.00" out (BIL-7). A missing amount is "Not available", never $0.00.
export function usdCents(v) {
  const n = cents(v);
  return n === null ? NOT_AVAILABLE : moneyText(n, "USD");
}

// A time on the business's own clock, American style (AA21, AA27), written as the server's zella_business_time_text
// writes it: "Dec 3, 2026" or "Dec 3, 2026 at 2:40 PM, Chicago time". "" without a known zone or time.
export function zonedText(value, zone, { time = false } = {}) {
  if (!value || !zone) return "";
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) return "";
  try {
    const date = d.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: zone });
    if (!time) return date;
    const clock = d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", timeZone: zone }).replace(/\s+/g, " ");
    return `${date} at ${clock}, ${String(zone).split("/").pop().replace(/_/g, " ")} time`;
  } catch {
    return "";
  }
}

// The new monthly total if this line is added: the plan + the active extras + this line, all integer cents from the
// server. Any unknown part makes the total unknown (null), never a smaller number.
export function newMonthlyTotal(planMinor, extrasMinor, lineMinor) {
  const parts = [planMinor, extrasMinor, lineMinor].map(cents);
  return parts.includes(null) ? null : parts.reduce((a, b) => a + b, 0);
}

// Each reason code in plain words (PAYMENTS 6.6a point 5).
export function reasonWords(code, { payBy = "" } = {}) {
  if (!code) return "";
  switch (code) {
    case "PAYMENT_FAILED": return "The card was declined.";
    case "PAYMENT_NEEDS_ACTION": return "Your bank needs you to confirm the payment.";
    case "PAYMENT_NOT_COMPLETED": return "The payment was not completed.";
    case "STRIPE_REFUSED": return "Our payment provider couldn't prepare this charge.";
    case "NOT_PAID": return payBy ? `Nothing was added because it wasn't paid by ${payBy}.` : "Nothing was added because it wasn't paid in time.";
    case "CANCELLED_BY_OWNER": return "You canceled it. Nothing was added.";
    case "LATE_PAYMENT_REFUNDED": return "The payment arrived after it was canceled, so it was refunded. Nothing was added.";
    case "LOCATION_NOT_CREATED": return "The location couldn't be created, so the payment was refunded. Nothing was added.";
    default: return "Something went wrong with the payment. Nothing was added.";
  }
}

const safeUrl = (u) => (typeof u === "string" && /^https:\/\//.test(u) ? u : null);

// One line of zella_owner_extra_lines for the business owner's screen (CRM). ctx: { zone, paymentsLive, planMinor,
// extrasMinor } from the same read.
export function ownerLineView(item, ctx = {}) {
  const zone = ctx.zone;
  const payBy = zonedText(item.pay_by, zone);
  const endsOn = zonedText(item.ends_at, zone);
  const total = newMonthlyTotal(ctx.planMinor, ctx.extrasMinor, item.monthly_price_minor);
  const view = {
    id: item.line_id, what: item.what || (item.kind === "extra_location" ? "Extra location" : "Extra number"),
    confirm: false, label: "Status not known", tone: "", next: "",
    amountToday: usdCents(item.amount_today_minor),
    // the quote the owner sees (R3): sent back with the confirm, so a changed amount is refused, never charged
    quoteId: item.quote_id ?? null,
    monthly: `${usdCents(item.monthly_price_minor)} a month on each bill`,
    newTotal: total === null ? NOT_AVAILABLE : `${usdCents(total)} a month`,
    confirmBy: zonedText(item.confirm_by, zone, { time: true }) || NOT_AVAILABLE,
    payBy: payBy || NOT_AVAILABLE,
    actions: { confirm: item.can_confirm === true, refresh: item.can_refresh === true, retry: item.can_retry === true,
      payUrl: item.reason_code === "PAYMENT_NEEDS_ACTION" ? safeUrl(item.pay_url) : null, cancel: item.can_cancel === true },
  };
  const why = reasonWords(item.reason_code, { payBy });
  const set = (label, tone, next) => Object.assign(view, { label, tone, next });
  switch (item.stage) {
    case "waiting_for_approval": return set("Waiting for approval", "warning", "A person at Zella Voice reviews it. Nothing is charged until you confirm.");
    case "waiting_for_payment":
      if (item.status === "previewed" && view.actions.confirm) {
        view.confirm = true;
        return set("Please confirm a charge", "warning", "Nothing is charged until you confirm.");
      }
      if (item.status === "preview_expired" || item.status === "previewed") return set("Waiting for payment", "warning", "The amount expired. Get a new amount before you confirm.");
      if (item.status === "preparing") return set("Waiting for payment", "warning", "Getting the exact amount from our payment provider. Nothing is charged until you confirm.");
      if (item.status === "confirmed") return set("Waiting for payment", "accent", "Confirmed. We'll add it when the payment goes through.");
      if (item.status === "payment_failed") return set("Payment failed", "danger", `${why} Nothing was added.`);
      return set("Waiting for payment", "warning", "Get the amount to see the exact charge for today. Nothing is charged until you confirm.");
    case "active": return set("On your plan", "success", "On every monthly bill.");
    case "ending": return set(endsOn ? `Ends on ${endsOn}` : "Ending", "", `${endsOn ? `Ends on ${endsOn}.` : "Ends at the end of this billing period."} Nothing is refunded for the days left.`);
    case "ended": return set("Ended", "", "It is not on your bills any more.");
    case "cancelling": return set("Canceling, nothing added", "", why || "Nothing was added.");
    case "cancelled": return set("Canceled, nothing added", "", why || "Nothing was added.");
    case "dry_run": return set("Not added", "", "Approved while payments are off, so nothing was added or charged.");
    default: return view;
  }
}

const extraName = (name) => `Extra location: ${name ?? "Unnamed"}`;

// One row of zella_location_requests for the admin (the business's Billing tab). paymentsLive: zella_payments_live(),
// or null while unknown. The admin read has no payment steps, so an approved request says only what is known.
export function requestView(r, { paymentsLive = null } = {}) {
  const v = { id: r.id, what: extraName(r.name), price: `${usdCents(r.price_cents)} a month`, label: "Status not known", tone: "neutral", next: "" };
  const set = (label, tone, next) => Object.assign(v, { label, tone, next });
  switch (r.status) {
    case "requested": return set("Waiting for either Zella Voice owner", "warning", "Either Zella Voice owner approves or declines it. Nothing is charged.");
    case "approved":
      if (r.location_id) return set("Added", "success", "Paid. On every monthly bill. The location goes live after its own checks.");
      if (paymentsLive === false) return set("Not added: payments are off", "neutral", "The approval was recorded as a dry run. Nothing is added or charged.");
      if (paymentsLive === true) return set("Waiting for the business owner", "info", "The business owner must confirm the exact charge and pay it. It is added only when that invoice is paid; not paid within 7 days, nothing is added.");
      return set("Approved, not added yet", "info", "It is added only when the business owner confirms and pays.");
    case "rejected": return set("Declined", "neutral", "Nothing was added or charged.");
    case "expired": return set("Expired, nothing added", "neutral", "It wasn't decided or paid in time. Nothing is owed.");
    case "cancelled": return set("Canceled, nothing added", "neutral", "Nothing was added or charged.");
    default: return v;
  }
}

// One row of zella_extra_lines_requested (answered to the owner and the partner only, status requested).
export function numberRequestView(x) {
  return { id: x.line_id, what: x.what ?? "Extra number", price: `${usdCents(x.price_cents)} a month`, label: "Waiting for either Zella Voice owner", tone: "warning",
    next: "Either Zella Voice owner approves or declines it. Nothing is charged." };
}

// The server's own answer decides (AA1): can_decide, or for the approvers' numbers list, not their own request.
export function canDecide(item) {
  if (typeof item?.can_decide === "boolean") return item.can_decide;
  return item?.own_request === false;
}

export function whoMayAct(item) {
  if (canDecide(item)) return "";
  if (item?.own_request === true || item?.mine === true) return "You asked for this, so the other approver decides.";
  if (item?.status && item.status !== "requested") return "";
  return "Only a Zella Voice owner decides this.";
}

// An invoice's documents: Stripe's PDF and Stripe's invoice page (MA4: Stripe's PDF for invoices); our receipt or
// confirmation page (a signed, printable page) is not built yet, so it is null and the screen says so.
export function invoiceDocuments(inv) {
  return { pdf: safeUrl(inv?.invoice_pdf), page: safeUrl(inv?.hosted_invoice_url), receipt: null };
}

// The owner's confirm, retry, refresh and cancel refused by the server, in words (UX-10: what happened, nothing saved,
// what to do). null for anything else, so the caller shows its own friendly words.
const REFUSED = {
  PAYMENTS_NOT_LIVE: PAYMENTS_OFF,
  PREVIEW_EXPIRED: "The amount expired. Get a new amount, then confirm.",
  QUOTE_CHANGED: "The amount changed since this page loaded. Reload to see the new amount, then confirm.",
  AUTO_DEBIT_OFF: "Turn on automatic payment to add an extra.",
  REQUEST_EXPIRED: "The time to pay for this has passed. Ask for it again.",
  PLAN_CHANGE_OPEN: "A plan change is waiting. Finish or cancel it first.",
  LINE_CHANGE_OPEN: "Another extra is waiting for payment. Finish or cancel it first.",
  MFA_REQUIRED: "Sign in again with your verification code, then try again.",
  NOT_ALLOWED: "Only the business owner can do this.",
  BUSINESS_NOT_AVAILABLE: "Billing changes aren't possible while the account is paused or canceled.",
  INVALID_INPUT: "This can't be done in its current state. Reload to see where it is.",
  NOT_FOUND: "This charge wasn't found. Reload to see where it is.",
};
export function refusalWords(code) {
  const c = String(code ?? "").trim();
  return REFUSED[c] ? `${REFUSED[c]} Nothing changed.` : null;
}

// The owner's or the partner's approve or decline refused by the server, in words. null for anything else.
const DECISION_REFUSED = {
  OWN_REQUEST: "You asked for this, so the other approver decides.",
  APPROVER_REQUIRED: "Only a Zella Voice owner decides this, with two step sign in.",
  NOT_REQUESTED: "It was already decided. Reload to see where it is.",
  REQUEST_EXPIRED: "The request expired before a decision.",
  LOCATION_LIMIT_REACHED: "The plan allows no more locations.",
  LOCATIONS_NOT_ENABLED: "Locations aren't switched on for this business.",
  REASON_REQUIRED: "Give a short reason (at least 3 characters).",
  NOT_FOUND: "This request wasn't found. Reload to see where it is.",
};
export function decisionRefusal(code) {
  const c = String(code ?? "").trim();
  return DECISION_REFUSED[c] ? `${DECISION_REFUSED[c]} Nothing changed.` : null;
}

// ---------- the admin reads (sql/zella_billing_admin_reads.sql) ----------

// A reason code as the admin reads it (the business owner is "they", not "you").
function adminReasonWords(code) {
  switch (code) {
    case "PAYMENT_NEEDS_ACTION": return "The bank needs the business owner to confirm the payment.";
    case "CANCELLED_BY_OWNER": return "The business owner canceled it. Nothing was added.";
    case "STRIPE_REFUSED": return "Stripe refused to prepare this charge.";
    default: return reasonWords(code);
  }
}

// One paid extra of zella_admin_business_billing.requests, in words, with what happens next.
export function adminRequestView(r, zone = null) {
  const payBy = zonedText(r.pay_by, zone);
  const endsOn = zonedText(r.ends_at, zone);
  const v = { what: r.what ?? (r.kind === "extra_location" ? "Extra location" : "Extra number"), price: `${usdCents(r.price_minor)} a month`,
    label: "Status not known", tone: "neutral", next: "" };
  const set = (label, tone, next) => Object.assign(v, { label, tone, next });
  const why = adminReasonWords(r.reason_code);
  switch (r.state) {
    case "requested": return set("Waiting for either Zella Voice owner", "warning", "Either Zella Voice owner approves or declines it. Nothing is charged.");
    case "waiting_for_confirm": return set("Waiting for the business owner to confirm", "info", "The business owner confirms Stripe's exact amount in Billing settings. Nothing is charged until then.");
    case "waiting_for_payment": return set("Waiting for payment", "info", `Added only when its invoice is paid.${payBy ? ` Not paid by ${payBy}, nothing is added.` : ""}`);
    case "failed": return set("Payment failed", "danger", `${why || "The payment failed."} Nothing was added.`);
    case "added": return set(endsOn ? `Added, ends on ${endsOn}` : "Added", "success", endsOn ? `Ends on ${endsOn}. Nothing is refunded for the days left.` : "On every monthly bill.");
    case "expired": return set("Expired, nothing added", "neutral", "It wasn't decided or paid in time. Nothing is owed.");
    case "declined": return set("Declined", "neutral", "Nothing was added or charged.");
    case "cancelled": return set("Canceled, nothing added", "neutral", why || "Nothing was added or charged.");
    case "dry_run": return set("Not added: payments were off", "neutral", "Approved while payments were off, so nothing was added or charged.");
    default: return v;
  }
}

// One extra line on the monthly bill (zella_admin_business_billing.lines): the server's quantity, price and total.
export function billLineWords(l) {
  const n = Number(l.quantity ?? 0), e = Number(l.ending ?? 0);
  return { what: l.label ?? "Extra", detail: `${n} × ${usdCents(l.unit_price_minor)} a month${e > 0 ? `, ${e} ${e === 1 ? "ends" : "end"} at the period end` : ""}`,
    total: `${usdCents(l.line_total_minor)} a month` };
}

// The Payments list's states (zella_admin_billing_payments), for its filter: the two paid extra states, then the invoice states.
export const PAYMENT_STATES = [["waiting_for_payment", "Waiting for payment"], ["expired_nothing_added", "Expired, nothing added"],
  ...Object.entries(INVOICE_STATUS).map(([k, [label]]) => [k, label])];
const PAYMENT_TONE = { waiting_for_payment: "info", expired_nothing_added: "neutral" };

// One item of the Payments list: an invoice with its lines, or a paid extra waiting for payment or expired.
export function paymentItemView(x) {
  const state = PAYMENT_STATES.find(([k]) => k === x.state);
  const label = state ? state[1] : "Status not known";
  const tone = PAYMENT_TONE[x.state] ?? INVOICE_STATUS[x.state]?.[1] ?? "neutral";
  if (x.kind === "extra_line") {
    return { what: x.what ?? "Paid extra", label, tone, amount: usdCents(x.total_minor), lines: [`${usdCents(x.monthly_minor)} a month once added`] };
  }
  const lines = (Array.isArray(x.lines) ? x.lines : []).map((l) => `${l?.description || "Line"}${Number(l?.quantity) > 1 ? ` × ${l.quantity}` : ""}: ${usdCents(l?.amount)}`);
  return { what: x.number ? `Invoice ${x.number}` : "Invoice (draft)", label, tone, amount: usdCents(x.total_minor), lines };
}

// Our own documents (sql/zella_email_documents.sql): the shared kind label and the reference.
export function documentTitle(d) {
  return `${DOCUMENT_KINDS[d?.kind] ?? "Document"} ${d?.ref ?? ""}`.trim();
}
