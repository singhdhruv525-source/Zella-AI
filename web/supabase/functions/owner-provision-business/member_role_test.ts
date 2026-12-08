// #169 rebuild R7 (D-115): change a member's role from the admin business page. The database decides
// (zella_admin_member_set_role, tested on the database by tests/admin_member_role/run.sh); this checks the edge action.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DETAIL_PERMISSIONS, MEMBER_ROLE_ERRORS, RAISE_CHECK_NEEDED, ROLE_CHANGE_MISSING, STALE_PAGE, detailHandlers, isRoleRaise } from "./detail.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = { text: (v: unknown, max = 500) => String(v ?? "").trim().slice(0, max), requireId: (v: unknown) => String(v), InputError };
const BIZ = "3e000000-0000-0000-0000-00000000b000";
const REASON = "The owner asked us on the phone";

function client(answer: { data?: unknown; error?: { message: string; code?: string } }) {
  const calls: unknown[] = [];
  const c = {
    rpc: (fn: string, args: unknown) => { calls.push([fn, args]); return Promise.resolve({ data: answer.data ?? null, error: answer.error ?? null }); },
    from: () => { throw new Error("no table is read or written here"); },
  };
  return { c: c as unknown as SupabaseClient, calls };
}
const run = (c: SupabaseClient, fields: Record<string, unknown>) =>
  detailHandlers(c, { businessId: BIZ, userId: "m1", role: "manager", expected: "staff", reason: REASON, raiseChecked: true, ...fields }, kit, "admin-1").handlers.member_set_role();

Deno.test("member_set_role needs businesses.manage", () => {
  assertEquals(DETAIL_PERMISSIONS.member_set_role, "businesses.manage");
});

Deno.test("member_set_role asks the database as the signed in admin, with the role the page showed", async () => {
  const { c, calls } = client({ data: { user_id: "m1", role: "manager", before: "staff", status: "active" } });
  const out = await run(c, {});
  assertEquals(calls, [["zella_admin_member_set_role", { p_actor: "admin-1", p_business: BIZ, p_user: "m1", p_role: "manager", p_expected: "staff", p_reason: REASON }]]);
  assertEquals(out, { businessId: BIZ, userId: "m1", role: "manager", before: "staff", status: "active" });
});

Deno.test("member_set_role refuses before the database: an owner role, an unknown role, a short reason, no expected role", async () => {
  for (const [fields, words] of [
    [{ role: "owner" }, MEMBER_ROLE_ERRORS.OWNER_NOT_HERE[0]],
    [{ role: "boss" }, MEMBER_ROLE_ERRORS.BAD_ROLE[0]],
    [{ reason: "short" }, MEMBER_ROLE_ERRORS.REASON_REQUIRED[0]],
    [{ expected: "" }, STALE_PAGE],
  ] as const) {
    const { c, calls } = client({ data: {} });
    await assertRejects(() => run(c, fields), InputError, words);
    assertEquals(calls, []);
  }
});

Deno.test("each database refusal has words, and nothing is called saved", async () => {
  for (const code of Object.keys(MEMBER_ROLE_ERRORS)) {
    const { c } = client({ error: { message: code } });
    const e = await assertRejects(() => run(c, {}), InputError);
    assertEquals([e.message, (e as InputError).status], MEMBER_ROLE_ERRORS[code]);
  }
});

Deno.test("before the database update, it says so and changes nothing", async () => {
  const { c } = client({ error: { message: "Could not find the function public.zella_admin_member_set_role", code: "PGRST202" } });
  const e = await assertRejects(() => run(c, {}), InputError);
  assertEquals((e as InputError).status, 503);
  // the design system: never "database update" on screens
  assertEquals(e.message, ROLE_CHANGE_MISSING);
  assertEquals(ROLE_CHANGE_MISSING, "Changing a member's role isn't available yet. Nothing was changed.");
});

// SEC-18: raising a role is a sensitive action, so it needs the second confirmation (the check box in the pop-up).
// The edge refuses a raise without it, before the database; lowering needs only the one confirm.
Deno.test("a raise is viewer < staff < manager < admin; anything else is not a raise", () => {
  assertEquals(isRoleRaise("viewer", "staff"), true);
  assertEquals(isRoleRaise("staff", "admin"), true);
  assertEquals(isRoleRaise("manager", "admin"), true);
  assertEquals(isRoleRaise("admin", "viewer"), false);
  assertEquals(isRoleRaise("manager", "staff"), false);
  assertEquals(isRoleRaise("staff", "staff"), false);
  // an unknown role the page showed counts as a raise, so the check is never skipped by a strange value
  assertEquals(isRoleRaise("boss", "viewer"), true);
});

Deno.test("member_set_role refuses a raise without the check box, and nothing reaches the database", async () => {
  for (const raiseChecked of [undefined, false, "true", 1]) {
    const { c, calls } = client({ data: {} });
    const e = await assertRejects(() => run(c, { role: "manager", expected: "viewer", raiseChecked }), InputError);
    assertEquals([e.message, (e as InputError).status], [RAISE_CHECK_NEEDED, 400]);
    assertEquals(calls, []);
  }
});

Deno.test("member_set_role lowers a role without the check box", async () => {
  const { c, calls } = client({ data: { user_id: "m1", role: "viewer", before: "manager", status: "active" } });
  await run(c, { role: "viewer", expected: "manager", raiseChecked: undefined });
  assertEquals(calls.length, 1);
});

Deno.test("refusals say whether anything changed (UX-10)", () => {
  assertEquals(STALE_PAGE, "This page is out of date. Reload the page and try again. Nothing was changed.");
  assertEquals(MEMBER_ROLE_ERRORS.NOT_FOUND[0], "This business wasn't found. Nothing was changed.");
  assertEquals(MEMBER_ROLE_ERRORS.NOT_MEMBER[0], "This person isn't a member of this business anymore. Reload the page. Nothing was changed.");
  for (const [words] of Object.values(MEMBER_ROLE_ERRORS)) {
    if (words !== MEMBER_ROLE_ERRORS.BAD_ROLE[0] && words !== MEMBER_ROLE_ERRORS.REASON_REQUIRED[0]) assertEquals(/Nothing was changed\.$/.test(words), true, words);
  }
});

Deno.test("member_set_role writes no audit row of its own (the database records member.role_changed)", () => {
  const { c } = client({});
  assertEquals(detailHandlers(c, {}, kit, "admin-1").audited.member_set_role({}), null);
});

Deno.test("an open invitation that would undo the change has its own words (CodeAnt, #697)", () => {
  assertEquals(MEMBER_ROLE_ERRORS.OPEN_INVITATION, ["This person has an open invitation to this business, and accepting it would bring back the invitation's role. Cancel the invitation first. Nothing was changed.", 409]);
});

Deno.test("the reason is counted in characters as the database counts them, so emoji can't pass short (CodeAnt nitpick)", async () => {
  for (const reason of ["😀😀😀😀😀", "😀".repeat(301)]) {
    const { c, calls } = client({ data: {} });
    await assertRejects(() => run(c, { reason }), InputError, MEMBER_ROLE_ERRORS.REASON_REQUIRED[0]);
    assertEquals(calls, []);
  }
  const { c, calls } = client({ data: { user_id: "m1", role: "manager", before: "staff", status: "active" } });
  await run(c, { reason: "😀".repeat(10) });
  assertEquals(calls.length, 1);
});

// L2 (owner, 5 Dec 2026): from the admin path a member is made at most a Manager; only the business owner makes an Admin
Deno.test("member_set_role refuses Admin before the database, even with the check box (REQ-LC-06, L2)", async () => {
  const { c, calls } = client({ data: {} });
  const e = await assertRejects(() => run(c, { role: "admin", expected: "staff", raiseChecked: true }), InputError);
  assertEquals([e.message, (e as InputError).status], MEMBER_ROLE_ERRORS.ADMIN_OWNER_ONLY);
  assertEquals(calls, []);
});

// owner, 5 Dec 2026: only the business owner changes an Admin's role, down included
Deno.test("member_set_role refuses moving an Admin down, before the database", async () => {
  for (const role of ["manager", "staff", "viewer"]) {
    const { c, calls } = client({ data: {} });
    const e = await assertRejects(() => run(c, { role, expected: "admin", raiseChecked: undefined }), InputError);
    assertEquals([e.message, (e as InputError).status], MEMBER_ROLE_ERRORS.ADMIN_OWNER_ONLY);
    assertEquals(calls, []);
  }
  assertEquals(MEMBER_ROLE_ERRORS.ADMIN_OWNER_ONLY[0], "Only the business owner can make someone an Admin or change an Admin's role. Nothing was changed.");
});
