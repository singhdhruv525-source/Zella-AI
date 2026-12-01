// Zella Voice: sends the email for a team invitation made in the business app (Team access > Invite someone).
//
// zella_invite_staff / zella_resend_invitation only write the invitation row. This function sends the email and
// ties the invitation to the account that owns that email address (auth_user_id). The decisions live in logic.ts;
// the invitation is finished atomically by zella_staff_invite_finalize and acceptance needs a session signed in
// through an email link (sql/zella_invitation_hardening.sql). Deploy that SQL before this function.
//
//   POST { invitationId }   (signed in; the caller must be an active owner or admin of that business)
//   -> { sent: true, existingAccount: boolean }
//
// verify_jwt is off for the same reason as owner-provision-business: the function checks the caller's token itself.

import { createClient } from "@supabase/supabase-js";
import { withCors } from "../_shared/cors.ts";
import { asObject, readJsonLimited } from "../_shared/body.ts";
import { sendInvitation } from "./logic.ts";
import { invitationDeps } from "./deps.ts";

const respond = (data: unknown, status = 200) => Response.json(data, { status });
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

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
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: { user }, error: userError } = await caller.auth.getUser();
  if (userError || !user) return respond({ error: "Please sign in first" }, 401);
  if (!appUrl) return respond({ error: "The app address (ZELLA_APP_URL) is not set, so the invitation link would not open. Ask the Zella Voice team." }, 503);

  let body: Record<string, unknown>;
  const read = await readJsonLimited(req, 8_000);   // SEC-12
  if (!read.ok) return respond({ error: read.error === "too_large" ? "Request too large" : "Invalid request" }, read.error === "too_large" ? 413 : 400);
  const obj = asObject(read.value);
  if (!obj) return respond({ error: "Invalid request" }, 400);
  body = obj;
  const invitationId = typeof body?.invitationId === "string" ? body.invitationId : "";
  if (!UUID_RE.test(invitationId)) return respond({ error: "Invalid request" }, 400);

  const admin = createClient(supabaseUrl, serverSecretKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const publicClient = createClient(supabaseUrl, publishableKey, { auth: { persistSession: false, autoRefreshToken: false } });

  const deps = invitationDeps({ admin, caller, publicClient, appUrl, mode: "member" });

  try {
    const result = await sendInvitation(deps, user.id, invitationId);
    if (result.status >= 500) console.error("staff-invite failed", invitationId, result.body.error);
    return respond(result.body, result.status);
  } catch (e) {
    console.error("staff-invite error", e instanceof Error ? e.message : String(e));
    return respond({ error: "Something went wrong. Please try again." }, 500);
  }
}));
