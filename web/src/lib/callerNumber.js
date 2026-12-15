// D-292 (owner, 14 Dec 2026): the admin dashboard never shows a customer's phone number, not even its last 4 digits.
// The server sends none (sql/zella_admin_no_caller_numbers.sql); these words never draw a value either, so an older
// server's masked number (…0101) can't reach the page. Search by the digits a customer reads out still works.
export const NUMBER_HIDDEN = "Number hidden";
export const NUMBER_WITHHELD = "Number withheld";

// A call's customer: withheld when the server says the caller gave no number (caller_withheld); from an older server
// without that field, when it sent no value at all.
export function callerWord(row, value = row?.caller) {
  if (row?.caller_withheld === true) return NUMBER_WITHHELD;
  if (row?.caller_withheld === false) return NUMBER_HIDDEN;
  return value ? NUMBER_HIDDEN : NUMBER_WITHHELD;
}

// A text's "to" or "from": the customer's side (who sent an inbound text, who received an outbound one) is never
// drawn, and the server sends it as null, so it reads hidden whatever arrives; the business's own side is drawn.
export function textParty(m, side) {
  const customer = (m?.direction === "inbound") === (side === "from");
  if (customer) return NUMBER_HIDDEN;
  return m?.[side] || "Not recorded";
}
