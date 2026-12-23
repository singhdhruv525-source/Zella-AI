// Zella Voice: the whole business export worker (SET-DL-EXPORT part 2). sql/zella_business_export.sql holds the jobs and
// decides what may be read; this writes the export into the private business-exports bucket:
//   <job>/tables/<table>/<n>.json every row of every table that holds the business's rows, one JSON array per page
//   <job>/files/<bucket>/<path> each stored file (verification documents and files on records)
//   <job>/manifest.json         what is in the export, with row and file counts
// Progress is saved after each page, each table and every 20 files, so a run that stops resumes where it left off. Out
// of time, the job is paused (not a failed try); a failure hands it back (approved), and it ends failed after 3 tries.

import { EXPORT_LINK_PLACEHOLDER, renderEmail } from "../_shared/businessEmails.js";

type Json = Record<string, unknown>;
type Rpc = (fn: string, args: Json) => Promise<{ data: unknown; error: { message?: string } | null }>;
export type FileRef = { bucket: string; path: string };
export type Deps = {
  rpc: (fn: string, args: Json) => Promise<{ data: unknown; error: { message?: string } | null }>;
  upload: (path: string, body: string | Uint8Array, contentType: string) => Promise<boolean>;
  // "missing": the file is gone (removed since the list was taken); a failed read throws, so the run is handed back
  download: (bucket: string, path: string) => Promise<{ body: Uint8Array; type: string } | "missing">;
  now?: () => number;
  budgetMs?: number;
  appUrl?: string;   // the app's address, for the V6 email's link (ZELLA_APP_URL)
};
export const PAGE = 500;

export type MailResult = { mailed: number; failed: number; skipped?: string };
// mail: the V6 email step's outcome, in every answer, so a missing app address or failing queueing is seen (it is
// left out only when the caller gave no app address at all, as in the tests that don't mail)
export type Result = { job: string | null; status: string; tables?: number; files?: number; error?: string; mail?: MailResult };
type Progress = {
  tables_done: string[]; parts: string[]; counts: Record<string, number>;
  cursor: { table: string; after: string | null; part: number } | null;   // the table being read, and where it stopped
  files: FileRef[] | null; files_done: number; missing: string[];         // the file list, taken once for the job
  tables_total: number | null;
};

// D-88 (owner, 4 Dec 2026): each ready export a business's owner asked for is mailed to that owner (V6, "Your data
// export is ready", a link to the business's Data management page). The database picks the address and keeps one
// email per export (zella_export_mail_owner); this only renders the words. Every run tries again until it is queued.
// The email goes to the outbox, which stays a dry run while email_live is off (ARC-8, NN-3).
export async function mailOwners(rpc: Rpc, appUrl: string): Promise<MailResult> {
  const due = await rpc("zella_export_unmailed", { p_limit: 10 });
  const list = (Array.isArray(due.data) ? due.data : []) as Json[];
  if (due.error || list.length === 0) return { mailed: 0, failed: due.error ? 1 : 0 };
  // never a link that goes nowhere: an https address with a host, spaces around it trimmed (as the rest of the setup does)
  const app = String(appUrl ?? "").trim();
  let hasHost = false;
  try { const u = new URL(app); hasHost = u.protocol === "https:" && u.hostname.length > 0; } catch { hasHost = false; }
  if (!hasHost) return { mailed: 0, failed: 0, skipped: "no_app_url" };
  let mailed = 0, failed = 0;
  for (const job of list) {
    try {
      // the stored copy gets the placeholder, never a link: the sender puts the one-time link in as it sends (D-92, D-84)
      const m = renderEmail("V6", { business: String(job.business), role: "owner", appUrl: app, exportLink: EXPORT_LINK_PLACEHOLDER } as unknown as Parameters<typeof renderEmail>[1],
        { strict: true }) as { subject: string; html: string; text: string };
      const r = await rpc("zella_export_mail_owner", { p_id: String(job.id), p_subject: m.subject, p_html: m.html, p_text: m.text });
      if (r.error) failed++; else mailed++;
    } catch { failed++; }
  }
  return { mailed, failed };
}

// A file error without the file's path ("file read failed (500): <path>" -> "file read failed (500)"); other errors
// carry table names only. Pure, so it is tested without the worker.
export function pathFreeError(raw: string): string {
  // a request that never got an answer names its address, the stored file's path in it ("error sending request for url (...)")
  return raw.replace(/^(file read failed(?: \(\d{3}\))?|file upload failed):[\s\S]*$/, "$1").replace(/\bhttps?:\/\/[^\s)]+/gi, "[address removed]");
}

export async function runExport(d: Deps): Promise<Result> {
  // first the emails for exports already ready, so a failed email never waits for the next export; its outcome goes
  // into the answer (no addresses or links in it, PRV-7)
  const mail = d.appUrl === undefined ? undefined
    : await mailOwners(d.rpc, d.appUrl).catch((): MailResult => ({ mailed: 0, failed: 1, skipped: "error" }));
  const result = await exportOne(d);
  return mail ? { ...result, mail } : result;
}

async function exportOne(d: Deps): Promise<Result> {
  const now = d.now ?? Date.now, started = now(), budget = d.budgetMs ?? 120_000;
  const claimed = await d.rpc("zella_export_claim", {});
  if (claimed.error) return { job: null, status: "try_again", error: claimed.error.message };
  const c = (claimed.data ?? null) as Json | null;
  if (!c?.id) return { job: null, status: "nothing_to_do" };
  const job = String(c.id), token = String(c.token);
  const p: Progress = { tables_done: [], parts: [], counts: {}, cursor: null, files: null, files_done: 0, missing: [], tables_total: null, ...(c.progress as Json ?? {}) } as Progress;
  const save = async () => {
    const r = await d.rpc("zella_export_progress", { p_id: job, p_token: token, p_progress: p });
    if (r.error || r.data === false) throw new Error("the claim was lost");
  };
  const fail = async (raw: string): Promise<Result> => {
    // the error goes into the audit log (zella_export_finish), which staff can read: never a stored file's path
    const message = pathFreeError(raw);
    await d.rpc("zella_export_finish", { p_id: job, p_token: token, p_ok: false, p_manifest: null, p_error: message.slice(0, 300) });
    return { job, status: "handed_back", error: message };
  };
  // out of time: save where it stopped and hand the job back; a pause isn't a failed try (zella_export_pause)
  const pause = async (): Promise<Result> => {
    const r = await d.rpc("zella_export_pause", { p_id: job, p_token: token, p_progress: p });
    if (r.error || r.data === false) throw new Error("the claim was lost");
    return { job, status: "paused" };
  };
  const outOfTime = () => now() - started > budget;
  try {
    const t = await d.rpc("zella_export_tables", {});
    if (t.error) throw new Error(t.error.message ?? "tables");
    const tables = (t.data as string[]) ?? [];
    p.tables_total = tables.length;
    for (const table of tables) {
      if (p.tables_done.includes(table)) continue;
      // each page is its own part (tables/<table>/<n>.json), saved as it is written, so a large table resumes mid way
      const at = p.cursor?.table === table ? p.cursor : { table, after: null, part: 0 };
      p.cursor = at;
      for (;;) {
        if (outOfTime()) return await pause();
        const r = await d.rpc("zella_export_rows", { p_id: job, p_token: token, p_table: table, p_after: at.after, p_limit: PAGE });
        if (r.error) throw new Error(`${table}: ${r.error.message ?? "read failed"}`);
        const page = r.data as { rows?: unknown[]; next?: string | null } | null;
        const rows = Array.isArray(page?.rows) ? page.rows : null;
        if (!rows) throw new Error(`${table}: the read answered nothing`);
        if (rows.length || at.part === 0) {
          const path = `${job}/tables/${table}/${String(at.part + 1).padStart(4, "0")}.json`;
          if (!(await d.upload(path, JSON.stringify(rows), "application/json"))) throw new Error(`${table}: upload failed`);
          if (!p.parts.includes(path)) p.parts.push(path);
          p.counts[table] = (p.counts[table] ?? 0) + rows.length;
          at.part += 1;
        }
        at.after = typeof page?.next === "string" ? page.next : null;
        if (!at.after) break;
        await save();
      }
      p.tables_done.push(table); p.cursor = null;
      await save();
    }
    // the file list is taken once for the job and kept in its progress, so files removed or added later never shift it
    if (!p.files) {
      const f = await d.rpc("zella_export_files", { p_id: job, p_token: token });
      if (f.error || !Array.isArray(f.data)) throw new Error(f.error?.message ?? "files");
      p.files = f.data as FileRef[]; p.files_done = 0;
      await save();
    }
    for (let i = p.files_done; i < p.files.length; i++) {
      if (outOfTime()) return await pause();
      const { bucket, path } = p.files[i];
      const got = await d.download(bucket, path);
      if (got === "missing") { if (!p.missing.includes(`${bucket}/${path}`)) p.missing.push(`${bucket}/${path}`); }
      else {
        const to = `${job}/files/${bucket}/${path}`;
        if (!(await d.upload(to, got.body, got.type || "application/octet-stream"))) throw new Error(`file upload failed: ${path}`);
        if (!p.parts.includes(to)) p.parts.push(to);
      }
      p.files_done = i + 1;
      if (p.files_done % 20 === 0) await save();
    }
    await save();
    const manifest = { job, made_at: new Date(now()).toISOString(), tables: p.counts, files: p.parts.filter((x) => x.includes("/files/")).length,
      files_gone_before_copy: p.missing,
      // what zella_export_rows withholds, the platform only columns of sql/zella_export_no_model.sql included (D-96)
      left_out: "integration_secrets, crm_record_secrets, email_unsubscribe_tokens, secret columns, call recording links, " +
        "call transcripts and summaries in sensitive industries, and platform only columns: the AI model name " +
        "(call_insights.model), the receptionist's delivery diagnostics (assistant_deliveries.problems, " +
        "agent_config_versions.sync_error), any column named for an AI provider or LLM, and any column whose name contains the word model" };
    const manifestPath = `${job}/manifest.json`;
    if (!(await d.upload(manifestPath, JSON.stringify(manifest, null, 2), "application/json"))) throw new Error("manifest upload failed");
    const done = await d.rpc("zella_export_finish", { p_id: job, p_token: token, p_ok: true, p_manifest: manifestPath, p_error: null });
    if (done.error || done.data !== "ready") throw new Error("finish was refused");
    return { job, status: "ready", tables: p.tables_done.length, files: p.files_done - p.missing.length };
  } catch (e) {
    return await fail(e instanceof Error ? e.message : String(e));
  }
}
