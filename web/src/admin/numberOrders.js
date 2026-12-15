// Number orders (AI and phone > Providers; Voice & numbers before AP1): words for each state and why ordering is off. Pure: tested in
// tests/numberOrders.test.mjs.

import { formatPhone } from "../lib/format.js";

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

// Zella Voice's own setup test line (owner, 14 Dec 2026), in words: found in Vapi by its name, never a business's number.
export function testLineView(t, { owner = false } = {}) {
  if (t === undefined || t === null) return { tone: "neutral", word: "Couldn't check", detail: "The test line couldn't be read. Nothing was changed.", action: null };
  if (!t.e164) {
    return { tone: "neutral", word: "Not found yet", action: owner ? "Find in Vapi" : null,
      detail: "Import the number in Vapi with the label Zella Voice test line, then find it here. It places setup test calls only." };
  }
  return { tone: t.vapi_linked ? "success" : "warning", word: t.vapi_linked ? "Ready" : "Not linked",
    detail: `${formatPhone(t.e164)}, linked in Vapi${t.credential_known ? "; numbers bought later are added to Vapi with the same key" : ""}. It places setup test calls only.`,
    action: owner ? "Find again" : null };
}
