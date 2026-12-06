import { test } from "node:test";
import assert from "node:assert/strict";
import { hoursList } from "./automationOptions.js";

// Live data (2026-11-04): appointment_confirmation keeps hours_before as a number, appointment_reminder as a list.
// The automations screens called .map on the number and the page crashed.
test("reminder times accept a list or a single number", () => {
  assert.deepEqual(hoursList([2, 24]), [2, 24]);
  assert.deepEqual(hoursList(24), [24]);
  assert.deepEqual(hoursList("48"), [48]);
});
test("missing or broken values fall back to one day", () => {
  for (const v of [undefined, null, "", [], ["x"], {}, -3]) assert.deepEqual(hoursList(v), [24]);
});

// COM-4 and owner decision PL2 (5 Dec 2026, D-103): at most 2 call attempts per sequence. No choice offers more, and no
// industry starts with more (the database saves anything above as 2, sql/zella_call_attempts_cap.sql).
import { AUTOMATION_OPTIONS } from "./automationOptions.js";
import { automationDefaultsFor, emptyAutomations } from "./industryAutomations.js";
const CALLS = ["missed_call_follow_up", "new_lead_callback"];
test("call automations offer at most 2 tries", () => {
  for (const type of CALLS) {
    const opt = AUTOMATION_OPTIONS[type].find((o) => o.key === "max_attempts");
    assert.deepEqual(opt.options.map(([v]) => v), [1, 2], type);
  }
});
test("no industry's call automations start above 2 tries", () => {
  const industries = ["Beauty & Salon", "HVAC", "Plumbing", "Electrical", "Home Services", "Automotive", "Real Estate", "Restaurant",
    "Travel", "Hospitality", "E-commerce", "Dental", "Landscaping & Lawn Care", "Pest Control", "Cleaning Services", "Property Management", "Other"];
  for (const set of [emptyAutomations(), ...industries.map((i) => automationDefaultsFor(i))]) {
    for (const type of CALLS) assert.ok((set[type]?.settings?.max_attempts ?? 2) <= 2, `${type}: ${set[type]?.settings?.max_attempts}`);
  }
});
