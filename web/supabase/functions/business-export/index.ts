// Zella Voice: business-export, the whole business export worker (logic.ts), then the purge of ended exports' files
// (purge.ts). Server only: it answers only a request
// that carries the server key, which only the timed job has; that job is created off and is the owner's switch.
// verify_jwt is off (config.toml): the server key is not a JWT.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { runExport } from "./logic.ts";
import { runPurge } from "./purge.ts";
import { sameText } from "../_shared/same_text.ts";

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const TIMEOUT_MS = 20_000;

export async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const base = Deno.env.get("SUPABASE_URL"), server = Deno.env.get("ZELLA_SERVER_SECRET_KEY");
  if (!base || !server) return json({ ok: false, error: "try_again" }, 503);
  // the scheme is case-insensitive (RFC 9110); the key itself is compared exactly, in constant time
  const presented = /^bearer (.+)$/i.exec(req.headers.get("authorization") ?? "")?.[1] ?? "";
  if (!sameText(presented, server)) return json({ ok: false, error: "server_only" }, 403);
  const headers = { apikey: server, Authorization: `Bearer ${server}` };
  const enc = (p: string) => p.split("/").map(encodeURIComponent).join("/");
  const rpc = async (fn: string, args: Record<string, unknown>) => {
    const r = await fetch(`${base}/rest/v1/rpc/${fn}`, { method: "POST", headers: { ...headers, "Content-Type": "application/json" }, body: JSON.stringify(args), signal: AbortSignal.timeout(TIMEOUT_MS) });
    const text = await r.text();
    if (!r.ok) return { data: null, error: { message: text.slice(0, 300) } };
    return { data: text ? JSON.parse(text) : null, error: null };
  };
  // the export and the purge are independent: one failing never stops the other (each owns its own retries)
  let result: Awaited<ReturnType<typeof runExport>> | null = null;
  try {
    result = await runExport({
      appUrl: Deno.env.get("ZELLA_APP_URL") ?? "",
      rpc,
      async upload(path, body, contentType) {
        const r = await fetch(`${base}/storage/v1/object/business-exports/${enc(path)}`, { method: "POST", headers: { ...headers, "Content-Type": contentType, "x-upsert": "true" }, body: body as BodyInit, signal: AbortSignal.timeout(TIMEOUT_MS) });
        await r.body?.cancel();
        return r.ok;
      },
      async download(bucket, path) {
        const r = await fetch(`${base}/storage/v1/object/${bucket}/${enc(path)}`, { headers, signal: AbortSignal.timeout(TIMEOUT_MS) });
        if (r.status === 404 || r.status === 400) { const t = await r.text(); if (r.status === 404 || /not.?found/i.test(t)) return "missing"; throw new Error(`file read failed: ${path}`); }
        if (!r.ok) { await r.body?.cancel(); throw new Error(`file read failed (${r.status}): ${path}`); }   // try again later, never skipped
        return { body: new Uint8Array(await r.arrayBuffer()), type: r.headers.get("content-type") ?? "application/octet-stream" };
      },
    });
  } catch { result = null; }
  // then the stored files of ended exports (purge.ts), only while the owner's switch export_file_purge_live is on
  let purge: Awaited<ReturnType<typeof runPurge>> | null = null;
  try {
    purge = await runPurge({
      rpc,
      async remove(paths) {
        const r = await fetch(`${base}/storage/v1/object/business-exports`, { method: "DELETE", headers: { ...headers, "Content-Type": "application/json" }, body: JSON.stringify({ prefixes: paths }), signal: AbortSignal.timeout(TIMEOUT_MS) });
        await r.body?.cancel();
        return r.ok;
      },
    });
  } catch { purge = null; }
  // an export or purge step that could not claim (each answers try_again rather than throwing), or a purge whose
  // dispatch or reports failed, is a failed run too, not a success
  if (result && result.status !== "try_again" && purge && purge.status !== "try_again") return json({ ok: true, ...result, purge }, 200);
  // either part failed: try again later (no internals, SEC-14); the part that ran says what it did
  return json({ ok: false, error: "try_again", ...(result ? { export: result } : {}), ...(purge ? { purge } : {}) }, 503);
}

if (import.meta.main) Deno.serve(handle);
