// Block everywhere from an incident (owner, 20 Dec 2026): the server reads the incident's full sender and adds the
// platform block rule itself, so the browser never gets the full sender. security.manage only, audited, idempotent.
//   cd web/supabase/functions/owner-provision-business && deno test -A --no-lock --no-check spam_incident_block_test.ts
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PLATFORM_PERMISSIONS, incidentBlockTarget, platformHandlers, type PlatformKit } from "./platform.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v) => { if (typeof v !== "string" || !v) throw new InputError("Missing id"); return v; }, InputError,
};

type Row = Record<string, unknown>;
// A small stand-in for the database: spam_incidents and spam_list_entries, with the filters the handler uses.
function fakeDb(incidents: Row[], entries: Row[] = []) {
  const calls: { table: string; op: string; row?: Row }[] = [];
  const from = (table: string) => {
    const filters: ((r: Row) => boolean)[] = [];
    let op = "select"; let patch: Row | null = null; let insertRow: Row | null = null;
    const rows = () => (table === "spam_incidents" ? incidents : entries).filter((r) => filters.every((f) => f(r)));
    const run = () => {
      if (op === "insert") {
        const r = insertRow!;
        if (entries.some((e) => e.removed_at == null && e.business_id == null && e.list === r.list && e.channel === r.channel && e.value_type === r.value_type && e.value === r.value)) {
          return { data: null, error: { message: "duplicate key value violates unique constraint" } };
        }
        const row = { id: `rule-${entries.length + 1}`, created_at: "2026-12-20T00:00:00Z", removed_at: null, ...r };
        entries.push(row); calls.push({ table, op, row });
        return { data: row, error: null };
      }
      if (op === "update") { const hit = rows(); hit.forEach((r) => Object.assign(r, patch)); calls.push({ table, op, row: patch! }); return { data: hit, error: null }; }
      return { data: rows(), error: null };
    };
    const b: Record<string, unknown> = {
      select: () => b, insert: (r: Row) => { op = "insert"; insertRow = r; return b; }, update: (p: Row) => { op = "update"; patch = p; return b; },
      eq: (k: string, v: unknown) => { filters.push((r) => r[k] === v); return b; },
      is: (k: string, v: unknown) => { filters.push((r) => (r[k] ?? null) === v); return b; },
      in: (k: string, vs: unknown[]) => { filters.push((r) => vs.includes(r[k])); return b; },
      order: () => b, limit: () => b,
      maybeSingle: async () => { const r = run(); return { ...r, data: Array.isArray(r.data) ? r.data[0] ?? null : r.data }; },
      single: async () => { const r = run(); return { ...r, data: Array.isArray(r.data) ? r.data[0] ?? null : r.data }; },
      then: (ok: (v: unknown) => unknown, bad: (e: unknown) => unknown) => Promise.resolve(run()).then(ok, bad),
    };
    return b;
  };
  return { admin: { from } as unknown as SupabaseClient, calls, entries };
}

const block = (db: ReturnType<typeof fakeDb>, fields: Row) => platformHandlers(db.admin, fields, kit, "admin-1", "security_manager");

Deno.test("Block everywhere needs security.manage, like the other block rules", () => {
  assertEquals(PLATFORM_PERMISSIONS.spam_admin_incident_block, "security.manage");
});

Deno.test("the incident's sender and channel become the rule's; nothing in or out shows the full sender", async () => {
  const db = fakeDb([{ id: "inc-1", channel: "call", sender: "+1 (555) 010-4477" }]);
  const p = block(db, { incidentId: "inc-1", reason: "Robocaller at many businesses" });
  const r = await p.handlers.spam_admin_incident_block() as Row;
  const rule = r.rule as Row;
  assertEquals([rule.channel, rule.value_type, rule.value, r.existing], ["call", "phone", "…4477", false]);
  assertEquals(JSON.stringify(r).includes("5550104477"), false);
  const saved = db.entries[0];
  assertEquals([saved.business_id, saved.list, saved.value, saved.source, saved.incident_id, saved.created_by], [null, "block", "5550104477", "incident", "inc-1", "admin-1"]);
  // audited, without the value
  const entry = p.audited.spam_admin_incident_block(r) as Row;
  assertEquals(entry.action, "platform.spam_incident_blocked");
  assertEquals(entry.entity_id, "rule-1");
  assertEquals(JSON.stringify(entry).includes("5550104477"), false);
  assertEquals((entry.new_data as Row).incident_id, "inc-1");
});

Deno.test("a second Block everywhere adds nothing and writes no second audit row (idempotent)", async () => {
  const db = fakeDb([{ id: "inc-1", channel: "sms", sender: "5550104477" }]);
  await block(db, { incidentId: "inc-1", reason: "spam" }).handlers.spam_admin_incident_block();
  const p = block(db, { incidentId: "inc-1", reason: "spam again" });
  const r = await p.handlers.spam_admin_incident_block() as Row;
  assertEquals(r.existing, true);
  assertEquals(db.entries.length, 1);
  assertEquals(p.audited.spam_admin_incident_block(r), null);
  // an every-channel rule already there covers it too
  const db2 = fakeDb([{ id: "inc-2", channel: "call", sender: "5550104477" }], [{ id: "r0", business_id: null, list: "block", channel: "all", value_type: "phone", value: "5550104477", removed_at: null, expires_at: null }]);
  const r2 = await block(db2, { incidentId: "inc-2", reason: "spam" }).handlers.spam_admin_incident_block() as Row;
  assertEquals([r2.existing, db2.entries.length, (r2.rule as Row).value], [true, 1, "…4477"]);
});

Deno.test("an expired rule for the same sender is ended and a new one added", async () => {
  const db = fakeDb([{ id: "inc-1", channel: "call", sender: "5550104477" }], [{ id: "old", business_id: null, list: "block", channel: "call", value_type: "phone", value: "5550104477", removed_at: null, expires_at: "2020-01-01T00:00:00Z" }]);
  const r = await block(db, { incidentId: "inc-1", reason: "back again" }).handlers.spam_admin_incident_block() as Row;
  assertEquals(r.existing, false);
  assertEquals(db.entries.filter((e) => e.removed_at == null).length, 1);
});

Deno.test("refusals: no reason, an unknown incident, a sender that can't be blocked, a bad duration", async () => {
  const db = fakeDb([{ id: "inc-1", channel: "call", sender: "unknown" }, { id: "inc-2", channel: "call", sender: "5550104477" }]);
  await assertRejects(() => block(db, { incidentId: "inc-2", reason: "  " }).handlers.spam_admin_incident_block(), InputError);
  const missing = await assertRejects(() => block(db, { incidentId: "nope", reason: "spam" }).handlers.spam_admin_incident_block(), InputError);
  assertEquals((missing as InputError).status, 404);
  const anon = await assertRejects(() => block(db, { incidentId: "inc-1", reason: "spam" }).handlers.spam_admin_incident_block(), InputError);
  assertEquals((anon as InputError).status, 409);
  await assertRejects(() => block(db, { incidentId: "inc-2", reason: "spam", hours: 0.2 }).handlers.spam_admin_incident_block(), InputError);
  assertEquals(db.entries.length, 0);
});

Deno.test("incidentBlockTarget: the same reading of a value as a typed rule; web and other incidents block every channel", () => {
  assertEquals(incidentBlockTarget("email", "Spammer@Example.com"), { channel: "email", value_type: "email", value: "spammer@example.com" });
  assertEquals(incidentBlockTarget("booking", "+1 555 010 4477"), { channel: "booking", value_type: "phone", value: "5550104477" });
  assertEquals(incidentBlockTarget("web", "5550104477"), { channel: "all", value_type: "phone", value: "5550104477" });
  assertEquals(incidentBlockTarget("call", "x@example.com"), { channel: "all", value_type: "email", value: "x@example.com" });
  for (const s of ["", "unknown", "12", null]) assertEquals(incidentBlockTarget("call", s as string), null);
});

Deno.test("the rules list hides the full value of a rule made from an incident", async () => {
  const db = fakeDb([], [
    { id: "a", business_id: null, list: "block", channel: "call", value_type: "phone", value: "5550104477", source: "incident", removed_at: null, created_at: "x" },
    { id: "b", business_id: null, list: "block", channel: "email", value_type: "domain", value: "spam.example.com", source: "manual", removed_at: null, created_at: "x" },
  ]);
  const r = await block(db, {}).handlers.spam_admin_rules() as { rules: Row[] };
  assertEquals(r.rules.map((x) => [x.value, x.from_incident]), [["…4477", true], ["spam.example.com", false]]);
});
