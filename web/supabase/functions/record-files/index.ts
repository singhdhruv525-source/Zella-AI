// Zella Voice - files on records. Two jobs (sql/zella_record_files.sql):
//   check    after an upload, as the uploader: confirms it arrived (their sign-in, so their permissions apply), reads the
//            stored bytes with the server key, checks what the file really is (inspect.ts), and records the verdict.
//            A refused file is rejected and its stored copy deleted.
//   cleanup  server only (the server key, run on a schedule once approved): deletes stored copies of removed, rejected
//            and abandoned files and objects with no file record.
//   documents_cleanup  server only, the same way, for the business-documents bucket (BIZ-18a): deletes verification
//            uploads over 24 hours old that were never confirmed (sql/zella_document_orphans.sql) and audits the run.
// verify_jwt is off (config.toml): the server key is not a JWT. "check" is checked by Auth (to count it, rate limited per
// person and per business) and then by the database with the member's own
// sign-in; "cleanup" compares the server key.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { asObject, readJsonLimited } from "../_shared/body.ts";
import { withCors } from "../_shared/cors.ts";
import { sameText } from "../_shared/same_text.ts";
import { checkLimits, idKey, type Limit, TOO_MANY_ATTEMPTS } from "../_shared/rate_limit.ts";
import { inspect, sha256 } from "./inspect.ts";

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

const TIMEOUT_MS = 10_000;   // BE-3: every outbound call has a time limit

// Rate limits for "check" (SEC-12), counted by the shared database counter: per signed-in person before the database
// is asked, then per business once the database has confirmed this person may finish this file (so nobody else can
// use up a business's allowance), before its stored bytes are read. Defaults a normal upload never reaches; the owner
// can change them here. A counter that can't be checked refuses (fails closed).
export const USER_LIMIT = { max: 30, seconds: 60 }, BUSINESS_LIMIT = { max: 120, seconds: 60 };
// null when the request may go on; otherwise the answer: 429 over the limit, 503 when the counter can't be checked
async function limit(base: string, server: string, l: Limit): Promise<Response | null> {
  const answer = await checkLimits(base, server, [l]);
  if (answer === "limited") return json({ ok: false, error: "rate_limited", message: TOO_MANY_ATTEMPTS }, 429);
  if (answer === "unavailable") return json({ ok: false, error: "try_again" }, 503);
  return null;
}

// A timed-out or failed outbound call answers 503 "try_again" rather than an unhandled 500. Every answer, errors
// included, carries the shared CORS headers (withCors, _shared/cors.ts): only known origins get Allow-Origin (SEC-15).
export const handle = withCors(async (req: Request): Promise<Response> => {
  try { return await route(req); } catch {
    return json({ ok: false, error: "try_again" }, 503);
  }
});

async function route(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const base = Deno.env.get("SUPABASE_URL"), server = Deno.env.get("ZELLA_SERVER_SECRET_KEY"), anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (!base || !server || !anon) return json({ ok: false, error: "try_again" }, 503);
  let body: Record<string, unknown>;
  const read = await readJsonLimited(req, 16_000);   // SEC-12
  if (!read.ok) return json({ ok: false, error: read.error }, read.error === "too_large" ? 413 : 400);
  const obj = asObject(read.value);
  if (!obj) return json({ ok: false, error: "bad_request" }, 400);
  body = obj;
  const userAuth = req.headers.get("authorization") ?? "";
  const asServer = { apikey: server, Authorization: `Bearer ${server}` };
  const rpc = (fn: string, args: unknown, headers: Record<string, string>) =>
    fetch(`${base}/rest/v1/rpc/${fn}`, { method: "POST", headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(args), signal: AbortSignal.timeout(TIMEOUT_MS) });
  const removeStored = (paths: string[], bucket = "record-files") => fetch(`${base}/storage/v1/object/${bucket}`, {
    method: "DELETE", headers: { "Content-Type": "application/json", ...asServer }, body: JSON.stringify({ prefixes: paths }), signal: AbortSignal.timeout(TIMEOUT_MS) });

  if (body.action === "check") {
    if (typeof body.file_id !== "string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(body.file_id)) return json({ ok: false, error: "bad_request" }, 400);
    if (!/^Bearer\s+\S+/i.test(userAuth) || userAuth.includes(server)) return json({ ok: false, error: "sign_in_required" }, 401);
    // who is signing in (Auth checks the token), so they can be counted before the database is asked
    const who = await fetch(`${base}/auth/v1/user`, { headers: { apikey: anon, Authorization: userAuth }, signal: AbortSignal.timeout(TIMEOUT_MS) });
    if (who.status === 401 || who.status === 403) { await who.body?.cancel(); return json({ ok: false, error: "sign_in_required" }, 401); }
    if (!who.ok) { await who.body?.cancel(); return json({ ok: false, error: "try_again" }, 503); }
    const user = await who.json().catch(() => null);
    if (!user || typeof user.id !== "string" || !user.id) return json({ ok: false, error: "sign_in_required" }, 401);
    const mine = await limit(base, server, [`record-files:user:${idKey(user.id)}`, USER_LIMIT.max, USER_LIMIT.seconds]);
    if (mine) return mine;
    // 1. as the uploader: did it arrive, and may they? (their own permissions, checked by the database)
    const fin = await rpc("zella_finish_record_file", { p_file_id: body.file_id }, { apikey: anon, Authorization: userAuth });
    if (fin.status === 401) return json({ ok: false, error: "sign_in_required" }, 401);
    if (!fin.ok) {
      const t = await fin.text();
      const code = /NOT_ALLOWED/.test(t) ? 403 : /UPLOAD_MISSING|BAD_FILE_TYPE|FILE_TOO_BIG/.test(t) ? 400 : 503;
      return json({ ok: false, error: (t.match(/NOT_ALLOWED|UPLOAD_MISSING|BAD_FILE_TYPE|FILE_TOO_BIG/) ?? ["try_again"])[0] }, code);
    }
    const f = await fin.json();
    if (f.status !== "checking") return json({ ok: f.status === "ready", status: f.status }, 200);
    // the business that owns the file: the first part of its path, which the database chose (<business>/<record>/<file>)
    const theirs = await limit(base, server, [`record-files:business:${idKey(String(f.path).split("/")[0])}`, BUSINESS_LIMIT.max, BUSINESS_LIMIT.seconds]);
    if (theirs) return theirs;
    // 2. the stored bytes, read with the server key
    const obj = await fetch(`${base}/storage/v1/object/record-files/${f.path}`, { headers: asServer, signal: AbortSignal.timeout(TIMEOUT_MS) });
    if (!obj.ok) return json({ ok: false, error: "try_again" }, 503);
    const bytes = new Uint8Array(await obj.arrayBuffer());
    const verdict = await inspect(f.mime_type, bytes);
    const reason = verdict.ok ? null : verdict.reason;
    const done = await rpc("zella_record_file_checked", { p_file_id: body.file_id, p_ok: verdict.ok, p_reason: reason, p_sha256: await sha256(bytes), p_size: bytes.length }, asServer);
    if (!done.ok) return json({ ok: false, error: "try_again" }, 503);
    // the database answers the file's status now: removed while its bytes were read stays removed, never "ready"
    const now = await done.json().catch(() => null);
    if (typeof now?.status === "string" && now.status !== (verdict.ok ? "ready" : "rejected")) return json({ ok: false, status: now.status }, 200);
    if (!verdict.ok) { await removeStored([f.path]); return json({ ok: false, status: "rejected", reason }, 422); }
    return json({ ok: true, status: "ready" }, 200);
  }

  if (body.action === "cleanup") {
    if (!sameText(userAuth, `Bearer ${server}`)) return json({ ok: false, error: "server_only" }, 403);
    const list = await rpc("zella_record_file_cleanup", { p_limit: 500 }, asServer);
    if (!list.ok) return json({ ok: false, error: "try_again" }, 503);
    const paths: string[] = await list.json();
    if (paths.length) {
      const del = await removeStored(paths);
      if (!del.ok) return json({ ok: false, error: "storage_delete_failed" }, 503);
      const purged = await rpc("zella_record_files_purged", { p_paths: paths }, asServer).catch(() => null);
      if (!purged?.ok) return json({ ok: false, error: "purge_record_failed" }, 503);
    }
    return json({ ok: true, deleted: paths.length }, 200);
  }
  if (body.action === "documents_cleanup") {
    if (!sameText(userAuth, `Bearer ${server}`)) return json({ ok: false, error: "server_only" }, 403);
    const list = await rpc("zella_document_orphans", { p_limit: 500 }, asServer);
    if (!list.ok) return json({ ok: false, error: "try_again" }, 503);
    // only paths in a business's folder: <business id>/<kind>/<file>
    const paths = ((await list.json()) as unknown[]).map(String).filter((p) => /^[0-9a-f-]{36}\/[a-z_]+\/[^/]+$/i.test(p));
    if (paths.length) {
      const del = await removeStored(paths, "business-documents");
      if (!del.ok) return json({ ok: false, error: "storage_delete_failed" }, 503);
      const noted = await rpc("zella_document_orphans_removed", { p_paths: paths }, asServer).catch(() => null);
      if (!noted?.ok) return json({ ok: false, error: "audit_failed", deleted: paths.length }, 503);
    }
    return json({ ok: true, deleted: paths.length }, 200);
  }
  return json({ ok: false, error: "unknown_action" }, 400);
}

if (import.meta.main) Deno.serve(handle);
