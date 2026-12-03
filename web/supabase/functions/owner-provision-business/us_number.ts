// Transfer and fallback numbers: US numbers only at launch (owner decision D3; AI-14, BIZ-8; toll fraud guard).
// The database is the rule (zella_us_destination_problem and the trigger on ai_agent_configs in
// sql/zella_transfer_numbers_us.sql); this copy lets the setup wizard refuse early with words. Keep the two lists the
// same: tests/transfer_numbers_us/run.sh compares them on all 900 area codes.

// The same digits as the database's zella_nanp_digits: 1 and ten digits for a North American number, null for a
// number typed with + and any other country code (never read as a US number), and null for a plus sign anywhere but
// first, checked before the formatting is removed ("(+33) 12345678" is not +1 331 234 5678).
function nanpDigits(v: string): string | null {
  const digits = v.replace(/[^0-9]/g, "");
  if (!v) return null;
  if (v.indexOf("+", 1) !== -1) return null;
  if (v.startsWith("+") && !v.startsWith("+1")) return null;
  if (v.startsWith("+1")) return digits || null;
  if (digits.length === 10) return `1${digits}`;
  return digits || null;
}

// +1 area codes outside the United States: Canada, the Caribbean and Bermuda, and 456 inbound international.
const NOT_US = new Set([
  "204", "226", "236", "249", "250", "257", "263", "273", "289", "306", "343", "354", "365", "367", "368", "382", "387", "403", "416",
  "418", "428", "431", "437", "438", "450", "460", "468", "474", "506", "514", "519", "537", "548", "579", "581", "584", "587", "600",
  "604", "613", "622", "639", "647", "672", "683", "705", "709", "742", "753", "778", "780", "782", "807", "819", "825", "867", "873",
  "879", "902", "905", "942",
  "242", "246", "264", "268", "284", "345", "441", "473", "649", "658", "664", "721", "758", "767", "784", "809", "829", "849", "868",
  "869", "876",
  "456",
]);

export type UsNumberProblem = "NOT_A_NUMBER" | "INTERNATIONAL" | "NOT_US" | "PREMIUM";

// null when the number may be a transfer or fallback number; otherwise why not.
export function usDestinationProblem(value: unknown): UsNumberProblem | null {
  const raw = typeof value === "string" ? value.trim() : "";
  if (raw.startsWith("+") && !raw.startsWith("+1")) return "INTERNATIONAL";
  const d = nanpDigits(raw);
  if (!d || !/^1[2-9][0-9]{2}[2-9][0-9]{6}$/.test(d)) return "NOT_A_NUMBER";
  const npa = d.slice(1, 4), nxx = d.slice(4, 7);
  if (/^[2-9]11$/.test(npa)) return "NOT_A_NUMBER";
  if (npa === "900" || npa === "976" || nxx === "976") return "PREMIUM";
  if (NOT_US.has(npa)) return "NOT_US";
  return null;
}

export const US_NUMBER_WORDS: Record<UsNumberProblem, string> = {
  NOT_A_NUMBER: "isn't a valid US phone number",
  INTERNATIONAL: "must be a US number: international numbers can't be used at launch",
  NOT_US: "must be a US number: numbers in Canada, the Caribbean and Bermuda can't be used at launch",
  PREMIUM: "can't be a premium rate number (900 or 976)",
};
