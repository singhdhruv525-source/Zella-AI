// Zella Voice: sends the email for a team invitation made in the business app (Team access > Invite someone).
//
// zella_invite_staff / zella_resend_invitation only write the invitation row. This function sends the email and
// ties the invitation to the account that owns that email address (auth_user_id). The decisions live in logic.ts;
// the invitation is finished atomically by zella_staff_invite_finalize and acceptance needs a session signed in
// through an email link (sql/zella_invitation_hardening.sql). Deploy that SQL before this function.
//
//   POST { invitationId }   (signed in; the caller must be an active owner or admin of that business)
//   POST { invitationId, asPlatformAdmin: true, resend?, reason? }   (#169 rebuild R8: a Zella Voice admin with
//        businesses.manage, for a staff invitation made on the admin business page; finished by
//        zella_admin_staff_invite_finalize. resend: true with a reason is the admin page's Send again: its reopening runs
//        in zella_admin_staff_invite_resend right before the email, D-199 and D-187)
//   POST { invitationId, resend? }   (signed in; the caller must be an active owner or admin of that business;
//   resend: true is Send again, D-199: its checks, limits and re-dating run in zella_staff_invite_resend before the email)
//   -> { sent: true, existingAccount: boolean }
//
// verify_jwt is off for the same reason as owner-provision-business: the function checks the caller's token itself.

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { fetchWithTimeout } from "../_shared/timeout_fetch.ts";
import { withCors } from "../_shared/cors.ts";
import { asObject, readJsonLimited } from "../_shared/body.ts";
import { type AuthUser, type Deps, sendInvitation } from "./logic.ts";

const respond = (data: unknown, status = 200) => Response.json(data, { status });
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

async function findUserByEmail(admin: SupabaseClient, email: string): Promise<AuthUser | null> {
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

async function rpcText(admin: SupabaseClient, fn: string, args: Record<string, unknown>): Promise<string> {
  const { data, error } = await admin.rpc(fn, args);
  if (error) throw new Error(`${fn}: ${error.message}`);
  return String(data);
}

Deno.serve(withCors(async (req: Request) => {
  if (req.method !== "POST") return respond({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const publishableKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  const serverSecretKey = Deno.env.get("ZELLA_SERVER_SECRET_KEY");
  const appUrl = (Deno.env.get("ZELLA_APP_URL") ?? "").trim().replace(/\/+$/, "");
  if (!supabaseUrl || !publishableKey || !serverSecretKey) {
    console.error("staff-invite configuration is missing");
    return respond({ error: "Server configuration is incomplete" }, 500);
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return respond({ error: "Please sign in first" }, 401);
  const caller = createClient(supabaseUrl, publishableKey, {
    global: { headers: { Authorization: authorization }, fetch: fetchWithTimeout() },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: { user }, error: userError } = await caller.auth.getUser();
  if (userError || !user) return respond({ error: "Please sign in first" }, 401);

  let body: Record<string, unknown>;
  const read = await readJsonLimited(req, 8_000);   // SEC-12
  if (!read.ok) return respond({ error: read.error === "too_large" ? "Request too large" : "Invalid request" }, read.error === "too_large" ? 413 : 400);
  const obj = asObject(read.value);
  if (!obj) return respond({ error: "Invalid request" }, 400);
  body = obj;
  const invitationId = typeof body?.invitationId === "string" ? body.invitationId : "";
  if (!UUID_RE.test(invitationId)) return respond({ error: "Invalid request" }, 400);
  if (body.asPlatformAdmin !== undefined && typeof body.asPlatformAdmin !== "boolean") return respond({ error: "Invalid request" }, 400);   // SEC-13
  const asPlatformAdmin = body.asPlatformAdmin === true;
  // D-199: Send again from the Team page (true only; anything else is a first send)
  if (body.resend !== undefined && typeof body.resend !== "boolean") return respond({ error: "Invalid request" }, 400);
  const resend = body.resend === true;
  // R8: the admin page's Send again carries its reason (checked again by the database; never trusted as an identity)
  if (body.reason !== undefined && typeof body.reason !== "string") return respond({ error: "Invalid request" }, 400);   // SEC-13
  const reason = typeof body.reason === "string" ? body.reason.slice(0, 1201) : undefined;

  const admin = createClient(supabaseUrl, serverSecretKey, { auth: { persistSession: false, autoRefreshToken: false }, global: { fetch: fetchWithTimeout() } });
  const publicClient = createClient(supabaseUrl, publishableKey, { auth: { persistSession: false, autoRefreshToken: false }, global: { fetch: fetchWithTimeout() } });

  const deps: Deps = {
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
    async protectedMember(businessId, userId) {
      const { data, error } = await admin.from("business_members").select("role").eq("business_id", businessId).eq("user_id", userId).maybeSingle();
      if (error) throw error;
      return data?.role === "owner" || data?.role === "admin";
    },
    async adminMade(invitationId, businessId) {
      const { data, error } = await admin.from("audit_logs").select("id").eq("business_id", businessId).eq("entity_type", "business_invitation").eq("entity_id", invitationId)
        .eq("action", "staff_invited").eq("new_data->>by", "platform_admin").limit(1);
      if (error) throw error;
      return (data ?? []).length > 0;
    },
    async paymentStopEnforced(businessId, record = true) {
      // the note records a dry run while the stop isn't enforced; the plain check records nothing (the second read)
      const { data, error } = record
        ? await admin.rpc("zella_payment_stop_note", { p_business: businessId, p_area: "writes" })
        : await admin.rpc("zella_payment_stop", { p_business: businessId });
      if (error) throw error;
      if (!data || typeof data.enforced !== "boolean") throw new Error("payment stop answer not readable");
      return data.enforced;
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
    finalize: (invitationId, actorId, userId, existing) =>
      rpcText(admin, "zella_staff_invite_finalize", { p_invitation_id: invitationId, p_actor: actorId, p_auth_user_id: userId, p_existing_account: existing }),
    fail: (invitationId, error) => rpcText(admin, "zella_staff_invite_fail", { p_invitation_id: invitationId, p_error: error.slice(0, 300) }),
    async emailGate(id, actorId) {
      const { data, error } = await admin.rpc("zella_invite_email_gate", { p_invitation: id, p_actor: actorId });
      if (error) throw new Error(`zella_invite_email_gate: ${error.message}`);
      return data as { live: boolean };
    },
    async platformCanManage(id) {
      const { data, error } = await admin.rpc("zella_actor_can", { p_actor: id, p_permission: "businesses.manage" });
      if (error) throw error;
      return data === true;
    },
    finalizeAsPlatformAdmin: (invitationId, actorId, userId, existing) =>
      rpcText(admin, "zella_admin_staff_invite_finalize", { p_actor: actorId, p_invitation: invitationId, p_auth_user: userId, p_existing_account: existing }),
    appUrlSet: () => appUrl !== "",
    // D-199: Send again's server step (zella_staff_invite_resend, server only)
    resendStep: (id, actorId, limits) => rpcText(admin, "zella_staff_invite_resend", { p_invitation: id, p_actor: actorId, p_send_limits: limits }),
    // R8: the switch as it is now, read only (the admin Send again's last check before Auth; records nothing)
    async emailsLive() {
      const { data, error } = await admin.from("platform_settings").select("value").eq("key", "auth_invite_emails_live").maybeSingle();
      if (error) throw error;
      return data?.value === true;
    },
    // R8 (D-199, D-187 on the admin path): the admin page's Send again step; a refusal is its stable code
    async adminResendStep(id, actorId, businessId, why, limits) {
      const { error } = await admin.rpc("zella_admin_staff_invite_resend", { p_actor: actorId, p_business: businessId, p_invitation: id, p_reason: why, p_send_limits: limits });
      if (!error) return "ok";
      const code = /^[A-Z_]{3,}$/.exec((error.message ?? "").trim())?.[0];
      if (code) return code;
      throw new Error(`zella_admin_staff_invite_resend: ${error.message}`);
    },
    // CodeAnt on #705: the admin first send's step (zella_admin_staff_invite_send_step, server only); "ok" or a stable code
    adminSendStep: (id, actorId, limits) => rpcText(admin, "zella_admin_staff_invite_send_step", { p_actor: actorId, p_invitation: id, p_send_limits: limits }),
    rateLimit: async (key, max, seconds) => (await rpcText(admin, "zella_rate_limit", { p_key: key, p_max: max, p_window_seconds: seconds })) === "true",
    now: () => new Date(),
  };

  try {
    const result = await sendInvitation(deps, user.id, invitationId, { asPlatformAdmin, resend, reason });
    if (result.status >= 500) console.error("staff-invite failed", invitationId, result.body.error);
    return respond(result.body, result.status);
  } catch (e) {
    console.error("staff-invite error", e instanceof Error ? e.message : String(e));
    return respond({ error: "Something went wrong. Please try again." }, 500);
  }
}));
