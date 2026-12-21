// The New sign-ups pages' calls (sql/zella_signup_approval.sql): each a database function called with the admin's own
// session; the server checks who may read (businesses.view) and decide (a Zella Voice owner with a fresh code).
import { useEffect, useState } from "react";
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
// Businesses, Signups (D-348 layout): every signup in one list, by status tab (sql/zella_signup_drafts.sql)
export const listAllSignups = (status = "all", search = "", limit = 25, offset = 0) =>
  call("zella_admin_signups", { p_status: status, p_search: search || null, p_limit: limit, p_offset: offset });

// how many signups wait for review, for the sidebar's badge: read when the page changes; 0 when it can't be read (a
// badge is a hint, the list itself says the truth)
export function useSignupsWaiting(enabled, key) {
  const [n, setN] = useState(0);
  useEffect(() => {
    if (!enabled) return undefined;
    let live = true;
    listAllSignups("waiting", "", 1, 0).then((a) => { if (live) setN(Number(a?.counts?.waiting) || 0); }).catch(() => { if (live) setN(0); });
    return () => { live = false; };
  }, [enabled, key]);
  return enabled ? n : 0;
}

// every decision needs a code from the authenticator app first: the code makes the session fresh (aal2 now), then the
// decision is sent with that session
export async function decideSignup({ id, decision, reason = null, changes = null, model = null, code }) {
  try { await verifyMfaCode(code); } catch (e) { e.mfa = true; throw e; }   // the code itself: nothing was sent
  return call("zella_admin_signup_decide", { p_id: id, p_decision: decision, p_reason: reason, p_changes: changes, p_ai_model: model });
}
