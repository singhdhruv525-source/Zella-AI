// Adding a file to a record or a person: reserved, uploaded, then checked by the server before anyone else sees it (record-files
// function). begin: the function that reserves it (zella_begin_record_file or zella_begin_client_file) and whose it is.
import { explain } from "./BusinessShared";
import { FILE_ERRORS, checkOutcome } from "./recordFileCheck";
import { supabase } from "./supabase";

export const FILE_TYPES = ["image/jpeg", "image/png", "image/webp", "image/heic", "application/pdf"];
const MAX = 10485760;
const refused = (error) => FILE_ERRORS[Object.keys(FILE_ERRORS).find((k) => String(error.message).includes(k))] ?? explain(error);

export async function discardUpload(f) {
  const res = await supabase.rpc("zella_remove_record_file", { p_file_id: f.id });
  if (!res.error) await supabase.storage.from("record-files").remove([f.path]);
  return res;
}
// Ask the server to check one upload (again). Safe to repeat: the file is uploaded once and checked until it passes or is
// refused. A file the check refuses outright is discarded, so nothing unchecked is left behind.
export async function checkUpload(f) {
  const res = await supabase.functions.invoke("record-files", { body: { action: "check", file_id: f.id } });
  const out = await checkOutcome(res, f.file_name);
  if (out.state === "failed") await discardUpload(f);
  return out;
}
// Returns what went wrong, or "".
export async function addFile(file, [begin, whose], { caption, priv } = {}) {
  if (!FILE_TYPES.includes(file.type)) return `${file.name}: ${FILE_ERRORS.BAD_FILE_TYPE}`;
  if (file.size > MAX) return `${file.name}: ${FILE_ERRORS.FILE_TOO_BIG}`;
  const { data, error } = await supabase.rpc(begin, { ...whose, p_file_name: file.name, p_mime_type: file.type, p_size_bytes: file.size, p_caption: caption || null, p_private: priv ?? false });
  if (error) return `${file.name}: ${refused(error)}`;
  const up = await supabase.storage.from("record-files").upload(data.path, file, { contentType: file.type, upsert: false });
  if (up.error) {   // nothing arrived: let the reservation go so it doesn't count
    await supabase.rpc("zella_remove_record_file", { p_file_id: data.id });
    return `${file.name}: the upload didn't finish. Try adding it again.`;
  }
  return (await checkUpload({ id: data.id, path: data.path, file_name: file.name })).message;
}
