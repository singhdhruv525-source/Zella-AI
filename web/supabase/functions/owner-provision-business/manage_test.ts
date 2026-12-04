// "Manage after setup" edge actions (manage.ts): input checks before the database is asked, the caller's own session for
// every call (the server key is never used), the database's codes in words with the code kept, and NOT_INSTALLED (never
// an older path) when a function isn't in the database yet. Fake clients only: no Supabase, no Stripe, no email.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { MANAGE_ERRORS, MANAGE_PERMISSIONS, manageHandlers, type ManageKit } from "./manage.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const kit: ManageKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  requireId: (v, label = "business") => {
    const id = typeof v === "string" ? v.trim() : "";
    if (!UUID_RE.test(id)) throw new InputError(`A valid ${label} is required`);
    return id;
  },
  InputError,
};
const BIZ = "3e000000-0000-0000-0000-00000000b000";
const USER = "3e000000-0000-0000-0000-00000000a001";
const NUM = "3e000000-0000-0000-0000-00000000c001";
const PLAN = "3e000000-0000-0000-0000-00000000d001";
const KEY = "3e000000-0000-0000-0000-00000000e001";
const CLO = "3e000000-0000-0000-0000-00000000f001";
const INV = "3e000000-0000-0000-0000-000000000101";

function caller(answer: { data?: unknown; error?: { message?: string; code?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
type Sent = { status: number; body: Record<string, unknown> };
const run = (action: string, fields: Record<string, unknown>, c: SupabaseClient, send?: (id: string) => Promise<Sent>, appUrlReady = true) =>
  manageHandlers(fields, kit, c, { sendInvitation: send ?? (async () => ({ status: 200, body: { sent: true, existingAccount: false } })), appUrlReady }).handlers[action]();
const refused = async (action: string, fields: Record<string, unknown>) => {
  const c = caller({ data: {} });
  await assertRejects(() => run(action, fields, c.client), InputError);
  assertEquals(c.calls, [], `${action} ${JSON.stringify(fields)}`);
};

Deno.test("permissions: reads need the view permission, changes the manage permission of their area", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { permissionFor } = await import("./index.ts");
  const want: Record<string, string> = {
    business_limits: "businesses.view", number_assign: "telephony.manage",
    member_role_set: "businesses.manage", member_invite: "businesses.manage",
    billing_state: "billing.view", plan_change_start: "billing.manage",
    closures_list: "businesses.view", closure_add: "businesses.manage", closure_remove: "businesses.manage",
    member_invite_resend: "businesses.manage", member_invite_cancel: "businesses.manage",
    plan_version_stripe: "billing.manage",
  };
  assertEquals(MANAGE_PERMISSIONS, want);
  for (const [a, p] of Object.entries(want)) assertEquals(permissionFor(a), p, a);
});

Deno.test("every handler calls exactly one database function as the caller, with exactly the cleaned fields", async () => {
  const cases: [string, Record<string, unknown>, string, Record<string, unknown>][] = [
    ["business_limits", { businessId: BIZ, extra: 1 }, "zella_admin_business_limits", { p_business_id: BIZ }],
    ["number_assign", { businessId: BIZ, e164: " +1 (555) 010-0001 ", label: " Front ", reason: " Owner asked ", id: NUM, transferReason: " B sold it to A " },
      "zella_admin_number_assign", { p_business_id: BIZ, p_e164: "+1 (555) 010-0001", p_vapi_id: null, p_label: "Front", p_number_id: NUM, p_reason: "Owner asked", p_transfer_reason: "B sold it to A", p_expected_business: null }],
    // owner decision 4 Dec 2026: a transfer names the business the page showed as the current owner (STALE otherwise)
    ["number_assign", { businessId: BIZ, e164: "+15550100001", id: NUM, transferReason: "B sold it to A", expectedBusinessId: USER },
      "zella_admin_number_assign", { p_business_id: BIZ, p_e164: "+15550100001", p_vapi_id: null, p_label: null, p_number_id: NUM, p_reason: null, p_transfer_reason: "B sold it to A", p_expected_business: USER }],
    ["number_assign", { businessId: BIZ, e164: "+15550100001" }, "zella_admin_number_assign",
      { p_business_id: BIZ, p_e164: "+15550100001", p_vapi_id: null, p_label: null, p_number_id: null, p_reason: null, p_transfer_reason: null, p_expected_business: null }],
    ["member_role_set", { businessId: BIZ, userId: USER, role: "manager", expectedRole: "staff", reason: " Owner asked " }, "zella_admin_member_set_role",
      { p_business_id: BIZ, p_user_id: USER, p_role: "manager", p_expected_role: "staff", p_reason: "Owner asked" }],
    ["billing_state", { businessId: BIZ }, "zella_admin_billing_state", { p_business_id: BIZ }],
    ["plan_change_start", { businessId: BIZ, planId: PLAN, reason: " More minutes ", key: KEY }, "zella_admin_plan_change_request",
      { p_business_id: BIZ, p_plan_id: PLAN, p_reason: "More minutes", p_key: KEY }],
    ["closures_list", { businessId: BIZ, page: 2 }, "zella_admin_closures", { p_business_id: BIZ, p_page: 2 }],
    ["closures_list", { businessId: BIZ, page: -3 }, "zella_admin_closures", { p_business_id: BIZ, p_page: 0 }],
    ["closure_add", { businessId: BIZ, startsOn: "2026-12-24", reason: " Owner called " }, "zella_admin_closure_add",
      { p_business_id: BIZ, p_starts_on: "2026-12-24", p_ends_on: "2026-12-24", p_label: null, p_opens: null, p_closes: null, p_reason: "Owner called" }],
    ["closure_add", { businessId: BIZ, startsOn: "2026-12-24", endsOn: "2026-12-26", label: "Holidays", opens: "10:00", closes: "14:00", reason: "Owner called" },
      "zella_admin_closure_add", { p_business_id: BIZ, p_starts_on: "2026-12-24", p_ends_on: "2026-12-26", p_label: "Holidays", p_opens: "10:00", p_closes: "14:00", p_reason: "Owner called" }],
    ["closure_remove", { businessId: BIZ, closureId: CLO, reason: "Owner reopened" }, "zella_admin_closure_remove", { p_business_id: BIZ, p_closure_id: CLO, p_reason: "Owner reopened" }],
  ];
  for (const [action, fields, fn, args] of cases) {
    const c = caller({ data: { ok: true } });
    await run(action, fields, c.client);
    assertEquals(c.calls, [[fn, args]], action);
  }
});

Deno.test("reads answer available: true with the database's answer", async () => {
  for (const a of ["business_limits", "billing_state", "closures_list"]) {
    const c = caller({ data: { rows: [] } });
    assertEquals(await run(a, { businessId: BIZ }, c.client), { available: true, rows: [] });
  }
});

Deno.test("malformed input is refused before the database is asked", async () => {
  for (const f of [{}, { businessId: "nope" }]) {
    for (const a of ["business_limits", "billing_state", "closures_list"]) await refused(a, f);
  }
  await refused("number_assign", { businessId: BIZ });
  await refused("number_assign", { businessId: BIZ, e164: "+15550100001", id: "x" });
  await refused("number_assign", { businessId: BIZ, e164: "+15550100001", transferReason: 42 });
  await refused("number_assign", { businessId: BIZ, e164: "+15550100001", transferReason: "B sold it to A", expectedBusinessId: "x" });
  await refused("member_role_set", { businessId: BIZ, userId: USER, role: "boss", expectedRole: "staff", reason: "Owner asked" });
  await refused("member_role_set", { businessId: BIZ, userId: USER, role: "manager", reason: "Owner asked" });
  await refused("member_role_set", { businessId: BIZ, userId: "x", role: "manager", expectedRole: "staff", reason: "Owner asked" });
  await refused("member_invite", { businessId: BIZ, email: "a@b.test", role: "chief", reason: "Owner asked" });
  await refused("member_invite", { businessId: BIZ, email: "", role: "staff", reason: "Owner asked" });
  await refused("plan_change_start", { businessId: BIZ, planId: PLAN, reason: "More minutes" });
  await refused("plan_change_start", { businessId: BIZ, planId: "x", reason: "More minutes", key: KEY });
  await refused("closure_add", { businessId: BIZ, startsOn: "24/12/2026", reason: "Owner called" });
  await refused("closure_add", { businessId: BIZ, startsOn: "2026-12-24", opens: "9am", closes: "14:00", reason: "Owner called" });
  await refused("closure_remove", { businessId: BIZ, closureId: "x", reason: "Owner called" });
});

Deno.test("the rules stay in the database: short reasons, owner roles and past days reach it", async () => {
  for (const [action, fields] of [
    ["member_role_set", { businessId: BIZ, userId: USER, role: "owner", expectedRole: "staff", reason: "x" }],
    ["closure_add", { businessId: BIZ, startsOn: "2000-01-01", reason: "" }],
    ["plan_change_start", { businessId: BIZ, planId: PLAN, reason: "", key: KEY }],
    ["number_assign", { businessId: BIZ, e164: "12345" }],
  ] as [string, Record<string, unknown>][]) {
    const c = caller({ data: {} });
    await run(action, fields, c.client);
    assertEquals(c.calls.length, 1, action);
  }
});

Deno.test("database refusals come back in words with their stable code", async () => {
  for (const code of ["EXPECTED_OWNER_REQUIRED", "SEND_IN_PROGRESS", "NOT_ALLOWED", "MFA_REQUIRED", "TRANSFER_REASON_REQUIRED", "PHONE_NUMBER_LIMIT_REACHED", "LAST_OWNER", "STALE", "OWNER_CHANGE_NOT_ALLOWED",
    "TEAM_LIMIT_REACHED", "OVERLAPS", "IN_THE_PAST", "KEY_REUSED", "NO_ACTIVE_SUBSCRIPTION", "DOWNGRADE_SCHEDULED"]) {
    const c = caller({ error: { message: `${code}`, code: "P0001" } });
    const e = await assertRejects(() => run("number_assign", { businessId: BIZ, e164: "+15550100001" }, c.client), InputError) as InputError & { code?: string };
    assertEquals(e.code, code);
    assertEquals(e.message, MANAGE_ERRORS[code][0]);
    assertEquals(e.status, MANAGE_ERRORS[code][1]);
    // words, never the code or SQL alone (SEC-14, UX-10)
    assertEquals(/^[A-Z]/.test(e.message) && !e.message.includes("_"), true, code);
  }
});

Deno.test("a database without the update: reads say available: false, changes NOT_INSTALLED (never the old direct write)", async () => {
  const missing = { error: { code: "PGRST202", message: "Could not find the function" } };
  for (const a of ["business_limits", "billing_state", "closures_list"]) assertEquals(await run(a, { businessId: BIZ }, caller(missing).client), { available: false });
  for (const [a, f] of [
    ["number_assign", { businessId: BIZ, e164: "+15550100001" }],
    ["member_role_set", { businessId: BIZ, userId: USER, role: "manager", expectedRole: "staff", reason: "Owner asked" }],
    ["member_invite", { businessId: BIZ, email: "a@b.test", role: "staff", reason: "Owner asked" }],
    ["plan_change_start", { businessId: BIZ, planId: PLAN, reason: "More minutes", key: KEY }],
    ["closure_add", { businessId: BIZ, startsOn: "2026-12-24", reason: "Owner called" }],
    ["closure_remove", { businessId: BIZ, closureId: CLO, reason: "Owner called" }],
  ] as [string, Record<string, unknown>][]) {
    const e = await assertRejects(() => run(a, f, caller(missing).client), InputError) as InputError & { code?: string };
    assertEquals([e.code, e.status], ["NOT_INSTALLED", 503], a);
  }
});

Deno.test("member_invite: the database writes the invitation, then the staff-invite path sends it (platform admin mode)", async () => {
  const c = caller({ data: { id: INV, email: "new@example.test", role: "staff", status: "pending", expires_at: "2026-12-15T00:00:00Z" } });
  const sent: string[] = [];
  const r = await run("member_invite", { businessId: BIZ, email: " New@Example.test ", name: " Pat ", role: "staff", reason: " Owner asked " }, c.client,
    async (id) => { sent.push(id); return { status: 200, body: { sent: true, existingAccount: true } }; }) as Record<string, unknown>;
  assertEquals(c.calls, [["zella_admin_staff_invite", { p_business_id: BIZ, p_email: "New@Example.test", p_name: "Pat", p_role: "staff", p_reason: "Owner asked" }]]);
  assertEquals(sent, [INV]);
  assertEquals(r, { invitation: { id: INV, email: "new@example.test", role: "staff", status: "pending", expires_at: "2026-12-15T00:00:00Z" },
    email: { sent: true, existingAccount: true } });
});

Deno.test("member_invite: an email that didn't go out is said as not sent, with the invitation kept (never claimed as sent)", async () => {
  const c = caller({ data: { id: INV, email: "new@example.test", role: "staff", status: "pending" } });
  const r = await run("member_invite", { businessId: BIZ, email: "new@example.test", role: "staff", reason: "Owner asked" }, c.client,
    async () => ({ status: 502, body: { error: "The invitation email could not be sent. Please try again." } })) as Record<string, unknown>;
  assertEquals(r, { invitation: { id: INV, email: "new@example.test", role: "staff", status: "pending" },
    email: { sent: false, status: 502, error: "The invitation email could not be sent. Please try again.", code: null } });
});

Deno.test("member_invite: an email that went out stays sent when the invitation couldn't be updated", async () => {
  const c = caller({ data: { id: INV, email: "new@example.test", role: "staff", status: "pending" } });
  const r = await run("member_invite", { businessId: BIZ, email: "new@example.test", role: "staff", reason: "Owner asked" }, c.client,
    async () => ({ status: 500, body: { error: "The email was sent but the invitation couldn't be updated. Reload and check the invitation.", emailSent: true, existingAccount: false } })) as Record<string, unknown>;
  assertEquals(r.email, { sent: true, existingAccount: false, finalized: false, status: 500,
    error: "The email was sent but the invitation couldn't be updated. Reload and check the invitation.", code: null });
  const ok = await run("member_invite", { businessId: BIZ, email: "new@example.test", role: "staff", reason: "Owner asked" }, c.client,
    async () => ({ status: 200, body: { sent: true, existingAccount: false } })) as Record<string, unknown>;
  assertEquals(ok.email, { sent: true, existingAccount: false });
});

Deno.test("member_invite: with invitation emails switched off, the invitation is saved and said as not sent (switch_off)", async () => {
  const c = caller({ data: { id: INV, email: "new@example.test", role: "staff", status: "pending" } });
  const r = await run("member_invite", { businessId: BIZ, email: "new@example.test", role: "staff", reason: "Owner asked" }, c.client,
    async () => ({ status: 200, body: { sent: false, reason: "switch_off" } })) as Record<string, unknown>;
  assertEquals(r, { invitation: { id: INV, email: "new@example.test", role: "staff", status: "pending" }, email: { sent: false, reason: "switch_off" } });
});

Deno.test("member_invite: without the app address nothing is written or sent", async () => {
  const c = caller({ data: { id: INV } });
  let sent = 0;
  const e = await assertRejects(() => run("member_invite", { businessId: BIZ, email: "new@example.test", role: "staff", reason: "Owner asked" }, c.client,
    async () => { sent++; return { status: 200, body: {} }; }, false), InputError) as InputError & { code?: string };
  assertEquals([e.status, e.code, c.calls.length, sent], [503, "APP_URL_MISSING", 0, 0]);
});

Deno.test("nothing here writes its own audit row: each database function writes it in its own transaction", () => {
  const { audited } = manageHandlers({}, kit, caller({}).client, { sendInvitation: async () => ({ status: 200, body: {} }), appUrlReady: true });
  for (const a of Object.keys(MANAGE_PERMISSIONS)) assertEquals(audited[a]({}), null, a);
});

// PR #169 review (3 Dec 2026): a reason is never shortened on its way to the database. The plan change takes up to 500
// characters; the database checks every length and refuses one that is too long, so nothing is silently cut.
Deno.test("reasons reach the database whole: a 400 character plan change reason is never cut to 300", async () => {
  const long = `${"Owner asked for more minutes. ".repeat(13)}`.trim().padEnd(400, "x");
  assertEquals(long.length, 400);
  const c = caller({ data: { status: "dry_run" } });
  await run("plan_change_start", { businessId: BIZ, planId: PLAN, reason: ` ${long} `, key: KEY }, c.client);
  assertEquals((c.calls[0][1] as Record<string, unknown>).p_reason, long);
  for (const [action, fields, fn] of [
    ["member_role_set", { businessId: BIZ, userId: USER, role: "manager", expectedRole: "staff" }, "zella_admin_member_set_role"],
    ["closure_add", { businessId: BIZ, startsOn: "2026-12-24" }, "zella_admin_closure_add"],
    ["closure_remove", { businessId: BIZ, closureId: CLO }, "zella_admin_closure_remove"],
  ] as [string, Record<string, unknown>, string][]) {
    const d = caller({ data: {} });
    await run(action, { ...fields, reason: "y".repeat(301) }, d.client);
    assertEquals(d.calls[0][0], fn, action);
    assertEquals(((d.calls[0][1] as Record<string, unknown>).p_reason as string).length, 301, `${action}: the database refuses it, the edge doesn't cut it`);
  }
});

// Owner decision 3 Dec 2026 (PR #169 review): a platform admin resends or cancels a staff invitation. The database
// decides (zella_admin_staff_invite_resend, zella_admin_staff_invite_cancel); a resend then goes through the one
// staff-invite sender, which asks the invitation email switch first (off: saved, nothing sent; NN-3).
Deno.test("member_invite_resend and member_invite_cancel need businesses.manage, run as the caller, and send only through the switch", async () => {
  assertEquals([MANAGE_PERMISSIONS.member_invite_resend, MANAGE_PERMISSIONS.member_invite_cancel], ["businesses.manage", "businesses.manage"]);
  const inv = { id: INV, business_id: BIZ, email: "new@example.test", role: "staff", status: "pending", expires_at: "2026-12-17T00:00:00Z" };
  // switch off: the invitation is reopened, nothing is sent, and the answer says so
  const c = caller({ data: inv });
  const sent: string[] = [];
  const r = await run("member_invite_resend", { businessId: BIZ, invitationId: INV, reason: " Owner asked again ", extra: 1 }, c.client,
    async (id) => { sent.push(id); return { status: 200, body: { sent: false, reason: "switch_off" } }; }) as Record<string, unknown>;
  assertEquals(c.calls, [["zella_admin_staff_invite_resend", { p_business_id: BIZ, p_invitation_id: INV, p_reason: "Owner asked again" }]]);
  assertEquals(sent, [INV]);
  assertEquals(r, { invitation: inv, email: { sent: false, reason: "switch_off" } });
  // switch on: handed to the email service, as member_invite says it
  const on = await run("member_invite_resend", { businessId: BIZ, invitationId: INV, reason: "Owner asked again" }, caller({ data: inv }).client,
    async () => ({ status: 200, body: { sent: true, existingAccount: true } })) as Record<string, unknown>;
  assertEquals(on.email, { sent: true, existingAccount: true });
  // a refused reopen sends nothing
  const refusedSend: string[] = [];
  const e = await assertRejects(() => run("member_invite_resend", { businessId: BIZ, invitationId: INV, reason: "Owner asked again" },
    caller({ error: { message: "RESEND_TOO_SOON", code: "P0001" } }).client, async (id) => { refusedSend.push(id); return { status: 200, body: { sent: true } }; }), InputError) as InputError & { code?: string };
  assertEquals([e.code, e.status, refusedSend], ["RESEND_TOO_SOON", 409, []]);
  // cancel: one database call, never an email
  const k = caller({ data: { id: INV, business_id: BIZ, status: "revoked", before: "pending" } });
  const cancelSend: string[] = [];
  const x = await run("member_invite_cancel", { businessId: BIZ, invitationId: INV, reason: "Wrong address" }, k.client, async (id) => { cancelSend.push(id); return { status: 200, body: {} }; });
  assertEquals(k.calls, [["zella_admin_staff_invite_cancel", { p_business_id: BIZ, p_invitation_id: INV, p_reason: "Wrong address" }]]);
  assertEquals([x, cancelSend], [{ id: INV, business_id: BIZ, status: "revoked", before: "pending" }, []]);
  // malformed input never reaches the database
  for (const a of ["member_invite_resend", "member_invite_cancel"]) {
    await refused(a, { businessId: BIZ, invitationId: "x", reason: "Owner asked" });
    await refused(a, { businessId: "x", invitationId: INV, reason: "Owner asked" });
  }
  // the database's codes in words, with the code kept
  for (const code of ["CLOSED", "OWNER_INVITE_NOT_HERE", "RESEND_TOO_SOON", "TOO_MANY_INVITES", "NOT_FOUND"]) {
    const err = await assertRejects(() => run("member_invite_cancel", { businessId: BIZ, invitationId: INV, reason: "Owner asked" }, caller({ error: { message: code, code: "P0001" } }).client), InputError) as InputError & { code?: string };
    assertEquals(err.code, code);
    assertEquals(/^[A-Z]/.test(err.message) && !err.message.includes("_"), true, code);
  }
  const missing = { error: { code: "PGRST202", message: "Could not find the function" } };
  for (const a of ["member_invite_resend", "member_invite_cancel"]) {
    const err = await assertRejects(() => run(a, { businessId: BIZ, invitationId: INV, reason: "Owner asked" }, caller(missing).client), InputError) as InputError & { code?: string };
    assertEquals(err.code, "NOT_INSTALLED", a);
  }
});

// Owner decision 3 Dec 2026 (PR #169 review): the invitation email switch can be changed from the owner's platform
// settings (owner only and audited as platform.setting_updated, like every setting there). It stays off by default; the
// other live switches stay out of this list (they go on in order at go live).
Deno.test("auth_invite_emails_live is an owner setting that takes true or false only; the other live switches are not", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { EDITABLE_SETTINGS, AUDITED } = await import("./index.ts");
  const rule = EDITABLE_SETTINGS.auth_invite_emails_live;
  assertEquals(typeof rule?.label, "string");
  assertEquals([rule.check(true), rule.check(false), rule.check("true"), rule.check("false")], [true, false, true, false]);
  for (const bad of ["yes", 1, null, undefined, "on", {}]) {
    let threw = false;
    try { rule.check(bad); } catch { threw = true; }
    assertEquals(threw, true, String(bad));
  }
  for (const k of ["sms_live", "email_live", "calls_live", "provider_checks_live", "number_orders_enabled", "n8n_dispatch_enabled"]) assertEquals(k in EDITABLE_SETTINGS, false, k);
  assertEquals(AUDITED.platform_setting_save({}, { key: "auth_invite_emails_live", value: true, previous: false }),
    { action: "platform.setting_updated", entity_type: "platform_setting", old_data: { key: "auth_invite_emails_live", value: false }, new_data: { key: "auth_invite_emails_live", value: true } });
});

// PR #169 review of 3 Dec 2026 (second full review)
Deno.test("number_assign passes the reason and the transfer reason whole: the database refuses one over 300, nothing is cut", async () => {
  const long = "Both owners asked for this line to move by email and phone. ".repeat(6).trim();   // over 300
  const c = caller({ data: {} });
  await run("number_assign", { businessId: BIZ, e164: "+15550100001", reason: ` ${long} `, transferReason: ` ${long} ` }, c.client);
  const args = c.calls[0][1] as Record<string, unknown>;
  assertEquals([args.p_reason, args.p_transfer_reason], [long, long]);
  const e = caller({ data: {} });
  await run("number_assign", { businessId: BIZ, e164: "+15550100001", reason: "  ", transferReason: "" }, e.client);
  assertEquals([(e.calls[0][1] as Record<string, unknown>).p_reason, (e.calls[0][1] as Record<string, unknown>).p_transfer_reason], [null, null]);
  await refused("number_assign", { businessId: BIZ, e164: "+15550100001", reason: 7 });
});

Deno.test("an invitation saved before the sender throws is reported saved, email not sent (EMAIL_SEND_FAILED), never as a failure", async () => {
  const inv = { id: INV, business_id: BIZ, email: "new@example.test", role: "staff", status: "pending", expires_at: "2026-12-17T00:00:00Z" };
  const boom = async (): Promise<Sent> => { throw new Error("connection reset while reading the invitation (secret detail)"); };
  for (const [action, fields] of [
    ["member_invite", { businessId: BIZ, email: "new@example.test", role: "staff", reason: "Owner asked" }],
    ["member_invite_resend", { businessId: BIZ, invitationId: INV, reason: "Owner asked" }],
  ] as [string, Record<string, unknown>][]) {
    const r = await run(action, fields, caller({ data: inv }).client, boom) as Record<string, unknown>;
    assertEquals(r.invitation, inv, action);
    assertEquals(r.email, { sent: false, status: 502, error: "The invitation is saved, but its email couldn't be sent. Use Send again to try again.", code: "EMAIL_SEND_FAILED" }, action);
  }
});

// Owner decision of 4 Dec 2026 (option 1): a new version for a business paying through Stripe. The database decides
// (a Zella Voice owner, the Price first, a dry run while payments are off); the edge only checks the shape.
Deno.test("plan_version_stripe sends only price and allowance changes, as the caller, with its key", async () => {
  const c = caller({ data: { status: "dry_run", payments_live: false, request_id: null, price_cents: 59900, repeated: false } });
  const r = await run("plan_version_stripe", { businessId: BIZ, changes: { price_cents: 59900, minutes: 1500 }, reason: " Owner asked for more minutes ", key: KEY, extra: 1 }, c.client);
  assertEquals(c.calls, [["zella_admin_plan_version_stripe", { p_business_id: BIZ, p_changes: { price_cents: 59900, minutes: 1500 }, p_reason: "Owner asked for more minutes", p_key: KEY }]]);
  assertEquals((r as Record<string, unknown>).status, "dry_run");
  for (const changes of [undefined, null, [], "x", {}, { tier: "pro" }, { billing_interval: "yearly" }, { price_cents: "59900" }, { price_cents: 1.5 }, { minutes: -1 }]) {
    await refused("plan_version_stripe", { businessId: BIZ, changes, reason: "Owner asked", key: KEY });
  }
  await refused("plan_version_stripe", { businessId: BIZ, changes: { price_cents: 59900 }, reason: "Owner asked" });
  for (const code of ["NOT_STRIPE_MANAGED", "INVALID_PLAN", "SAME_PRICE", "NO_STRIPE_PRODUCT", "KEY_REUSED"]) {
    const e = await assertRejects(() => run("plan_version_stripe", { businessId: BIZ, changes: { price_cents: 59900 }, reason: "Owner asked", key: KEY },
      caller({ error: { message: code, code: "P0001" } }).client), InputError) as InputError & { code?: string };
    assertEquals(e.code, code);
    assertEquals(/^[A-Z]/.test(e.message) && !e.message.includes("_"), true, code);
  }
});
