// The failed payment stop (sql/zella_payment_stop_automations.sql, R12d). While a business is paused for a failed plan
// payment, its texts, emails, callbacks and follow-up calls are skipped with the outcome message_only. Such an item
// skipped since the pause started reads "Paused: plan payment needed"; every other message_only skip keeps today's
// words (UX-1, AUT-4). The state comes from zella_payment_stop_state; when it can't be read, nothing is claimed.
export const PAYMENT_PAUSED = "Paused: plan payment needed";

export function pausedForPayment(item, stop) {
  if (item?.outcome !== "message_only" || !stop?.paused || !stop.since) return false;
  const at = item.completed_at ?? item.updated_at;
  return Boolean(at) && new Date(at).getTime() >= new Date(stop.since).getTime();
}

// { paused, since }, or null when it can't be read (then no item is labeled as paused for payment)
export async function loadPaymentStop(client, businessId) {
  const { data, error } = await client.rpc("zella_payment_stop_state", { p_business: businessId });
  return error ? null : data ?? null;
}

// R12e: the banner while the stop is enforced (zella_payment_stop_state answers paused only while payment_stop_live is
// on, D-125; nothing is shown while it is off). Owners get Pay now, which opens Billing and subscription, Invoices and
// payments (the existing pay path). Admins get the same words and are told an owner pays: the pay page is the owner's
// (TEN-9; main session, 5 Dec 2026). Managers, staff and viewers get a short notice with no money details (TEN-9).
// the reason a write control is hidden, in the banner and on the pages that hide them (Calendar, Tables)
export const PAYMENT_STOP_READ_ONLY = "You can still look at everything, but nothing can be added or changed until then.";
export function paymentStopBanner(role, stop) {
  if (!stop?.paused) return null;
  if (role === "owner" || role === "admin") {
    return {
      kicker: "Action needed",
      // R12f (#691): a renewal that passed unpaid with auto pay off (reason renewal_unpaid) was never charged, so it
      // never reads as a failed payment (CodeAnt PR risk on #691, NN-11); the same words as its notification
      title: stop.reason === "renewal_unpaid"
        ? "Your plan bill is unpaid. Calls are being forwarded to your own phone."
        : "Your plan payment failed. Calls are being forwarded to your own phone.",
      body: `Your AI receptionist has stopped answering and automations are paused until ${stop.reason === "renewal_unpaid" ? "the bill is paid" : "the payment is made"}. ${PAYMENT_STOP_READ_ONLY}`
        + (role === "admin" ? " An owner can pay on the Billing page." : ""),
      action: role === "owner" ? "Pay now" : null,
      page: role === "owner" ? "settings/billing/invoices" : null,
    };
  }
  return {
    kicker: "Service paused",
    title: "Calls are being forwarded to the business's own phone.",
    body: `The AI receptionist and automations are paused until the Zella Voice plan is paid. ${PAYMENT_STOP_READ_ONLY}`,
    action: null,
    page: null,
  };
}

// The next state from one read of zella_payment_stop_state ({ data, error }). A passing failure keeps the last answer
// (never "all good" on a failure, UX-1); never known stays null (nothing claimed). The function not installed yet means
// no stop can be enforced.
const NOT_INSTALLED = new Set(["PGRST202", "42883"]);
export function nextPaymentStop(prev, { data, error } = {}) {
  if (error) return NOT_INSTALLED.has(error.code) ? { paused: false, since: null } : prev ?? null;
  return data ?? { paused: false, since: null };
}
