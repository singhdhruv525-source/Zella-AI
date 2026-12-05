// Assigning a number (settings.ts number_assign) never moves an existing number to another business: that is a number
// move, prepared with consent, approved by the owner or the partner and held 24 hours (sql/zella_number_moves.sql).
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { settingsHandlers } from "./settings.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, f = false) => typeof v === "boolean" ? v : f,
  obj: (v: unknown) => v && typeof v === "object" ? v as Record<string, unknown> : {},
  requireId: (v: unknown) => String(v), InputError,
} as never;
const ctx = { userId: "signed-in-admin", role: "platform_operations", platformOwner: false, aal: "aal2", mfa: true };

// One number, owned by business-a. Records every write and the filters it carried.
function db() {
  const writes: { op: string; filters: [string, unknown][] }[] = [];
  const admin = {
    from: () => {
      let op = "select"; const filters: [string, unknown][] = [];
      const c: Record<string, unknown> = {};
      c.select = () => c; c.eq = (col: string, v: unknown) => { filters.push([col, v]); return c; };
      c.update = () => { op = "update"; return c; }; c.insert = () => { op = "insert"; return c; };
      c.maybeSingle = () => Promise.resolve({ data: { business_id: "business-a", e164: "+15125550201", status: "active" }, error: null });
      c.single = () => { writes.push({ op, filters: [...filters] }); return Promise.resolve({ data: { id: "number-1" }, error: null }); };
      return c;
    },
  } as unknown as SupabaseClient;
  return { admin, writes };
}

Deno.test("number_assign refuses to give an existing number to another business (409), and writes nothing", async () => {
  const d = db();
  const h = settingsHandlers(d.admin, { id: "number-1", businessId: "business-b", e164: "+15125550201", reason: "Move it" }, ctx, kit);
  const e = await assertRejects(() => h.handlers.number_assign() as Promise<unknown>, InputError) as InputError;
  assertEquals(e.status, 409);
  assertEquals(d.writes, []);
});

Deno.test("number_assign still edits a number within its own business, and only while it is still that business's", async () => {
  const d = db();
  const h = settingsHandlers(d.admin, { id: "number-1", businessId: "business-a", e164: "+15125550201", label: "Main" }, ctx, kit);
  await h.handlers.number_assign();
  assertEquals(d.writes, [{ op: "update", filters: [["id", "number-1"], ["business_id", "business-a"]] }]);
});
