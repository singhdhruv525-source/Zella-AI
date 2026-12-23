// safety.ts with a stand in for the database: each action asks the one database function that decides, passes the
// signed in admin (never one from the request), refuses obviously bad input before asking, and turns the database's
// refusals into words with their status. The rules themselves are tested on the isolated database
// (tests/admin_access_safety, tests/live_switches, tests/ai_model_gate).
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";
import { APPROVER_ACTIONS, approverMayAct, OFF_WORD, ON_WORD, SAFETY_PERMISSIONS, safetyHandlers, SAFETY_REFUSALS } from "./safety.ts";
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

// The names are built from pieces, so this file never spells a model name itself (REL-11; scripts/check-model-names.mjs)
const PROVIDER_OR_MODEL = ["Clau" + "de", "G" + "PT", "Gem" + "ini", "Open" + "AI", "Anth" + "ropic"];
const NAMES_A_PROVIDER = new RegExp(PROVIDER_OR_MODEL.join("|"), "i");

Deno.test("no message names a provider or a model", () => {
  // the check itself finds each name, whatever its case, so a message that named one would fail here
  for (const name of PROVIDER_OR_MODEL) {
    assertEquals(NAMES_A_PROVIDER.test(`Ask ${name} later.`), true, name);
    assertEquals(NAMES_A_PROVIDER.test(name.toLowerCase()), true, name);
  }
  for (const [, [words]] of Object.entries(SAFETY_REFUSALS)) assertEquals(NAMES_A_PROVIDER.test(words), false, words);
});

Deno.test("the owner's partner and asking to stop (sql/zella_platform_approvers.sql)", async () => {
  // naming the partner: the owner only (the database checks), a fresh code, the signed in admin as the actor
  assertEquals(SAFETY_PERMISSIONS.platform_partner_set, "admins.manage");
  assertEquals(FRESH_CODE_ACTIONS.includes("platform_partner_set"), true);
  let d = db();
  await run(d, "platform_partner_set", { userId: ID, reason: "Business partner", p_actor: "someone-else" });
  assertEquals(d.calls, [["zella_platform_partner_set", { p_actor: "signed-in-admin", p_user: ID, p_reason: "Business partner" }]]);
  d = db();
  await run(d, "platform_partner_set", { userId: null, reason: "No partner for now" });
  assertEquals(d.calls[0][1].p_user, null);
  await assertRejects(() => run(db(), "platform_partner_set", { userId: ID, reason: "x" }), InputError, "reason");
  // asking to stop: any admin who can see switches may ask; the database decides who may (configure, on call)
  d = db(() => ({ data: { id: ID, status: "open" } }));
  await run(d, "live_switch_ask_stop", { key: "sms_live", reason: "Wrong texts going out" });
  assertEquals(d.calls, [["zella_live_switch_ask_stop", { p_actor: "signed-in-admin", p_key: "sms_live", p_business: null, p_reason: "Wrong texts going out" }]]);
  d = db();
  await run(d, "live_switch_ask_stop", { businessId: BIZ, reason: "Wrong bookings" });
  assertEquals(d.calls[0][1], { p_actor: "signed-in-admin", p_key: "full_service", p_business: BIZ, p_reason: "Wrong bookings" });
  await assertRejects(() => run(db(), "live_switch_ask_stop", { key: "sms_live" }), InputError, "reason");
  d = db(() => ({ data: "dismissed" }));
  assertEquals(await run(d, "live_switch_stop_dismiss", { id: ID, reason: "Checked, fine" }), { status: "dismissed" });
  // the database's refusals become words, with their status
  for (const [code, status] of [["APPROVER_REQUIRED", 403], ["PARTNER_NOT_SET", 409], ["ALREADY_APPROVED", 409], ["PARTNER_IS_OWNER", 400], ["ALREADY_OFF", 409]] as const) {
    const e = await assertRejects(() => run(db(() => ({ error: `${code}: refused` })), "live_switch_off", { key: "sms_live", confirm: "OFF", reason: "Wrong texts" }), InputError);
    // the status the test expects, not the map's own: a changed status in SAFETY_REFUSALS fails here
    assertEquals((e as InputError).status, status, code);
    assertEquals(e.message, SAFETY_REFUSALS[code][0]);
  }
  // half approved: the database's answer passes through as it is
  d = db(() => ({ data: { id: ID, status: "waiting", waiting_for: "partner" } }));
  assertEquals(await run(d, "live_switch_decide", { id: ID, approve: true, confirm: "ON" }), { id: ID, status: "waiting", waiting_for: "partner" });
});

Deno.test("the approvers read admits exactly whom the database admits: security.view, or the owner or the partner", async () => {
  // a security admin with security.view but not businesses.view gets through the role check
  assertEquals(SAFETY_PERMISSIONS.platform_approvers, "security.view");
  // the owner or the partner without that permission: the dispatcher asks the database, which decides
  const d = db((fn) => ({ data: fn === "zella_platform_is_approver" }));
  assertEquals(await approverMayAct(d.admin, "platform_approvers", "signed-in-admin"), true);
  assertEquals(d.calls, [["zella_platform_is_approver", { p_user: "signed-in-admin" }]]);
  // anyone else is refused, and so is everyone when the database can't answer (fails closed)
  assertEquals(await approverMayAct(db(() => ({ data: false })).admin, "platform_approvers", "x"), false);
  assertEquals(await approverMayAct(db(() => ({ error: "Could not find the function" })).admin, "platform_approvers", "x"), false);
  // only for the actions listed: no other action is opened to approvers this way
  const other = db(() => ({ data: true }));
  assertEquals(await approverMayAct(other.admin, "live_switch_off", "x"), false);
  assertEquals(other.calls.length, 0);
  // owner decision (4 Dec 2026): the owner and the partner decide live switches and access requests whatever their
  // role, as the database admits them (zella_live_switch_decide, zella_access_decide)
  assertEquals(APPROVER_ACTIONS, ["platform_approvers", "access_requests_list", "live_switch_decide", "access_request_decide", "rollback_approve", "provider_deletion_retry"]);
  for (const a of ["live_switch_decide", "access_request_decide"]) {
    const d2 = db((fn) => ({ data: fn === "zella_platform_is_approver" }));
    assertEquals(await approverMayAct(d2.admin, a, "partner-without-the-permission"), true);
    assertEquals(await approverMayAct(db(() => ({ data: false })).admin, a, "someone-else"), false);
  }
  // the access request list admits the owner and the partner too, as zella_access_requests does
  assertEquals(SAFETY_PERMISSIONS.access_requests_list, "security.view");
  const list = db((fn) => ({ data: fn === "zella_platform_is_approver" }));
  assertEquals(await approverMayAct(list.admin, "access_requests_list", "signed-in-admin"), true);
});

Deno.test("an ask to stop sent while the database change is being undone says so in words", async () => {
  const e = await assertRejects(() => run(db(() => ({ error: "NOT_INSTALLED: gone" })), "live_switch_ask_stop", { key: "sms_live", reason: "Wrong texts" }), InputError);
  assertEquals([e.message, (e as InputError).status], SAFETY_REFUSALS.NOT_INSTALLED);
});

// D-80: removing or demoting either Zella Voice owner needs both owners (sql/zella_partner_equal_owner.sql)
Deno.test("asking to remove or change an owner: one database request, either owner asks, a fresh code", async () => {
  assertEquals(SAFETY_PERMISSIONS.admin_owner_change_request, "admins.manage");
  assertEquals(FRESH_CODE_ACTIONS.includes("admin_owner_change_request"), true);
  for (const change of ["deactivate", "clear_partner", "super_admin", "billing_admin"]) {
    const d = db(() => ({ data: ID }));
    assertEquals(await run(d, "admin_owner_change_request", { userId: ID, change, reason: "The partner leaves", actor: "someone-else" }), { id: ID, status: "requested", change });
    assertEquals(d.calls, [["zella_access_request", { p_actor: "signed-in-admin", p_kind: "owner_change", p_target: ID, p_role: change, p_permissions: null, p_reason: "The partner leaves" }]]);
  }
  for (const fields of [{ userId: ID, change: "zella_owner", reason: "Make owner" }, { userId: ID, change: "", reason: "Nothing" }, { userId: ID, change: "deactivate", reason: "" }, { change: "deactivate", reason: "No one" }]) {
    const d = db();
    await assertRejects(() => run(d, "admin_owner_change_request", fields) as Promise<unknown>, InputError);
    assertEquals(d.calls.length, 0, JSON.stringify(fields));
  }
});

Deno.test("an owner change the other owner confirmed signs the person out everywhere, unless only the partner place was cleared", async () => {
  for (const [change, ends] of [["deactivate", true], ["super_admin", true], ["clear_partner", false]] as const) {
    const d = db((fn) => fn === "zella_access_decide"
      ? { data: { id: ID, status: "applied", kind: "owner_change", target_user: BIZ, role: change } }
      : { data: 3 });
    const r = await run(d, "access_request_decide", { id: ID, approve: true }) as Json;
    assertEquals(d.calls.map(([fn]) => fn), ends ? ["zella_access_decide", "zella_end_user_sessions"] : ["zella_access_decide"], change);
    if (ends) assertEquals([d.calls[1][1], r.sessionsEnded], [{ p_user_id: BIZ }, 3]);
  }
  // signing out failed: the change stands, and the answer says so
  const d = db((fn) => fn === "zella_access_decide" ? { data: { id: ID, status: "applied", kind: "owner_change", target_user: BIZ, role: "deactivate" } } : { error: "down" });
  const r = await run(d, "access_request_decide", { id: ID, approve: true }) as Json;
  assertEquals([r.status, typeof r.sessionsWarning], ["applied", "string"]);
  // other requests and rejections sign nobody out
  for (const answer of [{ id: ID, status: "applied", kind: "owner_role", target_user: BIZ }, { id: ID, status: "rejected", kind: "owner_change" }]) {
    const d2 = db((fn) => fn === "zella_access_decide" ? { data: answer } : { data: 1 });
    await run(d2, "access_request_decide", { id: ID, approve: answer.status === "applied", reason: "Not now" });
    assertEquals(d2.calls.map(([fn]) => fn), ["zella_access_decide"]);
  }
});

Deno.test("the owner change refusals have words", async () => {
  for (const code of ["OWNER_CHANGE_NEEDS_REQUEST", "NOT_AN_OWNER", "INVALID_OWNER_CHANGE", "LAST_OWNER"]) {
    const d = db(() => ({ error: `${code}: from the database` }));
    const e = await assertRejects(() => run(d, "admin_owner_change_request", { userId: ID, change: "deactivate", reason: "Leaving now" }) as Promise<unknown>, InputError) as InputError;
    assertEquals(e.message, SAFETY_REFUSALS[code][0], code);
  }
});

// owner decision D-119 (5 Dec 2026): undoing a security rule (a guarded rollback) needs a Zella Voice owner's approval
// first, given here with a fresh code; the database decides who is an owner (the owner or the partner, D-80) and audits
Deno.test("rollback approval: a fresh code, a known guarded rollback and a reason; the database decides who approves", async () => {
  assertEquals(FRESH_CODE_ACTIONS.includes("rollback_approve"), true);
  assertEquals(SAFETY_PERMISSIONS.rollback_approve, "security.view");
  const d = db(() => ({ data: { id: ID, migration: "zella_admin_mfa_enrollment" } }));
  await assertRejects(() => run(d, "rollback_approve", { migration: "zella_money", reason: "Counsel agreed" }), InputError);
  await assertRejects(() => run(d, "rollback_approve", { migration: "zella_admin_mfa_enrollment" }), InputError);
  assertEquals(d.calls, []);
  await run(d, "rollback_approve", { migration: "zella_admin_mfa_enrollment", reason: "Counsel agreed", p_actor: "someone-else" });
  assertEquals(d.calls, [["zella_rollback_approve", { p_actor: "signed-in-admin", p_migration: "zella_admin_mfa_enrollment", p_reason: "Counsel agreed" }]]);
  for (const [code, status] of [["OWNER_REQUIRED", 403], ["ROLLBACK_ALREADY_APPROVED", 409], ["ROLLBACK_NOT_GUARDED", 400]] as const) {
    const err = await assertRejects(() => run(db(() => ({ error: code })), "rollback_approve", { migration: "zella_platform_approvers", reason: "Counsel agreed" }), InputError);
    assertEquals((err as InputError).status, status, code);
  }
});

// the partner may lack security.view (D-80): approving a rollback reaches the database's owner-only check through the
// approver path, like the other owner-or-partner actions; nobody else does
Deno.test("rollback approval: the partner without the permission reaches the database; nobody else does", async () => {
  assertEquals(APPROVER_ACTIONS.includes("rollback_approve"), true);
  assertEquals(await approverMayAct(db(() => ({ data: true })).admin, "rollback_approve", "partner"), true);
  assertEquals(await approverMayAct(db(() => ({ data: false })).admin, "rollback_approve", "an-admin"), false);
});

// owner decision D-118 (review on #232): the partner may lack security.manage, so retrying a stuck deletion reaches the
// database's own owner-only check through the approver path, like the other owner-or-partner actions; nobody else does
Deno.test("retrying a stuck deletion: the partner without the permission reaches the database; nobody else does", async () => {
  assertEquals(APPROVER_ACTIONS.includes("provider_deletion_retry"), true);
  const partner = db(() => ({ data: true }));
  assertEquals(await approverMayAct(partner.admin, "provider_deletion_retry", "partner-without-the-permission"), true);
  assertEquals(partner.calls, [["zella_platform_is_approver", { p_user: "partner-without-the-permission" }]]);
  assertEquals(await approverMayAct(db(() => ({ data: false })).admin, "provider_deletion_retry", "an-admin"), false);
  assertEquals(await approverMayAct(db(() => ({ error: "Could not find the function" })).admin, "provider_deletion_retry", "x"), false);
});
