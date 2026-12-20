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
