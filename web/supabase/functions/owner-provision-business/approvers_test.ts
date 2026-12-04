// admins_list's approver status (sql/zella_plan_discount_rule.sql zella_admin_approver_status, server only): each admin
// row gets `approver` from the database's own rule. Fails closed: when the function is missing or errors, or an admin
// isn't in its answer, `approver` stays undefined, so the screen shows it as unknown, never as "not an approver".
import { assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { approverStatus, withApprover } from "./approvers.ts";

const A = "3e000000-0000-0000-0000-00000000a001", B = "3e000000-0000-0000-0000-00000000a002", C = "3e000000-0000-0000-0000-00000000a003";
const client = (answer: { data?: unknown; error?: { message?: string; code?: string } | null }, calls: string[] = []) =>
  ({ rpc: async (name: string) => { calls.push(name); return { data: answer.data ?? null, error: answer.error ?? null }; } }) as unknown as SupabaseClient;
const rows = [{ user_id: A, role: "zella_owner" }, { user_id: B, role: "billing" }, { user_id: C, role: "support" }];

Deno.test("present: each admin gets the database's approver status", async () => {
  const calls: string[] = [];
  const s = await approverStatus(client({ data: { admins: [{ user_id: A, approver: true, via: "owner" }, { user_id: B, approver: false, via: null }] } }, calls));
  assertEquals(calls, ["zella_admin_approver_status"]);
  const out = withApprover(rows, s);
  assertEquals(out.map((r: { approver?: boolean }) => r.approver), [true, false, undefined]);   // C isn't in the answer: unknown
  assertEquals(out[0].role, "zella_owner");
});

Deno.test("missing or erroring: approver stays undefined (unknown), never false", async () => {
  for (const answer of [
    { error: { code: "PGRST202", message: "Could not find the function public.zella_admin_approver_status" } },
    { error: { message: "permission denied" } },
    { data: null },
    { data: { admins: "x" } },
    { data: { admins: [{ user_id: A, approver: "yes" }] } },
  ]) {
    const out = withApprover(rows, await approverStatus(client(answer)));
    assertEquals(out.map((r: { approver?: boolean }) => r.approver), [undefined, undefined, undefined]);
  }
  const throwing = { rpc: async () => { throw new Error("network"); } } as unknown as SupabaseClient;
  assertEquals(await approverStatus(throwing), null);
});
