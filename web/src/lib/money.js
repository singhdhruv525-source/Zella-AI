// Money in words, exactly from integer minor units (BIL-7). Shared by businessPlans.js and admin/plans.js; tested in
// web/tests/plansDesk.test.mjs.

// Money from integer minor units and a currency code, exactly (BIL-7, DB-11). No division by 100 in floating point: the
// whole and the fraction are split with integer arithmetic and the fraction digits are written in as they are.
export function moneyText(minor, currency) {
  if (!Number.isSafeInteger(minor) || typeof currency !== "string" || !/^[A-Za-z]{3}$/.test(currency)) return "Not set";
  let format;
  try { format = new Intl.NumberFormat("en-US", { style: "currency", currency: currency.toUpperCase() }); } catch { return "Not set"; }
  const digits = format.resolvedOptions().maximumFractionDigits;
  const scale = 10 ** digits;
  const abs = Math.abs(minor);
  const frac = abs % scale;
  const whole = (abs - frac) / scale;   // exact: a multiple of scale divided by scale
  return format.formatToParts(minor < 0 ? -whole : whole)
    .map((p) => (p.type === "fraction" ? String(frac).padStart(digits, "0") : p.value)).join("");
}

// The same amount as a plain decimal for a file (the CSV export): "19.99", "30000" for yen, "" when unknown.
export function decimalText(minor, currency) {
  if (!Number.isSafeInteger(minor) || typeof currency !== "string" || !/^[A-Za-z]{3}$/.test(currency)) return "";
  let digits;
  try { digits = new Intl.NumberFormat("en-US", { style: "currency", currency: currency.toUpperCase() }).resolvedOptions().maximumFractionDigits; } catch { return ""; }
  const scale = 10 ** digits;
  const abs = Math.abs(minor);
  const frac = abs % scale;
  const whole = (abs - frac) / scale;
  return `${minor < 0 ? "-" : ""}${whole}${digits ? `.${String(frac).padStart(digits, "0")}` : ""}`;
}

// A money object from the server ({ amount_minor, currency }, docs/admin/PRICING_BUILD.md section 7), exactly. With
// { whole: true } a whole amount drops its zero cents ("$239"), for a price list; any other amount keeps them.
export function amountText(m, { whole = false } = {}) {
  const text = moneyText(m?.amount_minor, m?.currency);
  return whole && text !== "Not set" ? text.replace(/\.0+$/, "") : text;
}

// A rate below a cent, exactly, from the server's { amount_millicents, currency }: thousandths of a cent (owner
// decision L5: the $0.003 email rate is 300). Written with at least the currency's own digits and only the extra
// digits it needs: 300 -> "$0.003", 40000 -> "$0.40". "Not set" when unknown.
export function rateText(rate) {
  const milli = rate?.amount_millicents, currency = rate?.currency;
  if (!Number.isSafeInteger(milli) || typeof currency !== "string" || !/^[A-Za-z]{3}$/.test(currency)) return "Not set";
  let format;
  try { format = new Intl.NumberFormat("en-US", { style: "currency", currency: currency.toUpperCase() }); } catch { return "Not set"; }
  const digits = format.resolvedOptions().maximumFractionDigits;
  const scale = 10 ** (digits + 3);
  const abs = Math.abs(milli);
  const frac = abs % scale;
  const whole = (abs - frac) / scale;
  let fraction = String(frac).padStart(digits + 3, "0");
  while (fraction.length > digits && fraction.endsWith("0")) fraction = fraction.slice(0, -1);
  const parts = format.formatToParts(milli < 0 ? -whole : whole);
  if (!digits) return parts.map((p) => p.value).join("") + (fraction ? `.${fraction}` : "");
  return parts.map((p) => (p.type === "fraction" ? fraction : p.value)).join("");
}
