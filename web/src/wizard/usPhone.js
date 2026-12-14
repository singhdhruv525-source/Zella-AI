// Create a business, step 1: the business phone as one plain US box (approved mock-up, 14 Dec 2026; BIZ-8). The saved
// value is the same as the country-and-number field's: "+15555550140" when good, "?typed" when it needs fixing, "" when
// empty. A number saved before in another country is shown as it is, so opening an older business never changes it.
import { checkPhone } from "../formValidation.js";

export function usPhoneText(value) {
  const v = String(value ?? "").trim();
  if (v.startsWith("?")) return v.slice(1);
  if (/^\+1\d{10}$/.test(v)) return v.slice(2);
  return v;
}

export function usPhoneValue(text) {
  const t = String(text ?? "").trim();
  if (!t) return "";
  return checkPhone(t, "US").value || `?${t}`;
}

export const usPhoneProblem = (text) => checkPhone(String(text ?? "").trim(), "US").error;
