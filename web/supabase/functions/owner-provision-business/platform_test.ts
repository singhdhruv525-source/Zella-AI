import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { platformHandlers, type PlatformKit } from "./platform.ts";
class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: () => "business", InputError,
};

function presetSave(sensitive: Record<string, unknown>, fallback = false, concurrent = false) {
  const status = { key: "open", label: "Open" };
  const field = { key: "access", label: "Access instructions", type: "text" };
  const type = { key: "properties", singular: "Property", plural: "Properties", statuses: [status] };
  const otherType = { ...type, key: "jobs", fields: [field] };
  const preset = {
    key: fallback ? "other" : "property",
    match: fallback ? [] : ["property"],
    config: { types: [{ ...type, fields: [{ ...field, sensitive: true }] }, otherType] },
    updated_at: "2026-12-01T12:00:00.001Z",
  };
  const industry = { id: "industry", name: "Property", slug: "property" };
  const downgrades = (types: { key: string; fields?: Record<string, unknown>[] }[]) =>
    types.some((t) => t.key === "properties" && (t.fields ?? []).some((f) => f.key === "access" && f.sensitive !== true));
  const writes: unknown[] = [];
  const filters: unknown[][] = [];
  const admin = { from: (table: string) => table === "industries" ? {
    select: () => ({
      data: [industry],
      eq: () => ({ maybeSingle: async () => ({ data: industry }) }),
    }),
  } : {
    select: () => ({ order: async () => ({ data: [preset] }), like: async () => ({ data: [] }) }),
    // the database's guard (sql/zella_preset_privacy_guard.sql): a private field sent as not private is refused
    insert: async ({ config }: typeof preset) => {
      if (downgrades(config.types)) return { error: { message: "PRIVATE_FIELD_STAYS_PRIVATE" } };
      writes.push(config.types); return {};
    },
    update: ({ config }: typeof preset) => {
      const query = {
        eq: (...args: unknown[]) => { filters.push(args); return query; },
        select: async () => {
          if (downgrades(config.types)) return { data: null, error: { message: "PRIVATE_FIELD_STAYS_PRIVATE" } };
          if (!concurrent) writes.push(config.types);
          return { data: concurrent ? [] : [{ key: preset.key }] };
        },
      };
      return query;
    },
  } } as unknown as SupabaseClient;
  const edited = { ...field, label: "Entry code", type: "longtext" };
  // Reorder types and reuse the same field key in a separate type to check the scope of the match.
  const input = { types: [otherType, { ...type, fields: [{ key: "notes", label: "Notes", type: "text", sensitive: true }, { ...edited, ...sensitive }] }] };
  const run = platformHandlers(admin, input, kit).handlers.industry_records_save;
  return { run, writes, filters, preset, edited };
}

Deno.test("preset edits retain private fields by type and field key for legacy and current callers", async () => {
  for (const fallback of [false, true]) {
    for (const sensitive of [{}, { sensitive: true }]) {
      const { run, writes, filters, preset, edited } = presetSave(sensitive, fallback);
      await run();
      assertEquals(writes.length, 1);
      const types = writes[0] as { fields: Record<string, unknown>[] }[];
      assertEquals(types[0].fields, [{ key: "access", label: "Access instructions", type: "text" }]);
      assertEquals(types[1].fields, [{ key: "notes", label: "Notes", type: "text", sensitive: true }, { ...edited, sensitive: true }]);
      assertEquals(filters, fallback ? [] : [["key", preset.key], ["updated_at", preset.updated_at]]);
    }
  }
});

Deno.test("preset saves refuse downgrades, invalid flags and concurrent updates without writing", async () => {
  for (const [sensitive, status, message] of [[false, 409, "must stay private"], ["true", 400, "must be true or false"], [null, 400, "must be true or false"]] as const) {
    const { run, writes } = presetSave({ sensitive });
    const error = await assertRejects(run, InputError, message);
    assertEquals(error.status, status);
    assertEquals(writes, []);
  }
  const { run, writes } = presetSave({}, false, true);
  const error = await assertRejects(run, InputError, "changed while you were saving");
  assertEquals(error.status, 409);
  assertEquals(writes, []);
});

Deno.test("live switches: off works with boolean values; on is never one person's write here (R2)", async () => {
  for (const field of ["live", "ai_live"]) {
    const key = field === "live" ? "spam_workflow_live" : "spam_ai_live";
    for (const role of [null, "admin", "zella_owner", "super_admin"]) {
      for (const [value, reason, wasOn] of [[true, "  approved  ", false], [true, " a ", false], [true, "approved", true], [false, "", false], [false, "stop", true], ["true", "approved", false], [1, "approved", false], [null, "approved", false]] as const) {
        const writes: unknown[] = [];
        const before = wasOn ? [{ key, value: true }] : [];
        const admin = { from: () => ({
          select: () => ({ in: async () => ({ data: before, error: null }) }),
          upsert: async (rows: unknown) => { writes.push(rows); return { error: null }; },
        }) } as unknown as SupabaseClient;
        const run = platformHandlers(admin, { automation: { [field]: value }, reason }, kit, "user", role).handlers.spam_admin_automation_save;
        if (typeof value !== "boolean" || (value && !wasOn)) {
          const err = await assertRejects(run, InputError);
          assertEquals((err as InputError).status, typeof value !== "boolean" ? 400 : 409);
          assertEquals(writes, []);
        } else {
          // a switch already in the state asked for is not written (the database guard refuses any write of true)
          const same = value === true && wasOn;
          assertEquals(await run(), { before: wasOn ? { [key]: true } : {}, after: same ? {} : { [key]: value }, reason: String(reason).trim() || null });
          assertEquals(writes.length, same ? 0 : 1);
        }
      }
    }
  }
});
Deno.test("switching one spam switch off while the other stays on writes only the one that changes", async () => {
  const writes: unknown[] = [];
  const admin = { from: () => ({
    select: () => ({ in: async () => ({ data: [{ key: "spam_workflow_live", value: true }, { key: "spam_ai_live", value: true }], error: null }) }),
    upsert: async (rows: unknown) => { writes.push(rows); return { error: null }; },
  }) } as unknown as SupabaseClient;
  const run = platformHandlers(admin, { automation: { live: true, ai_live: false }, reason: "AI off" }, kit, "user", "admin").handlers.spam_admin_automation_save;
  const r = await run() as { after: Record<string, unknown> };
  assertEquals(r.after, { spam_ai_live: false });
  assertEquals(writes.length, 1);
  assertEquals((writes[0] as { key: string }[]).map((w) => w.key), ["spam_ai_live"]);
});
Deno.test("applying a CRM preset requires an inserted count and preserves RPC errors", async () => {
  for (const count of [0, 2, -1]) {
    const admin = {
      from: (table: string) => ({ select: () => ({ eq: () => ({
        maybeSingle: async () => ({ data: { id: "business" }, error: null }),
        limit: async () => ({ data: [], error: null }),
      }) }) }),
      rpc: async () => ({ data: count, error: count === -1 ? new Error("RPC failure") : null }),
    } as unknown as SupabaseClient;
    const run = platformHandlers(admin, { applyPreset: true }, kit).handlers.business_records_save;
    if (count === -1) await assertRejects(run, Error, "RPC failure");
    else if (!count) await assertRejects(run, InputError, "No record types");
    else assertEquals(await run(), { businessId: "business", changes: [{ applied_preset: true, count: 2 }] });
  }
});
Deno.test("documents queue: an optional business filter narrows the list and the totals (BIZ-31)", async () => {
  const BIZ = "3e000000-0000-0000-0000-00000000b000";
  for (const businessId of [undefined, BIZ, "not-an-id"]) {
    // each query's own filters, so each one is checked for the business
    const queries: { table: string; filters: unknown[][] }[] = [];
    const chain = (table: string, rows: unknown[]) => {
      const filters: unknown[][] = []; queries.push({ table, filters });
      const c: Record<string, unknown> = {};
      for (const f of ["select", "neq", "order", "limit", "in"]) c[f] = () => c;
      c.eq = (...a: unknown[]) => (filters.push(a), c);
      c.then = (resolve: (v: unknown) => unknown) => resolve({ data: rows, error: null });
      return c;
    };
    const admin = { from: (t: string) => chain(t, t === "businesses" ? [{ id: BIZ, name: "Test" }] : [{ business_id: BIZ, status: "pending_review" }]) } as unknown as SupabaseClient;
    const strict = { ...kit, requireId: (v: unknown) => { if (typeof v !== "string" || v.length !== 36) throw new InputError("A valid business is required"); return v; } };
    const run = platformHandlers(admin, { businessId }, strict).handlers.documents_queue;
    if (businessId === "not-an-id") { await assertRejects(run, InputError, "valid business"); continue; }
    const out = await run() as { businessId: string | null; totals: Record<string, number> };
    assertEquals(out.businessId, businessId ?? null);
    // the document query and the totals query (every documents query) each filter on exactly this business
    const docQueries = queries.filter((q) => q.table === "business_verification_documents");
    assertEquals(docQueries.length, 2);
    for (const q of docQueries) assertEquals(q.filters.filter((f) => f[0] === "business_id"), businessId ? [["business_id", businessId]] : []);
    assertEquals(out.totals.pending_review, 1);
  }
});
