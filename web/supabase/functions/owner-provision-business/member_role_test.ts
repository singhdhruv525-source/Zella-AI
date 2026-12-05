// #169 rebuild R7 (D-115): change a member's role from the admin business page. The database decides
// (zella_admin_member_set_role, tested on the database by tests/admin_member_role/run.sh); this checks the edge action.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DETAIL_PERMISSIONS, MEMBER_ROLE_ERRORS, detailHandlers } from "./detail.ts";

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
  detailHandlers(c, { businessId: BIZ, userId: "m1", role: "manager", expected: "staff", reason: REASON, ...fields }, kit, "admin-1").handlers.member_set_role();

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
    [{ reason: "short" }, "Give a reason of at least 10 characters"],
    [{ expected: "" }, "Reload the page and try again"],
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
});

Deno.test("member_set_role writes no audit row of its own (the database records member.role_changed)", () => {
  const { c } = client({});
  assertEquals(detailHandlers(c, {}, kit, "admin-1").audited.member_set_role({}), null);
});
