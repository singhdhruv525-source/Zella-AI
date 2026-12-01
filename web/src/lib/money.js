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
