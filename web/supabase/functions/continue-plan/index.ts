// Zella Voice: "Continue my plan" link from the cancellation email.
// Rate limited per visitor address and per business (SEC-12, see VISITOR_LIMIT below).
//
// Public function (deploy with --no-verify-jwt): the business owner is not
// signed in when they click the email link. Access is controlled by the
// signed token instead, which is only valid for one business and one
// specific cancellation date.
//
//   POST { token, action: "preview" }  -> business name and end date
//   POST { token, action: "continue" } -> removes the scheduled cancellation

import { withCors } from "../_shared/cors.ts";
import { asObject, readJsonLimited } from "../_shared/body.ts";
import { createClient } from "@supabase/supabase-js";
import { fetchWithTimeout } from "../_shared/timeout_fetch.ts";
import { clientIp } from "../_shared/client_ip.ts";
import { checkLimits, idKey, type Limit, TOO_MANY_ATTEMPTS } from "../_shared/rate_limit.ts";

// Rate limits (SEC-12, conformance G-6), counted by the shared database counter before the business is read or
// changed: per visitor address before the link is checked, then per business once the signed link names it. The link
// is opened by the owner, not a signed-in person, so the visitor address stands in for the person. These are
// defaults a normal owner never reaches (the page asks twice: once to show the plan, once to continue it); the owner
// can change them here.
export const VISITOR_LIMIT = { max: 30, seconds: 60 }, BUSINESS_LIMIT = { max: 10, seconds: 60 };

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respond(data: unknown, status = 200) {
  return Response.json(data, { status, headers: corsHeaders });
}

function base64UrlToBytes(value: string) {
  const padded = value.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(value.length / 4) * 4, "=");
  const binary = atob(padded);
  return Uint8Array.from(binary, (c) => c.charCodeAt(0));
}

async function verify(secret: string, token: string) {
  const [payload, signature] = token.split(".");
  if (!payload || !signature) return null;

  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"],
  );

  let valid = false;
  try {
    // crypto.subtle.verify compares in constant time.
    valid = await crypto.subtle.verify(
      "HMAC", key, base64UrlToBytes(signature), new TextEncoder().encode(payload),
    );
  } catch {
    return null;
  }
  if (!valid) return null;

  try {
    const data = JSON.parse(new TextDecoder().decode(base64UrlToBytes(payload)));
    if (typeof data.b !== "string" || typeof data.c !== "string") return null;
    return { businessId: data.b as string, cancelAt: data.c as string };
  } catch {
    return null;
  }
}

// null when the request may go on; otherwise the answer: 429 over the limit, 503 when the counter can't be checked
async function limit(base: string, server: string, l: Limit): Promise<Response | null> {
  const answer = await checkLimits(base, server, [l]);
  if (answer === "limited") return respond({ error: TOO_MANY_ATTEMPTS }, 429);
  if (answer === "unavailable") return respond({ error: "Something went wrong. Please try again." }, 503);
  return null;
}

export async function handler(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respond({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serverSecretKey = Deno.env.get("ZELLA_SERVER_SECRET_KEY");
  const linkSecret = Deno.env.get("ZELLA_LINK_SECRET");

  if (!supabaseUrl || !serverSecretKey || !linkSecret) {
    console.error("continue-plan configuration is missing");
    return respond({ error: "This link can't be used right now. Please contact Zella Voice support." }, 500);
  }

  let body: Record<string, unknown>;
  const read = await readJsonLimited(req, 8_000);   // SEC-12
  if (!read.ok) return respond({ error: read.error === "too_large" ? "Request too large" : "Invalid request" }, read.error === "too_large" ? 413 : 400);
  const obj = asObject(read.value);
  if (!obj) return respond({ error: "Invalid request" }, 400);
  body = obj;

  const ip = clientIp(req.headers) ?? "unknown";   // never the caller-written first X-Forwarded-For value
  const visitor = await limit(supabaseUrl, serverSecretKey, [`continue-plan:ip:${ip}`, VISITOR_LIMIT.max, VISITOR_LIMIT.seconds]);
  if (visitor) return visitor;

  const token = typeof body.token === "string" ? body.token.slice(0, 2000) : "";
  const action = body.action === "continue" ? "continue" : "preview";
  const claims = token ? await verify(linkSecret, token) : null;

  if (!claims) return respond({ status: "invalid" });
  const busy = await limit(supabaseUrl, serverSecretKey, [`continue-plan:business:${idKey(claims.businessId)}`, BUSINESS_LIMIT.max, BUSINESS_LIMIT.seconds]);
  if (busy) return busy;

  const admin = createClient(supabaseUrl, serverSecretKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch: fetchWithTimeout() },
  });

  // The database decides (ARC-2, NN-6): one server-only function reads the business, checks that the cancellation is
  // still the one this link was for, and on "continue" clears it and writes the audit row in the same transaction
  // (sql/zella_continue_plan_link.sql). Its answer is passed on as is: status, and the name, end and zone it read.
  const { data, error } = await admin.rpc("zella_continue_plan_link", {
    p_business_id: claims.businessId,
    p_cancel_at: claims.cancelAt,
    p_continue: action === "continue",
    p_user_agent: req.headers.get("user-agent")?.slice(0, 300) ?? null,
  });
  if (error || !data || typeof (data as { status?: unknown }).status !== "string") {
    console.error("continue-plan failed", error?.code ?? "no answer");
    return respond({ error: "Something went wrong. Please try again." }, 500);
  }
  return respond(data);
}

if (import.meta.main) Deno.serve(withCors(handler));
