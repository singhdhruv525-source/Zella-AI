// business_records_get (platform.ts): each record type's count is exact, also for a business with more records than one
// read returns (CodeAnt on #816: a single read capped at 5,000 rows undercounted big businesses, UX-1). Fake values only.
import { assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { platformHandlers, type PlatformKit } from "./platform.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v) => String(v).trim(),
  InputError,
};
const BIZ = "3e000000-0000-0000-0000-00000000b101";
const OTHER = "3e000000-0000-0000-0000-00000000b102";

// A small PostgREST stand in: select, eq, order and limit over in-memory rows. Like the real server, a plain read
// returns at most 1,000 rows (max_rows) and never more than its limit; a head read with count "exact" returns the count.
type Row = Record<string, unknown>;
function fakeAdmin(tables: Record<string, Row[]>) {
  const from = (table: string) => {
    let rows = tables[table] ?? [];
    let head = false, exact = false, cap = 1000;
    const q = {
      select(_cols: string, opts?: { count?: string; head?: boolean }) { head = Boolean(opts?.head); exact = opts?.count === "exact"; return q; },
      eq(col: string, val: unknown) { rows = rows.filter((r) => r[col] === val); return q; },
      order() { return q; },
      limit(n: number) { cap = Math.min(cap, n); return q; },
      maybeSingle() { return Promise.resolve({ data: rows[0] ?? null, error: null }); },
      then(ok: (v: unknown) => unknown, bad?: (e: unknown) => unknown) {
        const answer = head ? { data: null, count: exact ? rows.length : null, error: null } : { data: rows.slice(0, cap), count: exact ? rows.length : null, error: null };
        return Promise.resolve(answer).then(ok, bad);
      },
    };
    return q;
  };
  return { from } as unknown as SupabaseClient;
}

const records = (business: string, type: string, n: number) => Array.from({ length: n }, () => ({ business_id: business, type_key: type }));

Deno.test("business_records_get: every type's count is exact, beyond one read's row limit, and only this business's", async () => {
  const admin = fakeAdmin({
    businesses: [{ id: BIZ, onboarding_status: "active" }],
    crm_record_types: [
      { business_id: BIZ, key: "properties", singular: "Property", plural: "Properties", icon: "home", enabled: true, position: 1, preset_key: "plumbing" },
      { business_id: BIZ, key: "equipment", singular: "Equipment", plural: "Equipment", icon: "build", enabled: true, position: 2, preset_key: "plumbing" },
      { business_id: BIZ, key: "warranties", singular: "Warranty", plural: "Warranties", icon: "verified", enabled: false, position: 3, preset_key: "plumbing" },
    ],
    crm_records: [...records(BIZ, "properties", 7000), ...records(BIZ, "equipment", 1200), ...records(OTHER, "warranties", 50)],
  });
  const out = await platformHandlers(admin, { businessId: BIZ }, kit, "user", "zella_owner").handlers.business_records_get() as
    { types: { key: string; records: number }[] };
  assertEquals(out.types.map((t) => [t.key, t.records]), [["properties", 7000], ["equipment", 1200], ["warranties", 0]]);
});
