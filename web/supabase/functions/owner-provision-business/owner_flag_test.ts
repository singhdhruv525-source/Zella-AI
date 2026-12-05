// Who is a Zella Voice owner, for the edge function's own checks (owner decision D-80, 4 Dec 2026): the database's one
// rule, zella_platform_is_approver (the owner role or the active partner), asked once per request. Fails closed: an
// error or an odd answer is "not an owner". Only while the database doesn't have the rule yet (the function is missing:
// sql/zella_platform_approvers.sql not applied) is it the earlier rule, the zella_owner role, so nobody gains anything.
import { assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { accessRole, OWNER_ROLE, platformOwner } from "./owner_flag.ts";

const U = "3f000000-0000-0000-0000-00000000f001";
const client = (answer: { data?: unknown; error?: { message?: string; code?: string } | null }, calls: [string, unknown][] = []) =>
  ({ rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } }) as unknown as SupabaseClient;

Deno.test("the partner (any role) is an owner when the database says so", async () => {
  const calls: [string, unknown][] = [];
  assertEquals(await platformOwner(client({ data: true }, calls), U, "security_admin"), true);
  assertEquals(calls, [["zella_platform_is_approver", { p_user: U }]]);
});

Deno.test("an admin the database says isn't an owner is not one, whatever the role says", async () => {
  assertEquals(await platformOwner(client({ data: false }), U, "super_admin"), false);
  assertEquals(await platformOwner(client({ data: false }), U, "zella_owner"), false);   // e.g. the owner role was deactivated
});

Deno.test("fails closed: an error, an odd answer or a thrown call is not an owner, also for the owner role", async () => {
  for (const answer of [{ error: { message: "permission denied" } }, { data: "true" }, { data: null }, { data: 1 }]) {
    assertEquals(await platformOwner(client(answer), U, "zella_owner"), false);
    assertEquals(await platformOwner(client(answer), U, "security_admin"), false);
  }
  const throwing = { rpc: async () => { throw new Error("network"); } } as unknown as SupabaseClient;
  assertEquals(await platformOwner(throwing, U, "zella_owner"), false);
  assertEquals(await platformOwner(client({ data: true }), "", "zella_owner"), false);
});

Deno.test("before the rule exists in the database: the earlier rule, the owner role only", async () => {
  const missing = { error: { code: "PGRST202", message: "Could not find the function public.zella_platform_is_approver(p_user)" } };
  assertEquals(await platformOwner(client(missing), U, "zella_owner"), true);
  assertEquals(await platformOwner(client(missing), U, "security_admin"), false);
  assertEquals(await platformOwner(client(missing), U, null), false);
});

Deno.test("accessRole: the role every owner-only check compares, from the flag only", () => {
  assertEquals(accessRole("security_admin", true), OWNER_ROLE);
  assertEquals(accessRole("zella_owner", false), null);   // an owner role the database doesn't count gets nothing extra
  assertEquals(accessRole("super_admin", false), "super_admin");
  assertEquals(accessRole(null, false), null);
});
