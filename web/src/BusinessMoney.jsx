// Money amounts for the business's own customer charges (sql/zella_money.sql): shown and read exactly, in the charge's own currency. The page itself is Billing, Customer
// payments (billing/crm/CustomerPayments.jsx, D-379), which took the Money page's place on 25 Dec 2026.
const digits = (currency) => (["JPY", "KRW", "VND", "CLP", "ISK"].includes(currency) ? 0 : ["BHD", "KWD", "OMR", "JOD", "TND"].includes(currency) ? 3 : 2);
export const showMoney = (minor, currency) => {
  const d = digits(currency);
  try { return (Number(minor) / 10 ** d).toLocaleString(undefined, { style: "currency", currency, minimumFractionDigits: d, maximumFractionDigits: d }); }
  catch { return `${(Number(minor) / 10 ** d).toFixed(d)} ${currency}`; }
};
// "12.50" -> 1250, exactly (no floating point); null when it isn't a plain amount with at most the currency's decimals.
export const toMinor = (text, currency) => {
  const d = digits(currency);
  const m = String(text ?? "").trim().replace(/,/g, "").match(d ? new RegExp(`^(\\d{1,10})(?:\\.(\\d{1,${d}}))?$`) : /^(\d{1,12})$/);
  if (!m) return null;
  const minor = Number(m[1]) * 10 ** d + Number((m[2] ?? "").padEnd(d, "0") || 0);
  return minor > 0 ? minor : null;
};
