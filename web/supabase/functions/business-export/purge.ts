// Zella Voice: deletes the stored files of ended business exports (PRV-4, D-139). sql/zella_export_file_purge.sql
// decides: zella_export_files_purge_claim hands out a batch of exports, each with its claim token and the exact paths
// to delete, only while the owner's switch export_file_purge_live is on. Right before deleting an export's files it asks
// the dispatch step (zella_export_files_purge_dispatch, under the legal hold lock) and deletes only on 'go': a hold
// placed after the claim wins (PRV-4). It deletes only those paths, and only paths inside the export they were handed
// out for, then reports each export; the database checks storage itself before it calls an export done, and owns
// retries and alerts.

type Json = Record<string, unknown>;
export type PurgeDeps = {
  rpc: (fn: string, args: Json) => Promise<{ data: unknown; error: { message?: string } | null }>;
  // deletes these paths in the business-exports bucket; false when storage refused or failed
  remove: (paths: string[]) => Promise<boolean>;
};
// done: the database said done (no file of the export left); more: files left, queued again; failed: a failure the
// database recorded; held: not deleted because the dispatch step answered something other than go (a legal hold or
// a stale claim); unrecorded: the report was not taken (a stale claim or no answer): the run is try_again, and the database
// counts an unreported claim as a failure when it times out; dispatch_failed: the dispatch call itself failed (an
// error, not an answer): nothing deleted or reported, and the run is try_again so the scheduler sees it
export type PurgeResult = { status: "off" | "ok" | "try_again"; due?: number; done: number; more?: number; failed: number; held?: number; unrecorded?: number; dispatch_failed?: number; error?: string };
type Item = { job: string; token: string; paths: string[] };

// inside the export's own folder: it starts there and no part of it is ".." (a climb out). A file name may hold dots
// (report..2024.pdf): refusing those left the export unpurged for good (CodeAnt on #700)
const inside = (job: string, path: string) => path.startsWith(`${job}/`) && !path.split(/[\\/]/).includes("..");

export async function runPurge(d: PurgeDeps, limit = 10): Promise<PurgeResult> {
  // a call that throws (a fetch rejected) is an answer that never came: counted, never allowed to end the batch, so the
  // items still claimed are not left 'sending' until the 10 minute timeout (CodeAnt on #700)
  const call = async (fn: string, args: Json) => { try { return await d.rpc(fn, args); } catch (e) { return { data: null, error: { message: e instanceof Error ? e.message : String(e) } }; } };
  const claimed = await call("zella_export_files_purge_claim", { p_limit: limit });
  if (claimed.error) return { status: "try_again", done: 0, failed: 0, error: claimed.error.message };
  const c = (claimed.data ?? {}) as { live?: boolean; due?: number; items?: Item[] };
  if (!c.live) return { status: "off", due: c.due ?? 0, done: 0, failed: 0 };
  let done = 0, more = 0, failed = 0, held = 0, unrecorded = 0, dispatchFailed = 0;
  for (const item of c.items ?? []) {
    const job = String(item.job), paths = (item.paths ?? []).map(String);
    let ok = true, error: string | null = null;
    if (!paths.every((p) => inside(job, p))) { ok = false; error = "a path outside its export"; }
    else {
      // only on 'go'; otherwise nothing is deleted or reported (the database put a held item back; a claim left
      // unanswered counts as a failure when it times out)
      const go = await call("zella_export_files_purge_dispatch", { p_job: job, p_token: item.token });
      if (go.error) { dispatchFailed++; continue; }
      if (go.data !== "go") { held++; continue; }
    }
    if (ok && paths.length > 0) {
      try { ok = await d.remove(paths); } catch { ok = false; }
      if (!ok) error = "storage delete failed";
    }
    const r = await call("zella_export_files_purge_result", { p_job: job, p_token: item.token, p_ok: ok, p_error: error });
    if (r.error || (r.data !== "done" && r.data !== "more" && r.data !== "failed")) unrecorded++;
    else if (r.data === "done") done++;
    else if (r.data === "more") more++;
    else failed++;
  }
  return { status: unrecorded > 0 || dispatchFailed > 0 ? "try_again" : "ok", done, more, failed, held, unrecorded, dispatch_failed: dispatchFailed };
}
