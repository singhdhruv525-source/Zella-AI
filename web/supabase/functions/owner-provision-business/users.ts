// Email addresses of platform users by id, for screens that name people (activity, owners). At most 100 per call.
import type { SupabaseClient } from "@supabase/supabase-js";

export async function resolveUsers(admin: SupabaseClient, ids: (string | null)[]) {

  const unique = [...new Set(ids.filter((id): id is string => Boolean(id)))].slice(0, 100);
  const entries = await Promise.all(
    unique.map(async (id) => {
      const { data } = await admin.auth.admin.getUserById(id);
      return [id, data?.user?.email ?? null] as const;
    }),
  );
  return Object.fromEntries(entries) as Record<string, string | null>;
}
