// Zella Voice - Google Ads lead form webhook. Each lead form's webhook is set to this address with the business's Google key
// (created in Settings > Integrations, shown once). The key inside the payload identifies the business; the database
// checks it, ignores Google's retries of the same lead, and creates the lead (sql/zella_google_leads.sql).
// verify_jwt is off because Google has no Zella Voice login. Replies: 200 stored / already seen / test, 401 wrong or revoked
// key, 400 not a lead, 410 closed business, 503 too many at once or a failure here. Google sends a lead again only after a
// 5XX; a 4XX is final and the lead is gone (Google Ads webhook docs, "Lead handling"), so 429 is never used.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { readBodyLimited } from "../_shared/body.ts";

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

export async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const serverKey = Deno.env.get("ZELLA_SERVER_SECRET_KEY");
  if (!serverKey) return json({ ok: false, error: "try_again" }, 503);

  const raw = await readBodyLimited(req, 50000);
  if (raw === null) return json({ ok: false, error: "too_large" }, 413);
  let payload: unknown;
  try { payload = JSON.parse(raw); } catch { return json({ ok: false, error: "bad_json" }, 400); }
  if (typeof payload !== "object" || payload === null || Array.isArray(payload)) return json({ ok: false, error: "bad_json" }, 400);

  let out: Record<string, unknown>;
  try {
    const res = await fetch(`${Deno.env.get("SUPABASE_URL")}/rest/v1/rpc/zella_capture_google_lead`, {
      method: "POST",
      headers: { "Content-Type": "application/json", apikey: serverKey, Authorization: `Bearer ${serverKey}` },
      body: JSON.stringify({ p_payload: payload }),
      signal: AbortSignal.timeout(8000),   // BE-3
    });
    if (!res.ok) return json({ ok: false, error: "try_again" }, 503);
    const answer: unknown = await res.json();
    // a null or malformed answer is a database failure like any other: the same safe 503, never an uncaught error
    if (typeof answer !== "object" || answer === null || Array.isArray(answer)) return json({ ok: false, error: "try_again" }, 503);
    out = answer as Record<string, unknown>;
  } catch {
    return json({ ok: false, error: "try_again" }, 503);   // timed out or unreachable: Google retries
  }
  // never echo customer data back
  const status = out.ok ? 200 : out.error === "bad_key" ? 401
    : out.error === "bad_payload" ? 400 : out.error === "business_unavailable" ? 410 : 503;
  return json({ ok: Boolean(out.ok), ...(out.duplicate ? { duplicate: true } : {}), ...(out.test ? { test: true } : {}), ...(out.ok ? {} : { error: out.error }) }, status);
}

if (import.meta.main) Deno.serve(handle);
