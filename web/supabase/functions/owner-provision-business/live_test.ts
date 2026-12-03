import { assertEquals } from "jsr:@std/assert@1";
import { liveFor, startOnSave } from "./live.ts";

const B = {
  draft: { onboarding_status: "automation_setup", is_active: false, suspended_at: null, cancelled_at: null },
  testing: { onboarding_status: "testing", is_active: true, suspended_at: null, cancelled_at: null },
  live: { onboarding_status: "active", is_active: true, suspended_at: null, cancelled_at: null },
  suspended: { onboarding_status: "active", is_active: false, suspended_at: "2026-11-16T10:00:00Z", cancelled_at: null },
  suspendedDraft: { onboarding_status: "testing", is_active: false, suspended_at: "2026-11-16T10:00:00Z", cancelled_at: null },
  cancelled: { onboarding_status: "active", is_active: false, suspended_at: null, cancelled_at: "2026-11-01T00:00:00Z" },
};

Deno.test("liveFor: only a business that went live and is neither suspended nor cancelled", () => {
  assertEquals(Object.fromEntries(Object.entries(B).map(([k, b]) => [k, liveFor(b)])),
    { draft: false, testing: false, live: true, suspended: false, suspendedDraft: false, cancelled: false });
});

Deno.test("the switch is off unless set to on", () => {
  for (const v of [undefined, null, "", "off", "true", "1"]) assertEquals(startOnSave(v), false, String(v));
  for (const v of ["on", " ON "]) assertEquals(startOnSave(v), true, v);
});

// The status a save gives an automation (BIZ-07) is zella_setup_automation_status (sql/zella_setup_saves.sql): its
// whole matrix, ported from here, is in tests/setup_saves/run.sh.
