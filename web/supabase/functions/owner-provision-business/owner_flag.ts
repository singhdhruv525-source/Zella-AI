// Who is a Zella Voice owner, for this function's own checks (owner decision D-80, 4 Dec 2026: the owner and the partner
// have exactly the same platform rights). The database decides, with its one rule zella_platform_is_approver (the
// owner role or the active partner, sql/zella_platform_approvers.sql); this file only asks it, once per request.
// It fails closed: an error, an odd answer or a thrown call is "not an owner", also for the owner role. Only while the
// database doesn't have the rule yet (the function is missing) does the earlier rule apply, the zella_owner role, so
// nobody gains anything from a missing function. Every owner-only check here is repeated by the database (NN-6).
import type { SupabaseClient } from "@supabase/supabase-js";

export const OWNER_ROLE = "zella_owner";

export async function platformOwner(admin: SupabaseClient, userId: string, role: string | null): Promise<boolean> {
  if (!userId) return false;
  try {
    const { data, error } = await admin.rpc("zella_platform_is_approver", { p_user: userId });
    if (error) {
      const missing = (error as { code?: string }).code === "PGRST202" || /Could not find the function/.test(String(error.message ?? ""));
      return missing && role === OWNER_ROLE;
    }
    return data === true;
  } catch {
    return false;
  }
}

// The role an owner-only check compares (role === "zella_owner"): the owner role for a Zella Voice owner (the flag above),
// otherwise the admin's own role, and nothing for an owner role the database doesn't count as an owner.
export function accessRole(role: string | null, isOwner: boolean): string | null {
  if (isOwner) return OWNER_ROLE;
  return role === OWNER_ROLE ? null : role;
}
