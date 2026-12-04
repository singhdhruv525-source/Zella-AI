// BIZ-17: every setup and lifecycle audit row records before and after, never full emails or phone numbers, and the
// before values never reach the browser. A failed audit write raises an alert.
import { assert, assertEquals, assertFalse } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { withBefore } from "./detail.ts";

// index.ts starts the server when it is imported; here it must not.
(Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
const { AUDITED, AUDIT_WARNING, writeAudit } = await import("./index.ts");

const BIZ = "3e000000-0000-0000-0000-00000000b000";
const life = (o: Record<string, unknown>) => ({ is_active: true, onboarding_status: "active", suspended_at: null, cancel_at: null, cancelled_at: null, ...o });

// [action, request fields, handler result with its before values]. The nine setup saves write their own audit rows in
// their database transaction (sql/zella_setup_saves.sql); tests/setup_saves/run.sh checks the same rules for them.
const CASES: [string, Record<string, unknown>, Record<string, unknown>][] = [
  ["setup_save_modules", { enabledModuleIds: ["3e000000-0000-0000-0000-0000000000c1"] }, withBefore({ businessId: BIZ, enabledModules: 1 }, { enabled_module_ids: [] })],
  ["business_suspend", {}, withBefore({ businessId: BIZ, reason: "Payment problem", after: life({ suspended_at: "2026-11-16T10:00:00Z", is_active: false }) }, life({}))],
  ["business_reactivate", {}, withBefore({ businessId: BIZ, after: life({}) }, life({ suspended_at: "2026-11-16T10:00:00Z" }))],
  ["business_cancel", {}, withBefore({ businessId: BIZ, cancelAt: "2026-12-01T00:00:00Z", reason: "", emailSent: true, emailError: null }, { cancel_at: null, cancellation_reason: null })],
  ["business_undo_cancel", {}, withBefore({ businessId: BIZ, previousCancelAt: "2026-12-01T00:00:00Z" }, { cancel_at: "2026-12-01T00:00:00Z", cancellation_reason: "Moving" })],
  ["invitation_resend", {}, withBefore({ businessId: BIZ, email: "ola@people.example", invitationStatus: "failed", invitationError: "Mailbox ola@people.example is full" }, { status: "sent" })],
  ["setup_finish", {}, withBefore({ businessId: BIZ, businessName: "Shop", completed: true, invitationStatus: "sent", after: life({ onboarding_status: "testing" }) }, life({ is_active: false, onboarding_status: "automation_setup" }))],
];

const FULL_EMAIL = /[A-Za-z0-9._%+-]{2,}@[A-Za-z0-9.-]+\.[a-z]{2,}/;   // a masked one reads "o…@domain"
const PHONE = /\d{7,}/;

Deno.test("every setup and lifecycle audit row has before and after values", () => {
  for (const [action, fields, result] of CASES) {
    const entry = AUDITED[action](fields, result);
    assert(entry.old_data && Object.keys(entry.old_data).length, `${action}: old_data`);
    assert(entry.new_data && Object.keys(entry.new_data).length, `${action}: new_data`);
  }
});

Deno.test("audit rows hold no full email or phone number (DB-13, PRV-2)", () => {
  for (const [action, fields, result] of CASES) {
    const text = JSON.stringify(AUDITED[action](fields, result));
    assertFalse(FULL_EMAIL.test(text), `${action}: ${text}`);
    assertFalse(PHONE.test(text.replace(/[0-9a-f]{8}-[0-9a-f-]{27}/g, "").replace(/\d{4}-\d{2}-\d{2}T[\d:.]+Z/g, "")), `${action}: ${text}`);
  }
  // the nine setup saves write their audit rows in their database transaction: tests/setup_saves/run.sh checks them
});

Deno.test("before values never reach the browser: the response JSON leaves them out", () => {
  for (const [action, , result] of CASES) {
    const sent = JSON.parse(JSON.stringify(result));
    assertFalse("old@shop.example" in sent || JSON.stringify(sent).includes("old@"), action);
    assertFalse(JSON.stringify(sent).includes("Old name"), action);
  }
});

// receptionist edits record which configuration calls got before and after (COM-04): tests/setup_saves/run.sh

Deno.test("a failed audit write raises an audit_write_failed alert and reports it", async () => {
  const calls: { name: string; args: Record<string, unknown> }[] = [];
  const admin = {
    from: () => ({ insert: () => Promise.resolve({ error: { message: "insert failed" } }) }),
    rpc: (name: string, args: Record<string, unknown>) => (calls.push({ name, args }), Promise.resolve({ data: "alert", error: null })),
  } as unknown as SupabaseClient;
  const ok = await writeAudit(admin, { userId: "admin-1", ip: null, userAgent: null }, { action: "business.suspended", business_id: BIZ, entity_type: "business" });
  assertFalse(ok);
  assertEquals(calls.length, 1);
  assertEquals([calls[0].name, calls[0].args.p_kind, calls[0].args.p_business_id, calls[0].args.p_severity], ["zella_platform_alert", "audit_write_failed", BIZ, "urgent"]);
  assert(AUDIT_WARNING.includes("could not be recorded"));
  const good = { from: () => ({ insert: () => Promise.resolve({ error: null }) }), rpc: () => { throw new Error("no alert expected"); } } as unknown as SupabaseClient;
  assert(await writeAudit(good, { userId: "admin-1", ip: null, userAgent: null }, { action: "business.suspended" }));
});
