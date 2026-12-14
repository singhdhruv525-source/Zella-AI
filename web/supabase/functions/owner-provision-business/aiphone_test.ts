// aiphone.ts with a stand in for the database: each action asks the one database function that decides, with the
// signed in admin as the actor (never one from the request), refuses bad input before asking, and turns the database's
// refusals into words with their status. The rules themselves are tested on the isolated database (tests/aiphone_*).
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";
import { AIPHONE_ACTIONS, AIPHONE_FRESH_CODE, AIPHONE_PERMISSIONS, AIPHONE_REFUSALS, aiphoneHandlers } from "./aiphone.ts";
import { FRESH_CODE_ACTIONS } from "./mfa_gate.ts";
import { permissionFor } from "./index.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v) => { if (typeof v !== "string" || !/^[0-9a-f-]{36}$/.test(v)) throw new InputError("Missing id"); return v; }, InputError,
};
type Json = Record<string, unknown>;
const ID = "d2000000-0000-0000-0000-000000000001";
function db(answer: () => { data?: unknown; error?: string } = () => ({ data: { ok: true } })) {
  const calls: [string, Json][] = [];
  const admin = {
    rpc: (fn: string, args: Json) => { calls.push([fn, args]); const a = answer(); return Promise.resolve({ data: a.data ?? null, error: a.error ? { message: a.error } : null }); },
    from: () => { throw new Error("aiphone.ts must not touch tables directly"); },
  } as unknown as SupabaseClient;
  return { admin, calls };
}
const run = (d: ReturnType<typeof db>, action: string, fields: Json) => aiphoneHandlers(d.admin, fields, kit, "signed-in-admin").handlers[action]();

Deno.test("every action has a permission index.ts checks; approvals need a fresh code", () => {
  assertEquals(Object.keys(aiphoneHandlers(db().admin, {}, kit, "x").handlers).sort(), [...AIPHONE_ACTIONS].sort());
  for (const a of AIPHONE_ACTIONS) assertEquals(permissionFor(a), AIPHONE_PERMISSIONS[a]);
  for (const a of AIPHONE_FRESH_CODE) assertEquals(FRESH_CODE_ACTIONS.includes(a), true, a);
});

Deno.test("the actor is always the signed in admin", async () => {
  const d = db();
  await run(d, "number_move_decide", { id: ID, approve: true, reason: "Consent checked", p_actor: "someone-else" });
  assertEquals(d.calls, [["zella_number_move_decide", { p_actor: "signed-in-admin", p_id: ID, p_approve: true, p_reason: "Consent checked" }]]);
  await run(d, "aiphone_today", { p_actor: "x" });
  assertEquals(d.calls[1], ["zella_aiphone_today", { p_actor: "signed-in-admin" }]);
});

Deno.test("a reason is checked before the database is asked", async () => {
  for (const [action, fields] of [["call_search", { last4: "1234" }], ["call_sample_open", { id: ID }], ["setup_test_call_request", { businessId: ID }],
                                  ["number_move_prepare", { numberId: ID, toBusinessId: ID, consentNote: "Pat agreed" }], ["ai_rollout_approve", { id: ID }]] as const) {
    const d = db();
    await assertRejects(() => run(d, action, fields), InputError, "reason");
    assertEquals(d.calls, [], action);
  }
});

Deno.test("search passes only what was typed; a bad date is refused here", async () => {
  const d = db(() => ({ data: { total: 0, calls: [] } }));
  await run(d, "call_search", { last4: "1234", reason: "Ticket 1", business: "" });
  assertEquals(d.calls[0][1], { p_actor: "signed-in-admin", p_business: null, p_last4: "1234", p_from: null, p_to: null, p_reason: "Ticket 1", p_limit: 50, p_offset: 0 });
  await assertRejects(() => run(db(), "call_search", { last4: "1234", reason: "Ticket 1", from: "not a date" }), InputError, "date");
  // five digits are passed on whole, so the database refuses them (INVALID_SEARCH), never searches the first four
  const d5 = db(() => ({ data: { total: 0, calls: [] } }));
  await run(d5, "call_search", { last4: " 12345 ", reason: "Ticket 1" });
  assertEquals(d5.calls[0][1].p_last4, "12345");
});

Deno.test("database refusals become words with their status", async () => {
  for (const code of ["APPROVER_REQUIRED", "OWN_REQUEST", "ON_HOLD", "NEEDS_PASSING_EVAL", "TOO_MANY", "REGULATED_INDUSTRY"]) {
    const e = await assertRejects(() => run(db(() => ({ error: `${code}: refused` })), "number_move_complete", { id: ID }), InputError);
    assertEquals([e.message, (e as InputError).status], AIPHONE_REFUSALS[code]);
  }
  const e = await assertRejects(() => run(db(() => ({ error: "Could not find the function public.zella_aiphone_today" })), "aiphone_today", {}), InputError);
  assertEquals((e as InputError).status, 503);
});

Deno.test("a move the business stopped needs its new consent: the refusal says so (D-93)", async () => {
  const e = await assertRejects(() => run(db(() => ({ error: "CONSENT_BEFORE_STOP: refused" })), "number_move_prepare",
    { numberId: ID, toBusinessId: ID, consentNote: "Pat agreed", consentAt: "2026-12-01T10:00:00Z", reason: "Changed hands" }), InputError);
  assertEquals((e as InputError).status, 409);
  assertEquals(/stopped this move.*new consent/i.test(e.message), true, e.message);
});

Deno.test("no message names a provider or a model, and the brand is in full", () => {
  for (const [msg] of Object.values(AIPHONE_REFUSALS)) {
    assertEquals(/vapi|telnyx|Zella(?! Voice)/.test(msg), false, msg);
  }
});

// Create a business, step 4 (owner, 14 Dec 2026): the business's call recording status, as its plan sets it
// (sql/zella_recording_per_plan.sql, zella_recording_status: businesses.view, checked again in the database)
Deno.test("recording_status asks zella_recording_status for that business, with the signed in admin", async () => {
  const d = db(() => ({ data: { included: true, on: true, reason: null } }));
  assertEquals(await run(d, "recording_status", { businessId: ID, p_actor: "someone-else" }), { included: true, on: true, reason: null });
  assertEquals(d.calls, [["zella_recording_status", { p_actor: "signed-in-admin", p_business: ID }]]);
  await assertRejects(() => run(db(), "recording_status", {}), InputError);
});
