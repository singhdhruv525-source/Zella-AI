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
// The line a page shows where it hides a write during the stop, on its own (a sheet, a list, a panel), so it needs no
// banner to point to (UX writer, #683). Owners and admins: the glossary's label "Paused for payment". Managers, staff and
// viewers see no money or billing words (owner, D-152).
export const PAYMENT_STOP_NOTE = "Paused for payment. You can still see everything, but you can't add or change anything until the plan bill is paid.";
export const PAYMENT_STOP_NOTE_TEAM = "Service is paused. You can still see everything, but you can't add or change anything right now.";
const MONEY_ROLES = ["owner", "admin"];
export const paymentStopNote = (role) => (MONEY_ROLES.includes(role) ? PAYMENT_STOP_NOTE : PAYMENT_STOP_NOTE_TEAM);

// The banner's own sentence, after its title, so "until then" points to the payment.
export const PAYMENT_STOP_READ_ONLY = "You can still see everything, but you can't add or change anything until then.";

// The banner while the stop is enforced (zella_payment_stop_state answers paused only while payment_stop_live is on,
// D-125). Words from the UX writer (#683), by the stop's reason (stop.reason: past_due, paused_nonpayment, or
// renewal_unpaid once #691 is applied; any other or none gets the general words). Calls go to the business's fallback
// number (D-76, D-126); building that forwarding is G-37, a go-live blocker. Owners get Pay now (Billing and
// subscription, Invoices and payments); admins are told only an owner can pay (TEN-9). Managers, staff and viewers see
// the owner's exact words with no money or billing details (D-152).
const OWNER_WORDS = {
  past_due: {
    title: "Your plan payment didn't go through. Calls are going to your fallback number.",
    body: `Your AI receptionist and automations are paused until it's paid. Pay now, or update your card. ${PAYMENT_STOP_READ_ONLY}`,
  },
  paused_nonpayment: {
    title: "Your plan bill is still unpaid. Calls are going to your fallback number.",
    body: `Your card couldn't be charged after several tries, so your AI receptionist and automations are paused until the bill is paid. ${PAYMENT_STOP_READ_ONLY}`,
  },
  renewal_unpaid: {
    title: "Your plan bill wasn't paid by your renewal date. Calls are going to your fallback number.",
    body: `Your AI receptionist and automations are paused until it's paid. ${PAYMENT_STOP_READ_ONLY}`,
  },
};
const OWNER_GENERAL = {
  title: "Your plan bill isn't paid. Calls are going to your fallback number.",
  body: `Your AI receptionist and automations are paused until it's paid. ${PAYMENT_STOP_READ_ONLY}`,
};
export function paymentStopBanner(role, stop) {
  if (!stop?.paused) return null;
  if (MONEY_ROLES.includes(role)) {
    const w = Object.hasOwn(OWNER_WORDS, stop.reason ?? "") ? OWNER_WORDS[stop.reason] : OWNER_GENERAL;
    return {
      kicker: "Action needed",
      title: w.title,
      body: w.body + (role === "admin" ? " Only an owner can pay. Ask an owner to pay in Settings, Billing and subscription." : ""),
      action: role === "owner" ? "Pay now" : null,
      page: role === "owner" ? "settings/billing/invoices" : null,
    };
  }
  return {
    kicker: "Service paused",
    title: "Service is paused.",
    body: "Calls are going to the business's fallback number. Your owner has the details.",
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
