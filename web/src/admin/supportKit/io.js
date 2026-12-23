// Support access calls (sql/zella_support_access.sql, applied): the database functions run as the signed in admin
// (granted to authenticated; each checks support.manage, two step sign in, the ticket and the grant itself), so the page
// calls them directly. The raw refusal is kept for accessRefusal (supportWords.js), which turns it into words.
import { supabase } from "../../supabase";

async function call(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(String(error.message ?? "That didn't work"));
  return data;
}
export const openAccess = (ticket, areas, reason) =>
  call("zella_support_access_open", { p_business: ticket.business_id, p_ticket: ticket.id, p_areas: areas, p_reason: reason.trim() });
export const readAccess = (grantId, area, offset) =>
  call("zella_support_access_read", { p_grant: grantId, p_area: area, p_limit: 50, p_offset: offset });
export const closeAccess = (grantId) => call("zella_support_access_close", { p_grant: grantId, p_reason: null });
