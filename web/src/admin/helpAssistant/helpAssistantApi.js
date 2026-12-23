// The Help assistant page's calls (D-346): the help library and the settings through sql/zella_support_chat.sql's and
// sql/zella_help_assistant_admin.sql's functions, each called with the admin's own session (the server checks
// support.manage, and a Zella Voice owner for publish, archive and the model); a test through the support-assistant
// function's Test mode (one real AI call; tests use a fake).
import { supabase } from "../../supabase";

async function call(fn, args = {}) {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw Object.assign(new Error(error.message || "request failed"), { code: error.message || null });
  return data;
}

export const listArticles = (status = "all", topic = null, search = null) =>
  call("zella_admin_help_articles", { p_status: status, p_topic: topic || null, p_search: search || null });
export const getArticle = (id) => call("zella_admin_help_article_get", { p_id: id });
export const saveArticle = ({ id = null, slug = null, topic, audience, title, body, sourceNote = null }) =>
  call("zella_admin_help_article_save", { p_id: id, p_slug: id ? null : slug, p_topic: topic, p_audience: audience, p_title: title, p_body: body,
    p_source_note: sourceNote || null });
export const publishArticle = (id) => call("zella_admin_help_article_publish", { p_id: id });
export const archiveArticle = (id) => call("zella_admin_help_article_archive", { p_id: id });
export const restoreArticle = (id, versionId) => call("zella_admin_help_article_restore", { p_id: id, p_version_id: versionId });
export const getSettings = () => call("zella_admin_assistant_settings");
export const saveSettings = (changes) => call("zella_admin_assistant_settings_save", { p: changes });

export async function runTest({ question, source, step }) {
  const { data, error } = await supabase.functions.invoke("support-assistant", { body: { mode: "test", question, source, step: step || null } });
  if (!error) return data;
  let body = null;
  try { body = await error.context?.json?.(); } catch { body = null; }
  throw Object.assign(new Error(body?.error || "try_again"), { code: body?.error || "try_again" });
}
