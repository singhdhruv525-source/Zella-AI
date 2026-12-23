// Support, Live chat's calls to the server (D-341, D-342). Every function checks support.manage on the server.
import { supabase } from "../../supabase";

const rpc = async (fn, args = {}) => {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw Object.assign(new Error(error.message || "request failed"), { code: error.message || null });
  return data;
};
export const listChats = (filter, search) => rpc("zella_admin_support_chats", { p_filter: filter, p_search: search || null, p_limit: 100 });
export const getChat = (id) => rpc("zella_admin_support_chat_get", { p_chat_id: id });
export const joinChat = (id, takeOver = false) => rpc("zella_admin_support_chat_join", { p_chat_id: id, p_take_over: takeOver });
export const leaveChat = (id) => rpc("zella_admin_support_chat_leave", { p_chat_id: id });
export const postChat = (id, text, internal = false) => rpc("zella_admin_support_chat_post", { p_chat_id: id, p_body: text, p_internal: internal });
export const closeChat = (id) => rpc("zella_admin_support_chat_close", { p_chat_id: id });
export const chatContext = (id) => rpc("zella_admin_support_chat_context", { p_chat_id: id });
