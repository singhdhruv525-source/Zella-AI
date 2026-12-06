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

// Importing index.ts for AUTOMATIONS must not start the server (CodeAnt, PR #286): it listened on port 8000 for the
// whole test run. The server starts only when the file is run as the function.
Deno.test("index.ts starts its server only when run, not when imported", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(/^if \(import\.meta\.main\) Deno\.serve\(/m.test(src), true);
  assertEquals(/^Deno\.serve\(/m.test(src), false);
});
