// Zella Voice - signup-check: the few things the self sign-up screens need from the server before (or while) a person
// signs up (ARCHITECTURE §10.21, D-333, D-334). Every answer is read only.
//   POST { action: "available" }                          anyone: is self sign-up open (the self_signup_live switch)
//   POST { action: "email_exists", email, captcha_token } anyone: does this email already have a Zella Voice account.
//        The owner chose to say so at once (D-333), so this answer is guarded: the bot check token is verified with
//        Cloudflare Turnstile first (the secret TURNSTILE_SECRET_KEY, never in code or logs): solved, on one of our own
//        addresses (TURNSTILE_HOSTNAMES) and for this action (logic.ts). Then
//        zella_signup_email_exists counts it per IP and per email and audits only a sha256. It answers only
//        { ok, exists }. Without the secret or the addresses it answers { ok: false, state: "not_available" } and the screen goes straight
//        to the email code.
//   POST { action: "catalog" }                            a signed in person: the approved voices, the "how calls are
//        handled" text and its version, the industries, and the current price list (plans, the limits the cards show,
//        and the monthly add-ons each plan may have). Nothing about any business.
// The email is never logged. verify_jwt is off (config.toml): the caller is checked here.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { withCors } from "../_shared/cors.ts";
import { asObject, readJsonLimited } from "../_shared/body.ts";
import { clientIp } from "../_shared/client_ip.ts";
import { checkLimits, TOO_MANY_ATTEMPTS } from "../_shared/rate_limit.ts";
import { allowedHostnames, captchaPassed, cleanEmail, shapeCatalog } from "./logic.ts";

const TIMEOUT_MS = 10_000;
const TURNSTILE_URL = "https://challenges.cloudflare.com/turnstile/v0/siteverify";
// per IP, before anything else is read (the database counts the email checks again, per IP and per email)
export const IP_LIMIT = { max: 60, seconds: 60 };
export const CATALOG_LIMIT = { max: 30, seconds: 60 };

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const tryAgain = () => json({ ok: false, error: "try_again" }, 503);

export async function handle(req: Request): Promise<Response> {
  try { return await route(req); } catch { return tryAgain(); }
}

async function route(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const base = Deno.env.get("SUPABASE_URL"), server = Deno.env.get("ZELLA_SERVER_SECRET_KEY"), anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (!base || !server || !anon) return json({ ok: false, error: "not_configured" }, 503);
  const read = await readJsonLimited(req, 4_000);   // SEC-12
  if (!read.ok) return json({ ok: false, error: read.error }, read.error === "too_large" ? 413 : 400);
  const body = asObject(read.value);
  const action = typeof body?.action === "string" ? body.action : "";
  const asServer = { apikey: server, Authorization: `Bearer ${server}` };
  const rpc = (fn: string, args: unknown, headers: Record<string, string>) => fetch(`${base}/rest/v1/rpc/${fn}`, {
    method: "POST", headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(args), signal: AbortSignal.timeout(TIMEOUT_MS) });
  const rest = (path: string) => fetch(`${base}/rest/v1/${path}`, { headers: asServer, signal: AbortSignal.timeout(TIMEOUT_MS) });
  const setting = async (key: string) => {
    const r = await rpc("zella_setting", { p_key: key, p_default: null }, asServer);
    if (!r.ok) throw new Error("setting");
    return await r.json().catch(() => null);
  };

  const ip = clientIp(req.headers);
  if (!["available", "email_exists", "catalog"].includes(action)) return json({ ok: false, error: "bad_request" }, 400);
  const ipLimited = await checkLimits(base, server, [[`signup-check:ip:${ip ?? "unknown"}`, IP_LIMIT.max, IP_LIMIT.seconds]]);
  if (ipLimited === "limited") return json({ ok: false, error: "rate_limited", message: TOO_MANY_ATTEMPTS }, 429);
  if (ipLimited === "unavailable") return tryAgain();

  const open = (await setting("self_signup_live")) === true;
  if (action === "available") return json({ ok: true, available: open });
  if (!open) return json({ ok: false, state: "not_available" });

  if (action === "email_exists") {
    const email = cleanEmail(body?.email);
    if (!email) return json({ ok: false, error: "bad_email" }, 400);
    const secret = Deno.env.get("TURNSTILE_SECRET_KEY");
    if (!secret || !ip) return json({ ok: false, state: "not_available" });   // no bot check set up: the screen skips this
    const hostnames = allowedHostnames(Deno.env.get("TURNSTILE_HOSTNAMES"));
    if (!hostnames.length) {   // closed, before a token is spent; the screen skips this too
      console.error("turnstile_hostnames_missing");
      return json({ ok: false, state: "not_available" });
    }
    const token = typeof body?.captcha_token === "string" ? body.captcha_token : "";
    if (!token || token.length > 2048) return json({ ok: false, error: "captcha_required" }, 400);
    const form = new FormData();
    form.append("secret", secret); form.append("response", token); form.append("remoteip", ip);
    const verify = await fetch(TURNSTILE_URL, { method: "POST", body: form, signal: AbortSignal.timeout(TIMEOUT_MS) });
    if (!verify.ok) return tryAgain();
    const verdict = await verify.json().catch(() => null);
    if (!captchaPassed(verdict, hostnames)) return json({ ok: false, error: "captcha_failed" }, 400);
    const r = await rpc("zella_signup_email_exists", { p_email: email, p_ip: ip }, asServer);
    if (!r.ok) {
      const text = await r.text().catch(() => "");
      if (/RATE_LIMITED/.test(text)) return json({ ok: false, error: "rate_limited", message: TOO_MANY_ATTEMPTS }, 429);
      return tryAgain();
    }
    const exists = await r.json().catch(() => null);
    return typeof exists === "boolean" ? json({ ok: true, exists }) : tryAgain();
  }

  // catalog: a signed in person only
  const auth = req.headers.get("authorization") ?? "";
  if (!/^Bearer\s+\S+/i.test(auth) || auth.includes(server)) return json({ ok: false, error: "sign_in_required" }, 401);
  const who = await fetch(`${base}/auth/v1/user`, { headers: { apikey: anon, Authorization: auth }, signal: AbortSignal.timeout(TIMEOUT_MS) });
  if (!who.ok) return who.status >= 500 ? tryAgain() : json({ ok: false, error: "sign_in_required" }, 401);
  const user = await who.json().catch(() => null);
  if (!user || typeof user.id !== "string" || !user.id) return json({ ok: false, error: "sign_in_required" }, 401);
  const limited = await checkLimits(base, server, [[`signup-check:catalog:${user.id}`, CATALOG_LIMIT.max, CATALOG_LIMIT.seconds]]);
  if (limited === "limited") return json({ ok: false, error: "rate_limited", message: TOO_MANY_ATTEMPTS }, 429);
  if (limited === "unavailable") return tryAgain();

  const version = await rest("pricing_catalog_versions?select=version&is_current=is.true");
  const v = version.ok ? (await version.json().catch(() => null))?.[0]?.version : null;
  if (typeof v !== "string" || !/^v\d{1,4}$/.test(v)) return tryAgain();
  const [plans, limits, addons, addonPlans, industries, voices, calls] = await Promise.all([
    rest(`pricing_plans?select=plan_code,tier,name,sort_order,priced_per_business,monthly_price_cents,yearly_price_cents,setup_fee_cents&catalog_version=eq.${v}`),
    rest(`pricing_plan_limits?select=plan_code,limit_key,value,unlimited&catalog_version=eq.${v}`),
    rest(`pricing_addons?select=addon_code,kind,name,sort_order,price_cents,billing&catalog_version=eq.${v}`),
    rest(`pricing_addon_plans?select=addon_code,plan_code,availability,price_cents&catalog_version=eq.${v}`),
    rest("industries?select=id,name,regulated,launch_state&is_active=is.true&order=name.asc"),
    rpc("zella_voice_choices", {}, asServer),
    setting("signup_calls_consent"),
  ]);
  if (![plans, limits, addons, addonPlans, industries, voices].every((r) => r.ok)) return tryAgain();
  const [p, l, a, ap, ind, vc] = await Promise.all([plans, limits, addons, addonPlans, industries, voices].map((r) => r.json().catch(() => null)));
  if (![p, l, a, ap, ind, vc].every(Array.isArray)) return tryAgain();
  const callsText = calls && typeof calls === "object" && typeof calls.text === "string" ? { version: String(calls.version ?? ""), text: calls.text } : null;
  return json({
    ok: true,
    catalog: shapeCatalog(v, p, l, a, ap),
    industries: ind.map((i: { id: string; name: string; regulated: boolean; launch_state: string }) =>
      ({ id: i.id, name: i.name, open: !i.regulated && i.launch_state === "launched" })),
    voices: vc.filter((x: unknown) => x && typeof x === "object").map((x: Record<string, unknown>) =>
      ({ id: x.id, name: x.name, provider: x.provider, language: x.language, gender: x.gender })),
    calls_consent: callsText,
  });
}

if (import.meta.main) Deno.serve(withCors(handle));
