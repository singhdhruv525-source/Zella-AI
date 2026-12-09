// Assigning a number (settings.ts number_assign) is the database's rule (sql/zella_admin_number_assign.sql, #169 rebuild
// R4): the edge checks the input and passes the admin it verified; it never writes business_phone_numbers itself and
// never moves a number to another business, which is a number move (consent, the owner or the partner, a 24 hour hold).
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { NUMBER_ASSIGN_NOT_INSTALLED, settingsHandlers } from "./settings.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, f = false) => typeof v === "boolean" ? v : f,
  obj: (v: unknown) => v && typeof v === "object" ? v as Record<string, unknown> : {},
  requireId: (v: unknown) => String(v), InputError,
} as never;
const ctx = { userId: "signed-in-admin", role: "platform_operations", platformOwner: false, aal: "aal2", mfa: true };

// The database: records every rpc and every direct table write; answers the rpc with `answer`.
function db(answer: { data?: unknown; error?: { message: string; code?: string } } = {}) {
  const rpcs: [string, Record<string, unknown>][] = []; const tables: string[] = [];
  const admin = {
    rpc: (fn: string, args: Record<string, unknown>) => { rpcs.push([fn, args]); return Promise.resolve({ data: answer.data ?? null, error: answer.error ?? null }); },
    from: (t: string) => { tables.push(t); throw new Error(`a direct write to ${t}`); },
  } as unknown as SupabaseClient;
  return { admin, rpcs, tables };
}
const run = (d: ReturnType<typeof db>, fields: Record<string, unknown>) => settingsHandlers(d.admin, fields, ctx, kit).handlers.number_assign() as Promise<Record<string, unknown>>;
const OK = { id: "number-1", business_id: "business-a", e164: "+15125550201", status: "active", before: null, after: { e164: "+15125550201" } };

Deno.test("number_assign asks the database, naming the admin it verified, and never writes the table itself", async () => {
  const d = db({ data: OK });
  const r = await run(d, { businessId: "business-a", e164: "+1 (512) 555-0201", vapiPhoneNumberId: "vapi-1", label: "Main", reason: "The business asked" });
  assertEquals(d.rpcs, [["zella_admin_number_assign", { p_actor: "signed-in-admin", p_business: "business-a", p_e164: "+15125550201",
    p_vapi_id: "vapi-1", p_label: "Main", p_number: null, p_reason: "The business asked", p_ip: null, p_user_agent: null }]]);
  assertEquals(d.tables, []);
  assertEquals([r.id, r.business_id], ["number-1", "business-a"]);
});

Deno.test("an edit passes the number id; the database keeps it in its own business", async () => {
  const d = db({ data: OK });
  await run(d, { id: "number-1", businessId: "business-a", e164: "+15125550201", label: "Main" });
  assertEquals(d.rpcs[0][1].p_number, "number-1");
});

Deno.test("an id that isn't text is refused, never sent as a new number (CodeAnt on #607)", async () => {
  for (const id of [42, { id: "number-1" }, ["number-1"], true]) {
    const d = db({ data: OK });
    const e = await assertRejects(() => run(d, { id, businessId: "business-a", e164: "+15125550201", reason: "The business asked" }), InputError) as InputError;
    assertEquals(e.status, 400, String(id)); assertEquals(d.rpcs, [], `id ${JSON.stringify(id)} reached the database`);
  }
});

Deno.test("the request's IP address and user agent go to the database's audit row (CodeAnt nitpick on #607)", async () => {
  const d = db({ data: OK });
  await settingsHandlers(d.admin, { businessId: "business-a", e164: "+15125550201", reason: "The business asked" },
    { ...ctx, ip: "203.0.113.7", userAgent: "Test browser" }, kit).handlers.number_assign();
  assertEquals([d.rpcs[0][1].p_ip, d.rpcs[0][1].p_user_agent], ["203.0.113.7", "Test browser"]);
});

Deno.test("another business's number is a number move: 409 with words that say so, nothing written", async () => {
  const d = db({ error: { message: "NUMBER_MOVE_REQUIRED" } });
  const e = await assertRejects(() => run(d, { id: "number-1", businessId: "business-b", e164: "+15125550201" }), InputError) as InputError;
  assertEquals(e.status, 409); assert(e.message.includes("number move"), e.message);
  assertEquals(d.tables, []);
});

Deno.test("the database's refusals keep their words and status", async () => {
  for (const [code, words, status] of [["NOT_ALLOWED", "telephony.manage", 403], ["PHONE_NUMBER_LIMIT_REACHED", "plan doesn't include another", 409],
    ["NUMBER_RELEASE_OPEN", "open release order", 409], ["ALREADY_ASSIGNED", "already has this number", 409], ["NUMBER_IN_USE", "already assigned", 409],
    ["BUSINESS_CLOSED", "canceled", 409], ["BUSINESS_NOT_AVAILABLE", "This business is paused, so it can't get a number or change one. Nothing was changed.", 409], ["NOT_FOUND", "not found", 404], ["INVALID_NUMBER", "country code", 400],
    ["PHONE_ROUTING_ID_IMMUTABLE", "can't be changed", 409], ["NUMBER_RELEASED_ELSEWHERE", "number move", 409],
    ["REASON_REQUIRED", "Give a reason", 400]] as [string, string, number][]) {
    const e = await assertRejects(() => run(db({ error: { message: code } }), { businessId: "business-a", e164: "+15125550201" }), InputError) as InputError;
    assert(e.message.includes(words), `${code}: ${e.message}`); assertEquals(e.status, status, code);
  }
});

Deno.test("before the migration is applied it says so and never falls back to a direct write", async () => {
  const d = db({ error: { message: "Could not find the function public.zella_admin_number_assign", code: "PGRST202" } });
  const e = await assertRejects(() => run(d, { businessId: "business-a", e164: "+15125550201" }), InputError) as InputError;
  assertEquals([e.message, e.status], [NUMBER_ASSIGN_NOT_INSTALLED, 503]);
  assertEquals(d.tables, []);
});

Deno.test("a badly typed number is refused before the database is asked", async () => {
  const d = db({ data: OK });
  await assertRejects(() => run(d, { businessId: "business-a", e164: "5550201" }), InputError);
  assertEquals(d.rpcs, []);
});

// CodeAnt on #266: a refusal for the voice line ID alone names the ID, never says the number was released
// (sql/zella_released_number_moves.sql's PHONE_ID_RELEASED_ELSEWHERE, passed through zella_admin_number_assign)
Deno.test("number_assign answers a released voice line ID's refusal with its own words, not the number's", async () => {
  const d = db({ error: { message: "PHONE_ID_RELEASED_ELSEWHERE" } });
  const e = await assertRejects(() => run(d, { businessId: "business-b", e164: "+15125550202", vapiPhoneNumberId: "vapi-test-rel" }), InputError) as InputError;
  assertEquals(e.status, 409);
  assert(/voice line ID/.test(e.message) && /number move/.test(e.message), e.message);
  assert(!/This number was released/.test(e.message), e.message);
  assertEquals(d.tables, []);
});

// CodeAnt nitpick on #607: an overlong reason was cut to 300 characters before the database saw it, so the admin got
// success while the audit log kept a reason they never wrote. The edge passes the whole reason (trimmed only); the
// database refuses it (REASON_TOO_LONG), and the admin reads that refusal in plain words.
Deno.test("an overlong reason reaches the database whole, never cut short", async () => {
  const long = "x".repeat(301);
  const d = db({ data: OK });
  await run(d, { businessId: "business-a", e164: "+15125550201", reason: `  ${long}  ` });
  assertEquals(d.rpcs.length, 1);
  assertEquals(d.rpcs[0][1].p_reason, long);
});
Deno.test("the database's REASON_TOO_LONG reads in plain words, and nothing is written", async () => {
  const d = db({ error: { message: "REASON_TOO_LONG" } });
  const e = await assertRejects(() => run(d, { businessId: "business-a", e164: "+15125550201", reason: "x".repeat(301) }), InputError) as InputError;
  assertEquals(e.status, 400);
  assertEquals(e.message, "The reason is longer than 300 characters. Shorten it and try again. Nothing was changed.");
  assertEquals(d.tables, []);
});

// CodeAnt on #607: the voice provider's number ID was cut to 100 characters and the label to 60 before the database saw
// them, and a cut ID is a wrong ID; a number was cut to 20 characters before its check, so a longer, invalid entry could
// become a different valid number. Each goes whole (trimmed only); the database or the number check refuses it.
Deno.test("an overlong voice ID and label reach the database whole, never cut short", async () => {
  const vapi = "v".repeat(101), label = "l".repeat(61);
  const d = db({ data: OK });
  await run(d, { businessId: "business-a", e164: "+15125550201", vapiPhoneNumberId: ` ${vapi} `, label: ` ${label} `, reason: "The business asked" });
  assertEquals([d.rpcs[0][1].p_vapi_id, d.rpcs[0][1].p_label], [vapi, label]);
});
Deno.test("a number longer than its check allows is refused, never cut into a different number", async () => {
  const d = db({ data: OK });
  await assertRejects(() => run(d, { businessId: "business-a", e164: "+1 (512) 555-0201999999" }), InputError);
  assertEquals(d.rpcs, []);
});
Deno.test("the database's PHONE_ID_TOO_LONG and LABEL_TOO_LONG read in plain words, and nothing is written", async () => {
  for (const [code, words] of [
    ["PHONE_ID_TOO_LONG", "The voice provider's number ID is longer than 100 characters. Check it and try again. Nothing was changed."],
    ["LABEL_TOO_LONG", "The label is longer than 60 characters. Shorten it and try again. Nothing was changed."],
  ]) {
    const d = db({ error: { message: code } });
    const e = await assertRejects(() => run(d, { businessId: "business-a", e164: "+15125550201" }), InputError) as InputError;
    assertEquals([e.status, e.message], [400, words]);
    assertEquals(d.tables, []);
  }
});
