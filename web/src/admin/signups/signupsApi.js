// The New sign-ups pages' calls (sql/zella_signup_approval.sql): each a database function called with the admin's own
// session; the server checks who may read (businesses.view) and decide (a Zella Voice owner with a fresh code).
import { supabase } from "../../supabase";
import { verifyMfaCode } from "../../mfa";
import { codeOf } from "./signups.js";

async function call(fn, args) {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) { const e = new Error(error.message || "Request failed"); e.code = codeOf(error); e.status = error.status; throw e; }
  return data;
}

export const listSignups = (filter, after = null, limit = 25) =>
  call("zella_admin_signup_list", { p_filter: filter, p_after: after, p_limit: limit });
export const getSignup = (id) => call("zella_admin_signup_get", { p_id: id });

// every decision needs a code from the authenticator app first: the code makes the session fresh (aal2 now), then the
// decision is sent with that session
export async function decideSignup({ id, decision, reason = null, changes = null, model = null, code }) {
  try { await verifyMfaCode(code); } catch (e) { e.mfa = true; throw e; }   // the code itself: nothing was sent
  return call("zella_admin_signup_decide", { p_id: id, p_decision: decision, p_reason: reason, p_changes: changes, p_ai_model: model });
}
