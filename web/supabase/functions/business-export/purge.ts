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
// held: items not deleted because the dispatch step did not say go (a legal hold, a claim no longer current, or no answer)
export type PurgeResult = { status: "off" | "ok" | "try_again"; due?: number; done: number; failed: number; held?: number; error?: string };
type Item = { job: string; token: string; paths: string[] };

export async function runPurge(d: PurgeDeps, limit = 10): Promise<PurgeResult> {
  const claimed = await d.rpc("zella_export_files_purge_claim", { p_limit: limit });
  if (claimed.error) return { status: "try_again", done: 0, failed: 0, error: claimed.error.message };
  const c = (claimed.data ?? {}) as { live?: boolean; due?: number; items?: Item[] };
  if (!c.live) return { status: "off", due: c.due ?? 0, done: 0, failed: 0 };
  let done = 0, failed = 0, held = 0;
  for (const item of c.items ?? []) {
    const job = String(item.job), paths = (item.paths ?? []).map(String);
    let ok = true, error: string | null = null;
    if (paths.some((p) => !p.startsWith(`${job}/`) || p.includes(".."))) { ok = false; error = "a path outside its export"; }
    else {
      // only on 'go'; otherwise nothing is deleted or reported (the database put a held item back; a claim left
      // unanswered counts as a failure when it times out)
      const go = await d.rpc("zella_export_files_purge_dispatch", { p_job: job, p_token: item.token });
      if (go.error || go.data !== "go") { held++; continue; }
    }
    if (ok && paths.length > 0) {
      try { ok = await d.remove(paths); } catch { ok = false; }
      if (!ok) error = "storage delete failed";
    }
    await d.rpc("zella_export_files_purge_result", { p_job: job, p_token: item.token, p_ok: ok, p_error: error });
    if (ok) done++; else failed++;
  }
  return { status: "ok", done, failed, held };
}
