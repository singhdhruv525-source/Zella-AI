// Number orders (AI and phone > Providers; Voice & numbers before AP1): words for each state and why ordering is off. Pure: tested in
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
  // the server's own answer wins here too (the owner or the partner may record the outcome); without it, only an owner
  const resolve = row?.status === "needs_check" && (typeof row.can_resolve === "boolean" ? row.can_resolve : Boolean(owner));
  if (row?.status !== "requested") return { approve: false, reject: false, cancel: false, resolve };
  // the server's own answer (sql/zella_number_order_approvers.sql: the owner or the partner, never the requester) wins
  const decide = typeof row.can_decide === "boolean" ? row.can_decide : Boolean(owner) && row.requested_by !== you;
  return { approve: decide && !blocked, reject: decide, cancel: Boolean(manage) && (row.requested_by === you || Boolean(owner)), resolve };
}
