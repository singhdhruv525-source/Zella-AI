// safety.ts with a stand in for the database: each action asks the one database function that decides, passes the
// signed in admin (never one from the request), refuses obviously bad input before asking, and turns the database's
// refusals into words with their status. The rules themselves are tested on the isolated database
// (tests/admin_access_safety, tests/live_switches, tests/ai_model_gate).
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";
import { OFF_WORD, ON_WORD, SAFETY_PERMISSIONS, safetyHandlers, SAFETY_REFUSALS } from "./safety.ts";
import { FRESH_CODE_ACTIONS } from "./mfa_gate.ts";
import { PERMISSION_CATALOG } from "./settings.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v) => { if (typeof v !== "string" || !/^[0-9a-f-]{36}$/.test(v)) throw new InputError("Missing id"); return v; }, InputError,
};
type Json = Record<string, unknown>;
const ID = "d1000000-0000-0000-0000-000000000001";
const BIZ = "d1000000-0000-0000-0000-0000000000b1";

function db(answer: (fn: string, args: Json) => { data?: unknown; error?: string } = () => ({ data: { ok: true } })) {
  const calls: [string, Json][] = [];
  const admin = {
    rpc: (fn: string, args: Json) => { calls.push([fn, args]); const a = answer(fn, args); return Promise.resolve({ data: a.data ?? null, error: a.error ? { message: a.error } : null }); },
    from: () => { throw new Error("safety.ts must not touch tables directly"); },
  } as unknown as SupabaseClient;
  return { admin, calls };
}
const run = (d: ReturnType<typeof db>, action: string, fields: Json) => safetyHandlers(d.admin, fields, kit, "signed-in-admin").handlers[action]();

Deno.test("every action has a permission index.ts checks; the database checks the real rule", () => {
  const actions = Object.keys(safetyHandlers(db().admin, {}, kit, "x").handlers).sort();
  assertEquals(actions, Object.keys(SAFETY_PERMISSIONS).sort());
  assertEquals(SAFETY_PERMISSIONS.admin_owner_request, "admins.manage");
  assertEquals(SAFETY_PERMISSIONS.roles_request, "roles.manage");
  assertEquals(SAFETY_PERMISSIONS.ai_model_request, "ai.configure");
  // turning a switch off is open to on call, which may not have platform.configure: the database decides
  assertEquals(SAFETY_PERMISSIONS.live_switch_off, "businesses.view");
});

Deno.test("decisions that grant access or switch something on need a fresh authenticator code", () => {
  for (const a of ["admin_owner_request", "roles_request", "access_request_decide", "live_switch_decide", "ai_model_decide"]) {
    assertEquals(FRESH_CODE_ACTIONS.includes(a), true, a);
  }
  // turning off stays quick in an incident (INC-1)
  assertEquals(FRESH_CODE_ACTIONS.includes("live_switch_off"), false);
});

Deno.test("platform.on_call is in the role editor's list", () => {
  assertEquals(PERMISSION_CATALOG.some(([p]) => p === "platform.on_call"), true);
});

Deno.test("the actor is always the signed in admin, never a value from the request", async () => {
  const d = db(() => ({ data: "e1000000-0000-0000-0000-000000000001" }));
  await run(d, "admin_owner_request", { userId: ID, reason: "Second owner", p_actor: "someone-else", actor: "x" });
  assertEquals(d.calls, [["zella_access_request", { p_actor: "signed-in-admin", p_kind: "owner_role", p_target: ID, p_role: null, p_permissions: null, p_reason: "Second owner" }]]);
});

Deno.test("asking for a matrix change sends only known permissions", async () => {
  const d = db(() => ({ data: "e1000000-0000-0000-0000-000000000002" }));
  await run(d, "roles_request", { role: "read_only_admin", permissions: ["audit.view", "made.up", "admins.manage", "audit.view"], reason: "Auditors" });
  assertEquals(d.calls[0][1].p_permissions, ["audit.view"]);
  await assertRejects(() => run(db(), "roles_request", { role: "zella_owner", permissions: [], reason: "x y" }), InputError, "restricted roles");
});

Deno.test("turning a switch off needs the word OFF and a reason before the database is asked", async () => {
  const d = db();
  await assertRejects(() => run(d, "live_switch_off", { key: "sms_live", confirm: "yes", reason: "Wrong texts" }), InputError, OFF_WORD);
  await assertRejects(() => run(d, "live_switch_off", { key: "sms_live", confirm: "OFF", reason: "" }), InputError, "reason");
  assertEquals(d.calls.length, 0);
  await run(d, "live_switch_off", { key: "sms_live", confirm: "off", reason: "Wrong texts" });
  assertEquals(d.calls, [["zella_live_switch_off", { p_actor: "signed-in-admin", p_key: "sms_live", p_business: null, p_confirm: "off", p_reason: "Wrong texts" }]]);
});

Deno.test("message only is the full_service switch of one business", async () => {
  const d = db();
  await run(d, "live_switch_off", { businessId: BIZ, confirm: "OFF", reason: "Wrong bookings" });
  assertEquals(d.calls[0][1].p_key, "full_service");
  assertEquals(d.calls[0][1].p_business, BIZ);
  await run(d, "live_switch_request", { businessId: BIZ, reason: "Fixed" });
  assertEquals(d.calls[1], ["zella_live_switch_request_on", { p_actor: "signed-in-admin", p_key: "full_service", p_business: BIZ, p_reason: "Fixed" }]);
});

Deno.test("approving a switch on needs the word ON; rejecting needs a reason", async () => {
  const d = db();
  await assertRejects(() => run(d, "live_switch_decide", { id: ID, approve: true, confirm: "yes" }), InputError, ON_WORD);
  await assertRejects(() => run(d, "live_switch_decide", { id: ID, approve: false, reason: "" }), InputError, "reason");
  await assertRejects(() => run(d, "live_switch_decide", { id: ID }), InputError, "approve or reject");
  assertEquals(d.calls.length, 0);
});

Deno.test("an AI model value is chosen, never free text checked only here", async () => {
  const d = db();
  await run(d, "ai_model_request", { key: "voice_llm_model", value: "test-model-b", reason: "Cheaper" });
  assertEquals(d.calls[0], ["zella_ai_model_request", { p_actor: "signed-in-admin", p_key: "voice_llm_model", p_value: "test-model-b", p_reason: "Cheaper" }]);
  await assertRejects(() => run(d, "ai_model_request", { key: "email_from_address", value: "x", reason: "Cheaper" }), InputError, "model setting");
});

Deno.test("database refusals become words with their status, matched on the code itself", async () => {
  for (const [code, status] of [["SECOND_PERSON_REQUIRED", 409], ["OWN_REQUEST", 403], ["APPROVER_REQUIRED", 403], ["NEEDS_PASSING_EVAL", 409],
    ["NOT_IN_ALLOWED_LIST", 400], ["REQUEST_OPEN", 409], ["NOT_REQUESTED", 409], ["CONFIRM_MISMATCH", 400], ["ALREADY_ON", 409], ["NOT_FOUND", 404]] as const) {
    const err = await assertRejects(() => run(db(() => ({ error: `${code}: detail` })), "ai_model_decide", { id: ID, approve: true }), InputError);
    assertEquals((err as InputError).status, status, code);
    assertEquals(err.message, SAFETY_REFUSALS[code][0]);
    assertEquals((err as unknown as { code: string }).code, code);
  }
  // BUSINESS_NOT_FOUND is not read as NOT_FOUND
  const err = await assertRejects(() => run(db(() => ({ error: "BUSINESS_NOT_FOUND" })), "live_switch_off", { businessId: BIZ, confirm: "OFF", reason: "Wrong" }), InputError);
  assertEquals(err.message, SAFETY_REFUSALS.BUSINESS_NOT_FOUND[0]);
  // a function that isn't installed yet says so
  const missing = await assertRejects(() => run(db(() => ({ error: "Could not find the function public.zella_live_switches" })), "live_switches", {}), InputError);
  assertEquals((missing as InputError).status, 503);
});

Deno.test("no message names a provider or a model", () => {
  for (const [, [words]] of Object.entries(SAFETY_REFUSALS)) assertEquals(/claude|gpt|gemini|openai|anthropic/i.test(words), false, words);
});
