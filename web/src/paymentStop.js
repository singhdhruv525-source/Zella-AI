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
