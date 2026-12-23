// Opening hours with breaks (owner, 14 Dec 2026, Create a business step 5): a day sends its first range (open, close)
// and any later ones (extra). Each becomes its own business_hours row, so bookings and the AI receptionist's
// instructions see the break; ranges must be in order and not overlap. A day without extra saves as before.
import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { cleanHours } from "./onboarding.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v: unknown) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  InputError,
} as never;

Deno.test("a day with a break saves two rows and tells the AI both ranges", () => {
  const { rows, kb } = cleanHours({ mon: { closed: false, open: "08:00", close: "12:00", extra: [{ open: "13:00", close: "17:00" }] } }, kit);
  assertEquals(rows, [{ weekday: 1, opens: "08:00", closes: "12:00" }, { weekday: 1, opens: "13:00", closes: "17:00" }]);
  assertEquals((kb as Record<string, unknown>).mon, { closed: false, open: "08:00", close: "12:00", ranges: [{ open: "08:00", close: "12:00" }, { open: "13:00", close: "17:00" }] });
});

Deno.test("a day without extra saves as before", () => {
  const { rows } = cleanHours({ tue: { closed: false, open: "09:00", close: "17:00" } }, kit);
  assertEquals(rows, [{ weekday: 2, opens: "09:00", closes: "17:00" }]);
});

Deno.test("overlapping or unordered ranges are refused, and at most 3 ranges a day", () => {
  assertThrows(() => cleanHours({ mon: { open: "08:00", close: "13:00", extra: [{ open: "12:00", close: "17:00" }] } }, kit), InputError, "overlap");
  assertThrows(() => cleanHours({ mon: { open: "08:00", close: "09:00", extra: [{ open: "10:00", close: "11:00" }, { open: "12:00", close: "13:00" }, { open: "14:00", close: "15:00" }] } }, kit), InputError, "3");
  assertThrows(() => cleanHours({ mon: { open: "08:00", close: "12:00", extra: [{ open: "13:00", close: "" }] } }, kit), InputError);
});
