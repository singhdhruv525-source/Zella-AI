// The first two digits of an EIN the IRS issues (its campus prefixes), for a hint on the texting registration's tax ID
// (owner, 15 Dec 2026, D-304). Only a hint: the database decides, from its own table public.irs_ein_prefixes
// (TAX_ID_INVALID). Keep the two lists the same.
export const EIN_PREFIXES = new Set([
  "01", "02", "03", "04", "05", "06",
  "10", "11", "12", "13", "14", "15", "16",
  "20", "21", "22", "23", "24", "25", "26", "27",
  "30", "31", "32", "33", "34", "35", "36", "37", "38", "39",
  "40", "41", "42", "43", "44", "45", "46", "47", "48",
  "50", "51", "52", "53", "54", "55", "56", "57", "58", "59",
  "60", "61", "62", "63", "64", "65", "66", "67", "68",
  "71", "72", "73", "74", "75", "76", "77",
  "80", "81", "82", "83", "84", "85", "86", "87", "88",
  "90", "91", "92", "93", "94", "95", "98", "99",
]);

// "" when the first two digits are an IRS prefix, or too few digits are typed to tell
export function einPrefixProblem(taxId) {
  const digits = String(taxId ?? "").replace(/\D/g, "");
  return digits.length >= 2 && !EIN_PREFIXES.has(digits.slice(0, 2)) ? "That isn't an EIN the IRS issues." : "";
}
