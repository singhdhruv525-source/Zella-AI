// Transfer and fallback numbers are US numbers only at launch (owner decision D3; AI-14, BIZ-8). The database decides
// (sql/zella_transfer_numbers_us.sql); this edge copy only refuses early with words. tests/transfer_numbers_us/run.sh
// checks the two agree on every area code.
import { assertEquals } from "jsr:@std/assert@1";
import { US_NUMBER_WORDS, usDestinationProblem } from "./us_number.ts";

Deno.test("US numbers, toll free and US territories are allowed", () => {
  for (const n of ["+12125550123", "(212) 555-0123", "+1 (212) 555-0123", "2125550123", "1-212-555-0123", "+18005550123", "+17875550123", "+16715550123"]) {
    assertEquals(usDestinationProblem(n), null, n);
  }
});

Deno.test("international, other North American countries, premium rate and junk are refused", () => {
  const cases: [string, string][] = [
    ["+447911123456", "INTERNATIONAL"], ["+8821234567", "INTERNATIONAL"], ["+3312345678", "INTERNATIONAL"], ["+18765550123", "NOT_US"], ["+14165550123", "NOT_US"],
    ["+12425550123", "NOT_US"], ["+19005550123", "PREMIUM"], ["+12129765555", "PREMIUM"], ["+12115550123", "NOT_A_NUMBER"],
    ["+12120550123", "NOT_A_NUMBER"], ["12345", "NOT_A_NUMBER"], ["call me", "NOT_A_NUMBER"],
    // a plus sign anywhere but first is refused before the formatting is removed: (+33) 12345678 is not +1 331 234 5678
    ["(+33) 12345678", "NOT_A_NUMBER"], ["1+3312345678", "NOT_A_NUMBER"], ["+1 212+555 0123", "NOT_A_NUMBER"],
  ];
  for (const [n, code] of cases) assertEquals(usDestinationProblem(n), code, n);
});

Deno.test("every refusal has words for the screen", () => {
  for (const code of ["INTERNATIONAL", "NOT_US", "PREMIUM", "NOT_A_NUMBER"] as const) assertEquals(typeof US_NUMBER_WORDS[code], "string");
});
