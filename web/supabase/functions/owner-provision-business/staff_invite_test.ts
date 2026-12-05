// #169 rebuild R8: invite a staff member, send it again or cancel it from the admin business page. The database decides
// (sql/zella_admin_staff_invite.sql, sql/zella_admin_staff_invite_manage.sql; tested on the database by
// tests/admin_staff_invite/run.sh and tests/admin_staff_invite_manage/run.sh); this checks the edge actions. The email
// is sent by staff-invite afterwards, never here.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DETAIL_PERMISSIONS, STAFF_INVITE_ERRORS, detailHandlers } from "./detail.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = { text: (v: unknown, max = 500) => String(v ?? "").trim().slice(0, max), requireId: (v: unknown) => String(v), InputError };
const BIZ = "3e000000-0000-0000-0000-00000000b000";
const INV = "3e000000-0000-0000-0000-00000000c000";
const REASON = "The owner asked us on the phone";

function client(answer: { data?: unknown; error?: { message: string; code?: string } }) {
  const calls: unknown[] = [];
  const c = {
    rpc: (fn: string, args: unknown) => { calls.push([fn, args]); return Promise.resolve({ data: answer.data ?? null, error: answer.error ?? null }); },
    from: () => { throw new Error("no table is read or written here"); },
  };
  return { c: c as unknown as SupabaseClient, calls };
}
const h = (c: SupabaseClient, fields: Record<string, unknown>) =>
  detailHandlers(c, { businessId: BIZ, invitationId: INV, email: "Pat@Example.com", name: "Pat Lee", role: "staff", reason: REASON, ...fields }, kit, "admin-1").handlers;

Deno.test("the three actions need businesses.manage", () => {
  assertEquals([DETAIL_PERMISSIONS.member_invite, DETAIL_PERMISSIONS.member_invite_resend, DETAIL_PERMISSIONS.member_invite_cancel],
    ["businesses.manage", "businesses.manage", "businesses.manage"]);
});

Deno.test("member_invite asks the database as the signed in admin and answers what it saved, never that it was sent", async () => {
  const { c, calls } = client({ data: { id: INV, business_id: BIZ, role: "staff", status: "pending", expires_at: "2026-12-19T12:00:00Z" } });
  const out = await h(c, {}).member_invite();
  assertEquals(calls, [["zella_admin_staff_invite", { p_actor: "admin-1", p_business: BIZ, p_email: "Pat@Example.com", p_name: "Pat Lee", p_role: "staff", p_reason: REASON }]]);
  assertEquals(out, { businessId: BIZ, invitationId: INV, role: "staff", status: "pending", expiresAt: "2026-12-19T12:00:00Z" });
});

Deno.test("member_invite refuses before the database: an owner, an unknown role, no email, a short reason", async () => {
  for (const [fields, words] of [
    [{ role: "owner" }, STAFF_INVITE_ERRORS.OWNER_NOT_HERE[0]],
    [{ role: "boss" }, STAFF_INVITE_ERRORS.BAD_ROLE[0]],
    [{ email: "" }, STAFF_INVITE_ERRORS.BAD_EMAIL[0]],
    [{ reason: "short" }, "Give a reason of at least 10 characters"],
  ] as const) {
    const { c, calls } = client({ data: {} });
    await assertRejects(() => h(c, fields).member_invite(), InputError, words);
    assertEquals(calls, []);
  }
});

Deno.test("member_invite_resend and member_invite_cancel name the invitation and the business the page showed", async () => {
  const r = client({ data: { id: INV, business_id: BIZ, role: "staff", status: "pending", expires_at: "2026-12-19T12:00:00Z" } });
  assertEquals(((await h(r.c, {}).member_invite_resend()) as Record<string, unknown>).status, "pending");
  assertEquals(r.calls, [["zella_admin_staff_invite_resend", { p_actor: "admin-1", p_business: BIZ, p_invitation: INV, p_reason: REASON }]]);
  const x = client({ data: { id: INV, business_id: BIZ, status: "revoked", before: "sent" } });
  assertEquals(await h(x.c, {}).member_invite_cancel(), { businessId: BIZ, invitationId: INV, status: "revoked", before: "sent" });
  assertEquals(x.calls, [["zella_admin_staff_invite_cancel", { p_actor: "admin-1", p_business: BIZ, p_invitation: INV, p_reason: REASON }]]);
});

Deno.test("each database refusal has words that say nothing was saved or changed", async () => {
  for (const action of ["member_invite", "member_invite_resend", "member_invite_cancel"] as const) {
    for (const code of Object.keys(STAFF_INVITE_ERRORS)) {
      const { c } = client({ error: { message: code } });
      const e = await assertRejects(() => h(c, {})[action](), InputError);
      assertEquals([e.message, (e as InputError).status], STAFF_INVITE_ERRORS[code]);
    }
  }
  for (const [words] of Object.values(STAFF_INVITE_ERRORS)) {
    assertEquals(/Nothing was (saved|changed)\./.test(words), true, words);
  }
});

Deno.test("before the database update, each action says so and changes nothing", async () => {
  for (const [action, fn] of [["member_invite", "zella_admin_staff_invite"], ["member_invite_resend", "zella_admin_staff_invite_resend"],
    ["member_invite_cancel", "zella_admin_staff_invite_cancel"]] as const) {
    const { c } = client({ error: { message: `Could not find the function public.${fn}`, code: "PGRST202" } });
    const e = await assertRejects(() => h(c, {})[action](), InputError);
    assertEquals((e as InputError).status, 503);
  }
});

Deno.test("no audit row of their own (the database records staff_invited, staff_invitation.resend_requested and invitation_revoked)", () => {
  const { c } = client({});
  const a = detailHandlers(c, {}, kit, "admin-1").audited;
  assertEquals([a.member_invite({}), a.member_invite_resend({}), a.member_invite_cancel({})], [null, null, null]);
});

Deno.test("one name for the action: Send again, as docs/DESIGN_SYSTEM.md says for resending a message (BRD-4)", () => {
  assertEquals(STAFF_INVITE_ERRORS.ALREADY_INVITED[0], "This email already has an open invitation. Use Send again on it instead. Nothing was saved.");
  for (const [words] of Object.values(STAFF_INVITE_ERRORS)) assertEquals(/resend/i.test(words), false, words);
});

Deno.test("D-173: Zella Voice admins invite up to Manager only; Admin is refused before the database", async () => {
  const { c, calls } = client({ data: {} });
  await assertRejects(() => h(c, { role: "admin" }).member_invite(), InputError, STAFF_INVITE_ERRORS.ADMIN_OWNER_ONLY[0]);
  assertEquals(calls, []);
  assertEquals(STAFF_INVITE_ERRORS.ADMIN_OWNER_ONLY, ["Only the business owner can invite someone as an Admin. Nothing was saved.", 403]);
  assertEquals(STAFF_INVITE_ERRORS.BAD_ROLE[0], "Choose Manager, Staff or Viewer. Nothing was saved.");
  for (const role of ["manager", "staff", "viewer"]) {
    const ok = client({ data: { id: INV, role, status: "pending" } });
    await h(ok.c, { role }).member_invite();
    assertEquals(ok.calls.length, 1, role);
  }
});

Deno.test("an email over 254 characters is refused, never cut short and saved as another address (CodeAnt on #705)", async () => {
  const { c, calls } = client({ data: {} });
  await assertRejects(() => h(c, { email: `pat@example.co${"m".repeat(250)}` }).member_invite(), InputError, STAFF_INVITE_ERRORS.BAD_EMAIL[0]);
  assertEquals(calls, []);
  const ok = client({ data: { id: INV, status: "pending" } });
  await h(ok.c, { email: `  ${"a".repeat(242)}@example.com  ` }).member_invite();
  assertEquals((ok.calls[0] as [string, Record<string, unknown>])[1].p_email, `${"a".repeat(242)}@example.com`);
});

Deno.test("an owner or Admin of the business, whatever their status, and Send again while emails are off have their own words (CodeAnt on #705)", () => {
  assertEquals(STAFF_INVITE_ERRORS.MEMBER_ROLE_PROTECTED,
    ["This email belongs to an owner or Admin of this business, so it can't be invited here. Only the business owner changes their role. Nothing was saved.", 409]);
  assertEquals(STAFF_INVITE_ERRORS.INVITE_EMAILS_OFF, ["Invitation emails are off, so nothing was sent. Nothing was changed.", 409]);
});

Deno.test("D-150: a business paused for payment has its own words (the R8 words, section H)", () => {
  assertEquals(STAFF_INVITE_ERRORS.PAUSED_FOR_PAYMENT,
    ["This business is paused for payment, so no one can be invited until its plan bill is paid. Nothing was saved.", 409]);
});

Deno.test("a payment status that can't be checked has its own words (D-150, fails closed)", () => {
  assertEquals(STAFF_INVITE_ERRORS.PAYMENT_STOP_UNKNOWN,
    ["Zella Voice couldn't check this business's payment status. Nothing was saved. Try again in a few minutes.", 503]);
});

Deno.test("Send again on a business app invitation has its own words (CodeAnt on #705)", () => {
  assertEquals(STAFF_INVITE_ERRORS.NOT_ADMIN_INVITATION,
    ["This invitation was made in the business's own app, so it's sent again from there. Nothing was changed.", 409]);
});
