// admins_list's approver status: the database's own rule (zella_admin_approver_status, server only, in
// sql/zella_plan_discount_rule.sql). Fails closed: when the function is missing, errors, or answers in an unknown
// shape, nothing is returned and each admin's `approver` stays undefined, which the screen shows as unknown, never as
// "not an approver" and never as a grant to offer. Tests: approvers_test.ts.
import type { SupabaseClient } from "@supabase/supabase-js";

export async function approverStatus(admin: SupabaseClient): Promise<Map<string, boolean> | null> {
  try {
    const { data, error } = await admin.rpc("zella_admin_approver_status");
    const list = (data as { admins?: unknown } | null)?.admins;
    if (error || !Array.isArray(list)) return null;
    const out = new Map<string, boolean>();
    for (const a of list as { user_id?: unknown; approver?: unknown }[]) {
      if (typeof a?.user_id === "string" && typeof a.approver === "boolean") out.set(a.user_id, a.approver);
    }
    return out;
  } catch {
    return null;
  }
}

export function withApprover<T extends { user_id: string }>(rows: T[], status: Map<string, boolean> | null): (T & { approver?: boolean })[] {
  return rows.map((r) => (status?.has(r.user_id) ? { ...r, approver: status.get(r.user_id) } : { ...r }));
}
