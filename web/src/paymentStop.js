import { formatDate } from "./lib/format.js";

// The failed payment stop (sql/zella_payment_stop_automations.sql, R12d). While a business is paused for a failed plan
// payment, its texts, emails, callbacks and follow-up calls are skipped with the outcome message_only. Such an item
// skipped since the pause started reads "Paused: plan payment needed"; every other message_only skip keeps today's
// words (UX-1, AUT-4). The state comes from zella_payment_stop_state; when it can't be read, nothing is claimed.
export const PAYMENT_PAUSED = "Paused: plan payment needed";

export function pausedForPayment(item, stop) {
  if (item?.outcome !== "message_only" || !stop?.paused || !stop.since) return false;
  // a callback skipped by the stop has no completed_at: its last change stands for the skip time only while it still
  // needs a person (CodeAnt on #887); once staff pick it up, assign or reschedule it, updated_at is their change
  const at = item.completed_at ?? (item.status === "needs_review" ? item.updated_at : null);
  return Boolean(at) && new Date(at).getTime() >= new Date(stop.since).getTime();
}

// { paused, since }; { unknown: true } when it can't be read, kept apart from a confirmed "not paused" (CodeAnt design
// review on #682): then no item is labeled as paused for payment, and a message_only skip never reads "Done"
// The state function not installed yet (the SQL not applied) means no stop can be enforced: a confirmed "not paused",
// never unknown (reviewer P2 on #702). One list, shared with the shell's read of the stop.
// The stop read turned off (the development preview, usePaymentStop(..., false)): never answered, so nothing is claimed
// from it; the receptionist shows its plain state and no banner shows (reviewer P3 on #683)
export const PAYMENT_STOP_READ_OFF = Object.freeze({ paused: false, since: null, readOff: true });
export const PAYMENT_STOP_NOT_INSTALLED = new Set(["PGRST202", "42883"]);
export async function loadPaymentStop(client, businessId) {
  try {
    const { data, error } = await client.rpc("zella_payment_stop_state", { p_business: businessId });
    if (error) return PAYMENT_STOP_NOT_INSTALLED.has(error.code) ? { paused: false, since: null } : { unknown: true };
    return data ?? { unknown: true };
  } catch {
    return { unknown: true };
  }
}

// a message_only skip whose cause can't be known (the state couldn't be read): "Not sent", true whether or not it was
// paused for payment (coordinator's wording A, 9 Dec 2026)
export const NOT_SENT = "Not sent";

// the status pill [words, tone] the payment stop decides for an item, or null for today's words
export function paymentStopStatus(item, stop) {
  if (pausedForPayment(item, stop)) return [PAYMENT_PAUSED, "warning"];
  if (stop?.unknown && item?.outcome === "message_only") return [NOT_SENT, ""];
  return null;
}

// R12e: the banner while the stop is enforced (zella_payment_stop_state answers paused only while payment_stop_live is
// on, D-125; nothing is shown while it is off). Owners get Pay now, which opens Billing and subscription, Invoices and
// payments (the existing pay path). Admins get the same words and are told an owner pays: the pay page is the owner's
// (TEN-9; main session, 5 Dec 2026). Managers, staff and viewers get a short notice with no money details (TEN-9): an
// owner can turn it back on. Owner decision D-271 (9 Dec 2026, "Pay now for owners only"); a failed read never shows
// Pay now.
// the reason a write control is hidden, in the banner and on the pages that hide them (Calendar, Tables)
// most things, never "nothing": opt outs, billing, support and exports stay open (D-132; CodeAnt on #683)
export const PAYMENT_STOP_READ_ONLY = "Until then you can look at everything, but most things can't be added or changed.";
const CHECK_FAILED = "We couldn't check the payment status.";
const OUT_OF_DATE = "We couldn't check the payment status just now, so this may be out of date.";
// stop: null before the first answer (nothing shown); unknown: no answer could be read; stale: the last answer, kept
// after a failed read. A failed read never reads as "not paused" (CodeAnt on #683): with no paused answer to keep it is
// a neutral notice with Try again, and it never hides a write control by itself (those follow paused only).
export function paymentStopBanner(role, stop) {
  if (!stop) return null;
  if (!stop.paused) {
    return stop.unknown || stop.stale
      ? { kicker: "", title: CHECK_FAILED, body: "", action: null, page: null, tone: "neutral", retry: true }
      : null;
  }
  const mark = stop.stale ? { stale: OUT_OF_DATE, retry: true } : {};
  // D-137 as changed by D-218 (owner, 20 Dec 2026): with automatic payment off, the renewal wasn't completed by the
  // renewal date. Prepaid, with no separate plan bill, so never "bill" and never a failed payment (NN-11); the owner's
  // one action opens the renewal checkout (settings/billing/renew), never Invoices. The reason comes only to owners and
  // admins (D-152); everyone else gets the short notice below.
  if ((role === "owner" || role === "admin") && stop.reason === "renewal_unpaid") {
    const on = stop.since ? ` on ${formatDate(stop.since)}` : "";
    return {
      kicker: "Action needed",
      title: "Your plan renewal wasn't paid. Calls are being forwarded to your own phone.",
      body: `Your AI receptionist stopped answering${on} and automations are paused. `
        + (role === "owner" ? "Renew your plan to turn it back on. " : "")
        + `${PAYMENT_STOP_READ_ONLY} Opt outs, billing, support and exports still work.`
        + (role === "admin" ? " An owner can renew the plan on the Billing page." : ""),
      // owners only, and only on a fresh answer (D-271)
      action: role === "owner" && !stop.stale ? "Renew plan" : null,
      page: role === "owner" && !stop.stale ? "settings/billing/renew" : null,
      ...mark,
    };
  }
  if (role === "owner" || role === "admin") {
    return {
      kicker: "Action needed",
      title: "Your plan payment failed. Calls are being forwarded to your own phone.",
      body: `Your AI receptionist has stopped answering and automations are paused until the payment is made. ${PAYMENT_STOP_READ_ONLY} Opt outs, billing, support and exports still work.`
        + (role === "admin" ? " An owner can pay on the Billing page." : ""),
      // Pay now for owners only, and only on a fresh answer: a failed read never offers it (D-271)
      action: role === "owner" && !stop.stale ? "Pay now" : null,
      page: role === "owner" && !stop.stale ? "settings/billing/invoices" : null,
      ...mark,
    };
  }
  return {
    kicker: "Service paused",
    title: "Calls are being forwarded to the business's own phone.",
    // no money or billing words for these roles (TEN-9, D-152; CodeAnt on #683)
    body: `The AI receptionist and automations are paused. An owner can turn it back on. ${PAYMENT_STOP_READ_ONLY}`,
    action: null,
    page: null,
    ...mark,
  };
}

// The next state from one read of zella_payment_stop_state ({ data, error }). A passing failure keeps the last answer
// marked out of date (never "all good" on a failure, UX-1); never known is unknown. The function not installed yet means
// no stop can be enforced.
export function nextPaymentStop(prev, { data, error } = {}) {
  if (error && PAYMENT_STOP_NOT_INSTALLED.has(error.code)) return { paused: false, since: null };
  // a failure, or an answer with no data (no answer, as loadPaymentStop treats it; CodeAnt on #888): the last answer,
  // marked out of date; with none, unknown (CodeAnt on #683)
  if (error || data == null) return prev ? { ...prev, stale: true } : { paused: false, since: null, unknown: true };
  return data;
}
