// Zella Voice: document-link (logic.ts). Public: deploy with --no-verify-jwt (the reader has the link, not a sign in).
// Needs ZELLA_SERVER_SECRET_KEY (server key) and SUPABASE_URL. Browser callers: the app's own origin (_shared/cors.ts).
import { createClient } from "@supabase/supabase-js";
import { withCors } from "../_shared/cors.ts";
import { readBodyLimited } from "../_shared/body.ts";
import { clientIp } from "../_shared/client_ip.ts";
import { checkLimits } from "../_shared/rate_limit.ts";
import { open } from "./logic.ts";

Deno.serve(withCors(async (req: Request) => {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("ZELLA_SERVER_SECRET_KEY");
  if (!url || !key) return Response.json({ ok: false, reason: "unavailable" }, { status: 503 });
  let raw: string | null = null;
  try { raw = req.method === "POST" ? await readBodyLimited(req, 2000) : ""; } catch { raw = ""; }
  const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  const started = Date.now();
  const a = await open(req.method, raw, {
    rpc: async (fn, args) => { const r = await db.rpc(fn, args).abortSignal(AbortSignal.timeout(10_000)); return { data: r.data, error: r.error }; },
    limit: (keys) => checkLimits(url, key, keys.map(([k, max]) => [k, max, 60] as const)),
    ip: clientIp(req.headers) ?? "unknown",
  });
  // one line per request, outcome and timing only: never the link's code or the document (BE-7, PRV-7)
  console.log(JSON.stringify({ fn: "document-link", status: a.status, reason: a.body.reason ?? null, ms: Date.now() - started }));
  return Response.json(a.body, { status: a.status, headers: { "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" } });
}));
