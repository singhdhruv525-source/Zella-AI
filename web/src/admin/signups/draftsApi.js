// Signup drafts' calls (sql/zella_signup_drafts.sql, D-348): each a database function called with the admin's own
// session; the server checks support.manage, runs a team save through the business's own step functions and refuses a
// stale version (CHANGED_BY_BUSINESS, CHANGED_BY_TEAM).
import { supabase } from "../../supabase";
import { codeOf } from "./signups.js";

async function call(fn, args) {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) { const e = new Error(error.message || "Request failed"); e.code = codeOf(error); e.status = error.status; throw e; }
  return data;
}

export const getDraft = (id) => call("zella_admin_signup_draft_get", { p_id: id });
export const draftContact = (id) => call("zella_admin_signup_draft_contact", { p_id: id });
export const saveDraftStep = (id, step, data, version) =>
  call("zella_admin_signup_draft_save", { p_id: id, p_step: step, p_data: data, p_version: version });
export const sendFinishLink = (id) => call("zella_admin_signup_draft_finish_link", { p_id: id });
export const removeDraft = (id, reason, version) => call("zella_admin_signup_draft_remove", { p_id: id, p_reason: reason, p_version: version });
// staff notes: read with businesses.view, added with support.manage; never shown to the business
export const listNotes = (id) => call("zella_admin_signup_notes", { p_id: id });
export const addNote = (id, body) => call("zella_admin_signup_note_add", { p_id: id, p_body: body });
// setting up after approval (sql/zella_signup_provision.sql, D-351): read with businesses.view, Try again with businesses.manage
export const getProvision = (id) => call("zella_admin_signup_provision", { p_app: id });
export const retryProvision = (id, step) => call("zella_admin_signup_provision_retry", { p_app: id, p_step: step });
