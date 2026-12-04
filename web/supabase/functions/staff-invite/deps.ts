// The Supabase wiring of staff-invite's decisions (logic.ts), shared by this function's own endpoint (a business owner
// or admin) and by owner-provision-business member_invite (a Zella Voice admin), so the invitation email is sent one
// way only (ARC-7). The two differ only in how the invitation is finished:
//   mode "member": zella_staff_invite_finalize with the server key (the caller's membership is checked there);
//   mode "platform_admin": zella_admin_staff_invite_finalize, server only, with the admin as p_actor (checked by id).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { AuthUser, Deps, InviteMode } from "./logic.ts";

export async function findUserByEmail(admin: SupabaseClient, email: string): Promise<AuthUser | null> {
  for (let page = 1; page <= 20; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw error;
    const users = data?.users ?? [];
    const match = users.find((u: { email?: string }) => u.email?.toLowerCase() === email);
    if (match) return match as AuthUser;
    if (data.nextPage === null) return null;
  }
  throw new Error("User lookup page limit reached");
}

export async function rpcText(admin: SupabaseClient, fn: string, args: Record<string, unknown>): Promise<string> {
  const { data, error } = await admin.rpc(fn, args);
  if (error) throw new Error(`${fn}: ${error.message}`);
  return String(data);
}

export function invitationDeps(o: { admin: SupabaseClient; caller: SupabaseClient; publicClient: SupabaseClient; appUrl: string; mode: InviteMode }): Deps {
  const { admin, caller, publicClient, appUrl } = o;
  return {
    async mfaSatisfied() {
      const { data, error } = await caller.rpc("zella_mfa_satisfied");
      if (error) throw error;
      return data === true;
    },
    async getInvitation(id) {
      const { data, error } = await admin.from("business_invitations").select("id, business_id, email, owner_name, role, status, expires_at").eq("id", id).maybeSingle();
      if (error) throw error;
      return data;
    },
    async callerRole(businessId, userId) {
      const { data } = await admin.from("business_members").select("role").eq("business_id", businessId).eq("user_id", userId).eq("status", "active").maybeSingle();
      return data?.role ?? null;
    },
    async businessOpen(businessId) {
      const { data } = await admin.from("businesses").select("cancelled_at").eq("id", businessId).maybeSingle();
      return Boolean(data && !data.cancelled_at);
    },
    findUser: (email) => findUserByEmail(admin, email),
    async isActiveMember(businessId, userId) {
      const { data, error } = await admin.from("business_members").select("status").eq("business_id", businessId).eq("user_id", userId).maybeSingle();
      if (error) throw error;
      return data?.status === "active";
    },
    async inviteNewUser(email, name) {
      const { data, error } = await admin.auth.admin.inviteUserByEmail(email, { data: { full_name: name ?? null }, redirectTo: `${appUrl}/welcome` });
      if (error || !data?.user) throw new Error(error?.message ?? "The invitation email could not be sent");
      return data.user as AuthUser;
    },
    async sendSignInLink(email) {
      // An email link at the invited address; signing in through it is what lets the person accept.
      const { error } = await publicClient.auth.signInWithOtp({ email, options: { shouldCreateUser: false, emailRedirectTo: `${appUrl}/welcome` } });
      if (error) throw new Error(error.message);
    },
    finalize: (invitationId, actorId, userId, existing) => o.mode === "platform_admin"
      // server only (owner decision of 3 Dec 2026): the server key, naming the admin this acts for (checked again by id)
      ? rpcText(admin, "zella_admin_staff_invite_finalize", { p_actor: actorId, p_invitation_id: invitationId, p_auth_user_id: userId, p_existing_account: existing })
      : rpcText(admin, "zella_staff_invite_finalize", { p_invitation_id: invitationId, p_actor: actorId, p_auth_user_id: userId, p_existing_account: existing }),
    fail: (invitationId, error) => rpcText(admin, "zella_staff_invite_fail", { p_invitation_id: invitationId, p_error: error.slice(0, 300) }),
    rateLimit: async (key, max, seconds) => (await rpcText(admin, "zella_rate_limit", { p_key: key, p_max: max, p_window_seconds: seconds })) === "true",
    async emailGate(invitationId, actorId) {
      const { data, error } = await admin.rpc("zella_invite_email_gate", { p_invitation_id: invitationId, p_actor: actorId });
      if (error) {
        // the migration isn't applied yet: fail closed, never send around the switch
        if (error.code === "PGRST202" || /could not find the function/i.test(error.message ?? "")) throw Object.assign(new Error("zella_invite_email_gate is not installed"), { code: "NOT_INSTALLED" });
        throw new Error(`zella_invite_email_gate: ${error.message}`);
      }
      const g = (data ?? {}) as { live?: unknown; claim?: unknown; busy?: unknown };
      return { live: g.live === true, claim: typeof g.claim === "string" ? g.claim : null, busy: g.busy === true };
    },
    // ends this send's claim (zella_invite_send_release, server only); a claim it can't end lapses after 2 minutes
    async releaseSend(invitationId, claim) {
      const { data, error } = await admin.rpc("zella_invite_send_release", { p_invitation_id: invitationId, p_claim: claim });
      if (error) throw new Error(`zella_invite_send_release: ${error.message}`);
      return data === true;
    },
    now: () => new Date(),
  };
}
