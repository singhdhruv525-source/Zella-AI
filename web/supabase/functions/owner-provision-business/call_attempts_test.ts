// COM-4 and owner decision PL2 (5 Dec 2026, D-103): a business's call automations try at most 2 times per sequence.
// A value above it (an older app, or an industry default of 3) is saved as the default 2, never as 3.
import { assertEquals } from "jsr:@std/assert@1";
import { AUTOMATIONS } from "./index.ts";

Deno.test("call automations keep at most 2 tries", () => {
  for (const type of ["missed_call_follow_up", "new_lead_callback"] as const) {
    assertEquals(AUTOMATIONS[type].settings({ max_attempts: 3 }).max_attempts, 2, type);
    assertEquals(AUTOMATIONS[type].settings({ max_attempts: 1 }).max_attempts, 1, type);
    assertEquals(AUTOMATIONS[type].settings({ max_attempts: 2 }).max_attempts, 2, type);
  }
});
