// Step 3's Texting registration save (D-303): the request carries only the fields the database checks, trimmed and
// capped, and the database decides (sql/zella_texting_details.sql).
import { assertEquals } from "jsr:@std/assert@1";
import { cleanTexting } from "./texting.ts";

Deno.test("only the registration's own fields go to the database, trimmed and capped", () => {
  const out = cleanTexting({ businessType: " llc ", taxId: " 12-3456789 ", useCases: ["appointments", 3, "replies"], optIn: "x".repeat(600),
    sampleText: " Hi STOP ", askToSubmit: true, extra: "dropped" });
  assertEquals(out, { business_type: "llc", tax_id: "12-3456789", use_cases: ["appointments", "replies"], opt_in: "x".repeat(500),
    sample_text: "Hi STOP", ask_to_submit: true });
});

Deno.test("asking to submit is only an explicit true", () => {
  assertEquals(cleanTexting({ askToSubmit: "yes" }).ask_to_submit, false);
  assertEquals(cleanTexting({}).use_cases, []);
});
