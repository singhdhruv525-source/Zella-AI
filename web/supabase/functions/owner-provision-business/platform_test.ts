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

Deno.test("industry preset saves keep private fields private on updates and general copies", async () => {
  const type = (key: string, fields: unknown[]) => ({
    key, singular: "Item", plural: "Items", fields, statuses: [{ key: "open", label: "Open" }],
  });
  const field = (key: string, flags = {}) => ({ key, label: "Detail", type: "text", ...flags });
  const updatedAt = "2026-11-01T00:00:00.000Z";
  for (const mode of ["update", "copy", "concurrent update", "concurrent copy"]) {
    const copy = mode.endsWith("copy");
    const row = {
      key: copy ? "other" : "test",
      match: copy ? [] : ["test"],
      config: { types: [type("items", [field("one", { sensitive: true }), field("two", { sensitive: true })])] },
      updated_at: updatedAt,
    };
    const writes: typeof row.config[] = [];
    const filters: unknown[][] = [];
    const admin = {
      from: (table: string) => ({
        select: () => ({
          eq: () => ({ maybeSingle: async () => ({ data: { id: "business", name: "Test", slug: "test" } }) }),
          order: async () => ({ data: [row] }),
          like: async () => ({ data: mode === "concurrent copy" ? [{ key: "test", match: ["test"] }] : [] }),
          then: (resolve: (value: unknown) => unknown) => resolve({ data: table === "industries" ? [] : [row] }),
        }),
        update: ({ config }: typeof row) => {
          const query = {
            eq: (...args: unknown[]) => { filters.push(args); return query; },
            select: async () => {
              if (mode === "concurrent update") return { data: [] };
              writes.push(config);
              return { data: [{ key: row.key }] };
            },
          };
          return query;
        },
        insert: async ({ config }: typeof row) => { writes.push(config); return {}; },
      }),
    } as unknown as SupabaseClient;
    const types = [
      type("items", [field("one"), field("two", { sensitive: false }), field("three", { sensitive: true })]),
      type("other_items", [field("one"), field("three", { sensitive: "true" })]),
    ];
    const run = platformHandlers(admin, { types }, kit).handlers.industry_records_save;
    if (mode.startsWith("concurrent")) {
      assertEquals((await assertRejects(run, InputError)).status, 409);
      assertEquals(writes, []);
    } else {
      const result = await run() as { created: boolean };
      assertEquals(result.created, copy);
      assertEquals(writes.length, 1);
      assertEquals(writes[0].types.map((t) => t.fields), [
        ["one", "two", "three"].map((key) => field(key, { sensitive: true })),
        [field("one"), field("three")],
      ]);
    }
    if (!copy) assertEquals(filters, [["key", "test"], ["updated_at", updatedAt]]);
  }
});
