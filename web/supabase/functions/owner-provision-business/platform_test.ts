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

// Industry records editor saves (CodeRabbit PRs #225 and #250; PRV-3): a private field stays private, and a save based
// on a copy someone else changed meanwhile is refused instead of overwriting it.
Deno.test("industry record type saves keep private fields private and refuse a save over someone else's change", async () => {
  const type = (key: string, fields: unknown[]) => ({ key, singular: "Item", plural: "Items", fields, statuses: [{ key: "open", label: "Open" }] });
  const field = (key: string, flags = {}) => ({ key, label: "Detail", type: "text", ...flags });
  const stamp = "2026-11-01T00:00:00.123456+00:00";
  const stored = [type("items", [field("one", { sensitive: true }), field("two", { sensitive: true }), field("plain")])];
  const run = async (mode: string, types: unknown[], extra: Record<string, unknown> = {}) => {
    const copy = mode.includes("copy");
    const row = { key: copy ? "other" : "test", match: copy ? [] : ["test"], config: { types: stored }, updated_at: stamp };
    const writes: { config: { types: { fields: unknown[] }[] }; updated_at?: string }[] = [];
    const filters: unknown[][] = [];
    const copies: { p_key: string; p_match: string[]; p_general_updated_at: string | null }[] = [];
    const admin = {
      from: (table: string) => ({
        select: () => ({
          eq: () => ({ maybeSingle: async () => ({ data: { id: "industry", name: "Test", slug: "test" }, error: null }) }),
          order: async () => ({ data: [row], error: null }),
          like: async () => ({ data: mode === "copy, someone else made it" ? [{ key: "test", match: ["test"] }] : [], error: null }),
          then: (resolve: (v: unknown) => unknown) => resolve({ data: table === "industries" ? [] : [row], error: null }),
        }),
        update: (values: typeof writes[number]) => {
          const q = {
            eq: (...a: unknown[]) => (filters.push(a), q),
            select: async () => {
              if (mode === "update, someone else saved") return { data: [], error: null };
              if (mode === "update, database refuses") return { data: null, error: { message: "PRIVATE_FIELD_STAYS_PRIVATE" } };
              writes.push(values); return { data: [{ key: row.key }], error: null };
            },
          };
          return q;
        },
        // a first copy is never a plain insert: it goes through zella_industry_preset_copy (CodeAnt, PR #264)
        insert: () => { throw new Error("a first copy must use zella_industry_preset_copy"); },
      }),
      rpc: async (fn: string, args: { p_key: string; p_match: string[]; p_config: typeof writes[number]["config"]; p_general_updated_at: string | null }) => {
        if (fn !== "zella_industry_preset_copy") throw new Error(`unexpected rpc ${fn}`);
        copies.push(args);
        // two first saves at once picked the same free key: the second hits the primary key
        if (mode === "copy, same key at once") return { data: null, error: { code: "23505", message: "duplicate key value violates unique constraint" } };
        // the general set was saved between this save's read and its copy: the database says so under its lock
        if (mode === "copy, general saved at once" || args.p_general_updated_at !== row.updated_at) return { data: "GENERAL_CHANGED", error: null };
        writes.push({ config: args.p_config }); return { data: "ok", error: null };
      },
    } as unknown as SupabaseClient;
    const handlers = platformHandlers(admin, { industryId: "industry", types, ...extra }, kit).handlers;
    return { call: handlers.industry_records_save, get: handlers.industry_records_get, writes, filters, copies };
  };
  // the editor sends the flag it has; an older editor sends none: either way the stored private fields stay private,
  // and a new private field is kept
  const sent = [type("items", [field("one"), field("two", { sensitive: false }), field("plain"), field("three", { sensitive: true })]),
    type("other_items", [field("one")])];
  const expected = [
    ["one", "two"].map((k) => field(k, { sensitive: true })).concat([field("plain"), field("three", { sensitive: true })]),
    [field("one")],
  ];
  for (const mode of ["update", "copy"]) {
    const { call, writes, filters } = await run(mode, sent);
    assertEquals((await call() as { created: boolean }).created, mode === "copy");
    assertEquals(writes.length, 1);
    assertEquals(writes[0].config.types.map((t) => t.fields), expected);
    if (mode === "update") {
      // written only over the copy this save read, with a newer time
      assertEquals(filters, [["key", "test"], ["updated_at", stamp]]);
      assertEquals(Date.parse(writes[0].updated_at!) > Date.parse(stamp), true);
    }
  }
  // a flag that isn't true or false is refused before anything is written
  {
    const { call, writes } = await run("update", [type("items", [field("one", { sensitive: "yes" })])]);
    assertEquals((await assertRejects(call, InputError)).status, 400);
    assertEquals(writes, []);
  }
  // someone else saved in between, or made the industry's own set first, or the database refused: 409, nothing written
  for (const mode of ["update, someone else saved", "copy, someone else made it", "update, database refuses"]) {
    const { call, writes } = await run(mode, sent);
    assertEquals((await assertRejects(call, InputError)).status, 409);
    assertEquals(writes, []);
  }
  // the first copy is checked and written in one step by the database, against the general set's version this save
  // read (or the one the editor loaded): a save of the general set in between is the same 409 (CodeAnt, PR #264)
  {
    const { call, copies } = await run("copy", sent);
    await call();
    assertEquals(copies.map((c) => [c.p_key, c.p_match, c.p_general_updated_at]), [["test", ["test"], stamp]]);
  }
  {
    const { call, writes } = await run("copy, general saved at once", sent);
    assertEquals((await assertRejects(call, InputError)).status, 409);
    assertEquals(writes, []);
  }
  // two first saves at once that pick the same key: the second is the same 409, never a 500 (CodeAnt, PR #264)
  {
    const { call, writes } = await run("copy, same key at once", sent);
    assertEquals((await assertRejects(call, InputError)).status, 409);
    assertEquals(writes, []);
  }
  // the editor sends the version it loaded: a page loaded before someone else's save is refused even though this save
  // reads the newer row, and a page that loaded the general set is refused once the industry has its own set
  // (CodeAnt, PR #264)
  for (const [mode, updatedAt] of [["update", "2026-10-01T00:00:00+00:00"], ["update", null], ["copy", stamp]] as const) {
    const { call, writes } = await run(mode, sent, { updatedAt });
    assertEquals((await assertRejects(call, InputError)).status, 409, `${mode} ${updatedAt}`);
    assertEquals(writes, []);
  }
  for (const [mode, updatedAt] of [["update", stamp], ["copy", null]] as const) {
    const { call, writes } = await run(mode, sent, { updatedAt });
    await call();
    assertEquals(writes.length, 1, `${mode} ${updatedAt}`);
  }
  // a version that isn't a time or null is refused before anything is written
  {
    const { call, writes } = await run("update", sent, { updatedAt: 5 });
    assertEquals((await assertRejects(call, InputError)).status, 400);
    assertEquals(writes, []);
  }
  // an industry on the general set: the editor also sends the general set's version, so a page loaded before someone
  // changed the general set never copies the old types into the industry's own set (CodeAnt, PR #264)
  {
    const { call, writes } = await run("copy", sent, { updatedAt: null, generalUpdatedAt: "2026-10-01T00:00:00+00:00" });
    assertEquals((await assertRejects(call, InputError)).status, 409);
    assertEquals(writes, []);
  }
  {
    const { call, writes } = await run("copy", sent, { updatedAt: null, generalUpdatedAt: stamp });
    await call();
    assertEquals(writes.length, 1);
  }
  {
    const { call, writes } = await run("copy", sent, { updatedAt: null, generalUpdatedAt: "soon" });
    assertEquals((await assertRejects(call, InputError)).status, 400);
    assertEquals(writes, []);
  }
  // the editor gets that version from industry_records_get: the general set's time while the industry uses it, else null
  for (const mode of ["copy", "update"]) {
    const { get } = await run(mode, sent);
    assertEquals((await get() as { generalUpdatedAt: string | null }).generalUpdatedAt, mode === "copy" ? stamp : null, mode);
  }
});
