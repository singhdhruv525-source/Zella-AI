// The full number a number order is approved with (CodeAnt on #822). The server approves an order only when the
// confirm is that order's full number (number_order_decide in owner-provision-business/providers.ts), but a waiting
// item names only its last four digits, so Approve first reads the number orders list (provider_overview) and asks
// the admin to type the full number. Shared by AI and phone, Today and the approval popup. Tested in
// tests/orderConfirm.test.mjs.

export const ORDER_NOT_LISTED = "This order isn't in the number orders list right now, so it can't be approved here. Nothing was approved. Open AI and phone, Numbers to find it.";

// The order's full number in provider_overview's answer, or null.
export function orderE164(overview, id) {
  const o = (Array.isArray(overview?.orders) ? overview.orders : []).find((x) => x && x.id === id);
  return typeof o?.e164 === "string" && o.e164 ? o.e164 : null;
}

// A number order's card with its full number to type (word) and send (e164); any other card as it is.
export async function withOrderNumber(card, call) {
  if (card?.decide !== "number_order_decide") return card;
  const e164 = orderE164(await call("provider_overview"), card.id);
  if (!e164) throw new Error(ORDER_NOT_LISTED);
  return { ...card, word: e164, e164 };
}
