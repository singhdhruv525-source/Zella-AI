// Number orders (Voice & numbers > Providers): words for each state and why ordering is off. Pure: tested in
// tests/numberOrders.test.mjs.

export const ORDER_STATUS = {
  requested: ["Waiting for an owner", "warning"], approved: ["Approved", "neutral"], placing: ["Being placed", "neutral"],
  completed: ["Done", "success"], failed: ["Failed", "danger"], needs_check: ["Check at Telnyx", "danger"],
  rejected: ["Rejected", "neutral"], cancelled: ["Canceled", "neutral"],
};
export const ORDER_KIND = { purchase: "Buy", release: "Release" };

// Why buying is off, in the order the owner fixes it; empty when it is on. The server refuses either way.
export function ordersBlocked(o) {
  if (!o) return "";
  if (!o.telnyx || !o.vapi) return "Not connected yet. The Telnyx and Vapi keys aren't both added on the server.";
  if (!o.enabled) return "Number orders are switched off. A Zella Voice owner switches them on (number_orders_enabled).";
  return "";
}

// Who may do what with one order, as offered on the page (the database decides again).
// An order that needs a check is closed by an owner with what the provider's dashboard shows (nothing is sent).
export function orderActions(row, { you, owner, manage, blocked }) {
  const resolve = row?.status === "needs_check" && Boolean(owner);
  if (row?.status !== "requested") return { approve: false, reject: false, cancel: false, resolve };
  const decide = Boolean(owner) && row.requested_by !== you;
  return { approve: decide && !blocked, reject: decide, cancel: Boolean(manage) && (row.requested_by === you || Boolean(owner)), resolve };
}

// An approved order that was never claimed (for example, ordering was switched off after the approval): any Zella
// Voice owner may cancel it (owner decision 3 Dec 2026; sql/zella_number_order_cancel_approved.sql decides again).
// Once claimed or sent it can't be canceled here.
export function canCancelApproved(row, { owner }) {
  return row?.status === "approved" && Boolean(owner);
}
// "" when the reason can be sent; the database checks it again (REASON_LENGTH).
export function cancelReasonProblem(reason) {
  const n = String(reason ?? "").trim().length;
  return n >= 10 && n <= 300 ? "" : "Give a reason of 10 to 300 characters.";
}

// The words sql/zella_number_release_expiry.sql records on a release request it closed (no person decided it).
export const EXPIRED_REASON = "Expired: not decided within 7 days while number ordering wasn't live.";
// Who decided an order, for the Decided column.
export function decidedBy(row) {
  if (row?.decided_by_email) return row.decided_by_email;
  return row?.status === "cancelled" && row.decision_reason === EXPIRED_REASON ? "Expired after 7 days" : "Unknown";
}

// number_order_cancel_approved's answer for this order: cancelled. Anything else isn't known to have changed.
export function cancelledOrder(r, id) {
  if (!r?.order || typeof r.order !== "object" || r.order.id !== id || r.order.status !== "cancelled") {
    throw new Error("The answer couldn't be read, so it isn't known whether the order was canceled. Reload the page to check before trying again.");
  }
  return r.order;
}
