// Closed days in Create Business (owner, 14 Dec 2026, step 5): each action asks the one database function that decides
// (sql/zella_setup_closures.sql), with the signed in admin as the actor (never one from the request), checks the shape
// of the input first, and turns the database's refusals into words with their status.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { CLOSURE_PERMISSIONS, closureHandlers } from "./closures.ts";
import { permissionFor } from "./index.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v: unknown) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v: unknown) => { if (typeof v !== "string" || !/^[0-9a-f-]{36}$/.test(v)) throw new InputError("Missing id"); return v; }, InputError,
} as never;
type Json = Record<string, unknown>;
const B = "d3000000-0000-0000-0000-000000000001", C = "d3000000-0000-0000-0000-000000000002";
function db(answer: () => { data?: unknown; error?: string } = () => ({ data: "ok" })) {
  const calls: [string, Json][] = [];
  const admin = { rpc: (fn: string, args: Json) => { calls.push([fn, args]); const a = answer(); return Promise.resolve({ data: a.data ?? null, error: a.error ? { message: a.error } : null }); } } as unknown as SupabaseClient;
  return { admin, calls };
}
const run = (d: ReturnType<typeof db>, action: string, fields: Json) => closureHandlers(d.admin, fields, kit, "signed-in-admin").handlers[action]();

Deno.test("each action has its permission, checked by index.ts too", () => {
  assertEquals(CLOSURE_PERMISSIONS, { setup_closures: "businesses.view", setup_closure_add: "businesses.manage", setup_closure_delete: "businesses.manage" });
  for (const a of Object.keys(CLOSURE_PERMISSIONS)) assertEquals(permissionFor(a), CLOSURE_PERMISSIONS[a]);
});

Deno.test("the actor is always the signed in admin; the database decides", async () => {
  const d = db(() => ({ data: C }));
  await run(d, "setup_closure_add", { businessId: B, startsOn: "2026-12-25", endsOn: "2026-12-25", label: "Christmas Day", p_actor: "someone-else" });
  assertEquals(d.calls[0], ["zella_setup_closure_add", { p_actor: "signed-in-admin", p_business_id: B, p_starts_on: "2026-12-25", p_ends_on: "2026-12-25", p_label: "Christmas Day", p_opens: null, p_closes: null }]);
  await run(d, "setup_closure_delete", { businessId: B, closureId: C });
  assertEquals(d.calls[1], ["zella_setup_closure_delete", { p_actor: "signed-in-admin", p_business_id: B, p_closure_id: C }]);
  await run(d, "setup_closures", { businessId: B });
  assertEquals(d.calls[2], ["zella_setup_closures", { p_actor: "signed-in-admin", p_business_id: B }]);
});

Deno.test("special hours go with both times or neither; dates must be dates", async () => {
  const d = db();
  await run(d, "setup_closure_add", { businessId: B, startsOn: "2026-12-24", endsOn: "2026-12-24", label: "Christmas Eve", opens: "09:00", closes: "12:00" });
  assertEquals([d.calls[0][1].p_opens, d.calls[0][1].p_closes], ["09:00", "12:00"]);
  await assertRejects(() => run(db(), "setup_closure_add", { businessId: B, startsOn: "Dec 25", endsOn: "2026-12-25" }), InputError);
  await assertRejects(() => run(db(), "setup_closure_add", { businessId: B, startsOn: "2026-12-25", endsOn: "2026-12-25", opens: "09:00" }), InputError);
});

Deno.test("refusals in words", async () => {
  for (const [code, words] of [["BAD_DATES", "end"], ["IN_THE_PAST", "past"], ["BAD_HOURS", "closing"], ["NOT_ALLOWED", "role"], ["NOT_FOUND", "found"]]) {
    const e = await assertRejects(() => run(db(() => ({ error: code })), "setup_closure_add", { businessId: B, startsOn: "2026-12-25", endsOn: "2026-12-25" }), InputError);
    assertEquals((e as Error).message.toLowerCase().includes(words), true, `${code}: ${(e as Error).message}`);
  }
  const e = await assertRejects(() => run(db(() => ({ error: "Could not find the function public.zella_setup_closures" })), "setup_closures", { businessId: B }), InputError);
  assertEquals((e as InputError).status, 503);
});
