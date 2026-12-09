// Number ordering (AI and phone > Numbers, Orders and moves): words for each state and why ordering is off. Pure: tested in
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
  if (!o.enabled) return "Number ordering is off. A Zella Voice owner switches it on in AI and phone, Switches.";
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

// What the admin types to ask (owner decision A1, 1 Dec 2026): a request, never a purchase. The server checks it too.
export const REQUEST_WORD = { purchase: "REQUEST", release: "RELEASE" };

// A number as typed, in the form the server takes (+ and 8 to 15 digits), or "" when it isn't one.
export function typedNumber(v) {
  const e = String(v ?? "").replace(/[\s()-]/g, "");
  return /^\+[1-9]\d{7,14}$/.test(e) ? e : "";
}

// What to tell the admin after number_order_request (A4: recorded while ordering is off). Only an answer that names a
// requested order counts, or a retry with the same key (repeated) that returns the order the first ask saved with a
// known status, decided since (CodeAnt on #401); anything else isn't known to have been recorded (UX-2, NN-11).
export function requestOutcome(r) {
  const o = r?.order;
  if (o && typeof o === "object" && o.repeated === true && o.status !== "requested" && Object.hasOwn(ORDER_STATUS, o.status ?? "")) {
    return `This request was already saved. Its status is now ${orderStatus(o)[0]}.`;   // as the table says it (Expired, R3)
  }
  if (!o || typeof o !== "object" || o.status !== "requested") {
    throw new Error("Zella Voice couldn't read the answer, so it isn't known whether the request was saved. Reload the page to check before asking again.");
  }
  if (r.ordering && r.ordering.live === false && r.ordering.message) return r.ordering.message;
  return "Request sent for approval. Nothing is bought or released until a Zella Voice owner who didn't ask approves it.";
}

// An approved order that was never claimed (for example, ordering was switched off after the approval): either Zella
// Voice owner may cancel it (owner decision, 3 Dec 2026; sql/zella_number_order_cancel_approved.sql decides again).
// Once claimed or sent it can't be canceled here.
export function canCancelApproved(row, { owner }) {
  return row?.status === "approved" && Boolean(owner);
}
// "" when the reason can be sent; the database checks it again (REASON_LENGTH). Counted as the database counts it,
// length(btrim(reason)) in characters, not UTF-16 units (CodeAnt nitpick on #602), of what it receives: the dialog sends
// the reason trimmed by JS (ConfirmPopup: text.trim(), tabs and line breaks too), so it is trimmed the same way here
// (reviewer P3 on #602).
export function cancelReasonProblem(reason) {
  const n = [...String(reason ?? "").trim()].length;
  return n >= 10 && n <= 300 ? "" : "Give a reason of 10 to 300 characters.";
}
// number_order_cancel_approved's answer for this order: cancelled. Anything else isn't known to have changed (UX-2).
export function cancelledOrder(r, id) {
  if (!r?.order || typeof r.order !== "object" || r.order.id !== id || r.order.status !== "cancelled") {
    throw new Error("The answer couldn't be read, so it isn't known whether the order was canceled. Reload the page to check before trying again.");
  }
  return r.order;
}

// The words sql/zella_number_release_expiry.sql records on a release request it closed (no person decided it; D-114).
export const EXPIRED_REASON = "Expired: not decided within 7 days while number ordering was off.";
// only the expiry job leaves decided_by empty: a person's cancel is never "Expired", whatever its reason says, even when
// their email isn't joined (reviewer P3 on #603; the list and the request answer both carry decided_by)
const isExpired = (row) => row?.status === "cancelled" && row.decided_by == null && !row.decided_by_email && row.decision_reason === EXPIRED_REASON;
// Who decided an order, for the Decided column.
export function decidedBy(row) {
  if (row?.decided_by_email) return row.decided_by_email;
  return isExpired(row) ? "No one, expired after 7 days" : "Unknown";
}
// The status word and tone: an expired request is "Expired", never "Canceled" (no person canceled it; UX-14, BRD-4).
export function orderStatus(row) {
  if (isExpired(row)) return ["Expired", "warning"];
  return ORDER_STATUS[row?.status] ?? [row?.status, undefined];
}
// What an expired request means for the business: the number was not released (NN-11).
export function expiredNote(row) {
  return isExpired(row) ? "Expired after 7 days while number ordering was off. The number is still active. Ask again if it should still be released." : "";
}

// a decision or cancel answered NOT_PENDING: the order was decided or expired while the page was open (the expiry job,
// sql/zella_number_release_expiry.sql). The page refreshes the list and says why (CodeAnt nitpick on #603); null for
// any other error, which the dialog shows as it is
export function staleOrder(e) {
  return e?.code === "NOT_PENDING" ? "This order was already decided or has expired. The list is refreshed. Nothing was changed." : null;
}
