// Create a business, step 1: the business phone as one plain US box (approved mock-up, 14 Dec 2026; BIZ-8). The saved
// value is the same as the country-and-number field's: "+15555550140" when good, "?typed" when it needs fixing, "" when
// empty. A number saved before in another country is shown as it is, so opening an older business never changes it.
// A US number is one the database's US rule takes (zella_us_destination_problem, copied in us_number.ts): not Canada,
// the Caribbean or Bermuda, not premium rate, not an N11 code. kept: a number saved before the rule that the save keeps
// while it isn't changed (step 1's business phone and the owner phone; never forwarding, fallback or transfer numbers).
import { checkPhone } from "../formValidation.js";
import { US_NUMBER_WORDS, usDestinationProblem } from "../../supabase/functions/owner-provision-business/us_number.ts";

export function usPhoneText(value) {
  const v = String(value ?? "").trim();
  if (v.startsWith("?")) return v.slice(1);
  if (/^\+1\d{10}$/.test(v)) return v.slice(2);
  return v;
}

const unchanged = (t, kept) => {
  const k = String(kept ?? "").trim();
  return Boolean(k) && !k.startsWith("?") && t === usPhoneText(k);
};

export function usPhoneValue(text, kept = "") {
  const t = String(text ?? "").trim();
  if (!t) return "";
  if (unchanged(t, kept)) return String(kept).trim();
  const v = checkPhone(t, "US").value;
  return v && !usDestinationProblem(v) ? v : `?${t}`;
}

export function usPhoneProblem(text, kept = "") {
  const t = String(text ?? "").trim();
  if (unchanged(t, kept)) return "";
  const { error, value } = checkPhone(t, "US");
  if (error) return error;
  const problem = value ? usDestinationProblem(value) : null;
  return problem ? `This number ${US_NUMBER_WORDS[problem]}.` : "";
}

// The area code a Zella Voice number is searched in: empty, or 3 digits that start 2 to 9, as the save checks it
// (sql/zella_setup_parts.sql AREA_CODE_INVALID), in the same words (setup_saves.ts)
export const areaCodeProblem = (v) => (String(v ?? "") === "" || /^[2-9]\d{2}$/.test(String(v)) ? "" : "Enter a 3 digit US area code, or leave it empty.");
