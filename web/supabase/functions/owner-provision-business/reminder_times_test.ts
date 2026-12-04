import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { MAX_REMINDER_TIMES, reminderHours } from "./reminder_times.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const err = (m: string) => new InputError(m);

// Owner decision T1 (1 Dec 2026): at most 3 reminder times; the database refuses more (sql/zella_reminder_times.sql).
Deno.test("reminder times: up to 3 of the offered choices are kept", () => {
  assertEquals(MAX_REMINDER_TIMES, 3);
  assertEquals(reminderHours([24, 2], err), [24, 2]);
  assertEquals(reminderHours([48, 0.5, 0.25], err), [48, 0.5, 0.25]);   // T2: 15 and 30 minutes stay
  assertEquals(reminderHours(["24", 24, 7, "x"], err), [24]);           // numbers only once; unknown choices dropped
  assertEquals(reminderHours(undefined, err), []);
});
Deno.test("reminder times: a 4th is refused, never silently dropped", () => {
  const e = assertThrows(() => reminderHours([48, 24, 4, 2], err), InputError);
  assertEquals(e.message, "Choose up to 3 reminder times");
});
