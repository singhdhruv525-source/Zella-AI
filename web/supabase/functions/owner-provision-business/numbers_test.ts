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

// One number, owned by business-a (with a saved voice provider ID when vapi is given). Records every write and the
// filters it carried; writeError is what the database answers to the write.
function db(opts: { vapi?: string | null; writeError?: string } = {}) {
  const writes: { op: string; filters: [string, unknown][] }[] = [];
  const admin = {
    from: () => {
      let op = "select"; const filters: [string, unknown][] = [];
      const c: Record<string, unknown> = {};
      c.select = () => c; c.eq = (col: string, v: unknown) => { filters.push([col, v]); return c; };
      c.update = () => { op = "update"; return c; }; c.insert = () => { op = "insert"; return c; };
      c.maybeSingle = () => Promise.resolve({ data: { business_id: "business-a", e164: "+15125550201", vapi_phone_number_id: opts.vapi ?? null, status: "active" }, error: null });
      c.single = () => {
        writes.push({ op, filters: [...filters] });
        return Promise.resolve(opts.writeError ? { data: null, error: { message: opts.writeError } } : { data: { id: "number-1" }, error: null });
      };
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

// A registered number's routing identifiers never change in place (sql/zella_phone_routing_identity.sql): calls are
// bound to a business by them, and a number changes business only through an approved number move.
Deno.test("number_assign refuses to change a registered number in place (409), and writes nothing", async () => {
  const d = db();
  const h = settingsHandlers(d.admin, { id: "number-1", businessId: "business-a", e164: "+15125550299", label: "Main" }, ctx, kit);
  const e = await assertRejects(() => h.handlers.number_assign() as Promise<unknown>, InputError) as InputError;
  assertEquals(e.status, 409);
  assertEquals(d.writes, []);
});

Deno.test("number_assign refuses to replace or clear a saved voice provider ID (409), and writes nothing", async () => {
  for (const vapiPhoneNumberId of ["vapi-test-other", ""]) {
    const d = db({ vapi: "vapi-test-saved" });
    const h = settingsHandlers(d.admin, { id: "number-1", businessId: "business-a", e164: "+15125550201", vapiPhoneNumberId }, ctx, kit);
    const e = await assertRejects(() => h.handlers.number_assign() as Promise<unknown>, InputError) as InputError;
    assertEquals([e.status, d.writes], [409, []]);
  }
});

Deno.test("number_assign still links a number to voice the first time, and keeps a saved ID it is sent again", async () => {
  for (const vapi of [null, "vapi-test-saved"]) {
    const d = db({ vapi });
    const h = settingsHandlers(d.admin, { id: "number-1", businessId: "business-a", e164: "+15125550201", vapiPhoneNumberId: "vapi-test-saved" }, ctx, kit);
    await h.handlers.number_assign();
    assertEquals(d.writes, [{ op: "update", filters: [["id", "number-1"], ["business_id", "business-a"]] }]);
  }
});

Deno.test("number_assign answers the database's refusal with the same plain 409", async () => {
  const d = db({ writeError: "PHONE_ROUTING_ID_IMMUTABLE" });
  const h = settingsHandlers(d.admin, { id: "number-1", businessId: "business-a", e164: "+15125550201", vapiPhoneNumberId: "vapi-test-new" }, ctx, kit);
  const e = await assertRejects(() => h.handlers.number_assign() as Promise<unknown>, InputError) as InputError;
  assertEquals(e.status, 409);
});

// D-89: a released number goes to a different business only through an approved number move
// (sql/zella_released_number_moves.sql refuses it with NUMBER_RELEASED_ELSEWHERE).
Deno.test("number_assign answers a released number's refusal with a plain 409 that names the number move", async () => {
  const d = db({ writeError: "NUMBER_RELEASED_ELSEWHERE" });
  const h = settingsHandlers(d.admin, { businessId: "business-b", e164: "+15125550201", label: "Main" }, ctx, kit);
  const e = await assertRejects(() => h.handlers.number_assign() as Promise<unknown>, InputError) as InputError;
  assertEquals(e.status, 409);
  assertEquals(/number move/.test(e.message), true);
});

// CodeAnt on #266: a refusal for the voice line ID alone names the ID, never says the number was released
Deno.test("number_assign answers a released voice line ID's refusal with its own words, not the number's", async () => {
  const d = db({ writeError: "PHONE_ID_RELEASED_ELSEWHERE" });
  const h = settingsHandlers(d.admin, { businessId: "business-b", e164: "+15125550202", label: "Main", vapiPhoneNumberId: "vapi-test-rel" }, ctx, kit);
  const e = await assertRejects(() => h.handlers.number_assign() as Promise<unknown>, InputError) as InputError;
  assertEquals(e.status, 409);
  assertEquals(/voice line ID/.test(e.message) && /number move/.test(e.message), true);
  assertEquals(/This number was released/.test(e.message), false);
});
