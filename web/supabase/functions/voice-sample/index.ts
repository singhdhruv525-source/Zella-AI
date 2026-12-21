// Zella Voice - a short sample of an approved receptionist voice, for the voice picker (Settings > Voice, the admin
// create business wizard and the self sign-up voice step).
//   POST { voice_id, line?, text?, business_id? }   a signed in member of a business, an active Zella Voice admin, or a
//   person with an open self sign-up application while sign-up is open (zella_signup_status)
//   line: one of the preview lines (logic.ts LINE_KEYS, "answer" when left out) or "custom" with text (at most 120
//   characters, plain text, no links or phone numbers; 5 a day and 1 a minute per person; needs voice_samples_live).
//   {business} in a line is the business's name: the member's business named by business_id, or the applicant's.
// Zella Voice uses Cartesia only (owner, 21 Dec 2026, D-335).
// Answers { ok: true, url, expires_in } (a signed link to an MP3 that lives 5 minutes), or { ok: false, state:
// "not_available" } when there is no sample to give yet (a Vapi voice, a provider key or model not set, or a sample
// not made yet while voice_samples_live is off): the picker
// says so quietly on the card. A sample is made once per voice and line (logic.ts) and kept in the private
// voice-samples bucket (sql/zella_voice_samples.sql); later presses only sign a link. The key is the function secret
// CARTESIA_API_KEY, never logged or returned. A custom line's text is never logged or stored, only its hash.
// verify_jwt is off (config.toml), like the other functions that check the caller through the database.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { withCors } from "../_shared/cors.ts";
import { asObject, readJsonLimited } from "../_shared/body.ts";
import { checkLimits, TOO_MANY_ATTEMPTS } from "../_shared/rate_limit.ts";
import { businessName, checkCustom, CUSTOM_WORDS, hasNativeId, isSupported, lineKey, looksLikeMp3, presetText, providerRequest, sampleLanguage, samplePath, signupMayListen, VOICE_ID } from "./logic.ts";

// Per person (any voice) and per person and voice: a person trying voices never reaches these; they stop a loop.
export const USER_LIMIT = { max: 40, seconds: 600 }, VOICE_LIMIT = { max: 6, seconds: 60 };
// "Write your own": at most 1 a minute and 5 a day per person (owner, 21 Dec 2026)
export const CUSTOM_MINUTE = { max: 1, seconds: 60 }, CUSTOM_DAY = { max: 5, seconds: 86_400 };
export const LINK_SECONDS = 300;
const TIMEOUT_MS = 10_000, PROVIDER_TIMEOUT_MS = 15_000;   // BE-3
const BUCKET = "voice-samples";
const KEY_ENV = { cartesia: "CARTESIA_API_KEY" } as const;

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const notAvailable = () => json({ ok: false, state: "not_available" }, 200);
const tryAgain = () => json({ ok: false, error: "try_again" }, 503);

export async function handle(req: Request): Promise<Response> {
  try { return await route(req); } catch { return tryAgain(); }   // a timeout or a failed call is "try again", never a 500
}

async function route(req: Request): Promise<Response> {
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const base = Deno.env.get("SUPABASE_URL"), server = Deno.env.get("ZELLA_SERVER_SECRET_KEY"), anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (!base || !server || !anon) return json({ ok: false, error: "not_configured" }, 503);
  const read = await readJsonLimited(req, 4_000);   // SEC-12
  if (!read.ok) return json({ ok: false, error: read.error }, read.error === "too_large" ? 413 : 400);
  const body = asObject(read.value);
  const voiceId = typeof body?.voice_id === "string" ? body.voice_id : "";
  if (!VOICE_ID.test(voiceId)) return json({ ok: false, error: "bad_request" }, 400);
  const key0 = lineKey(body?.line);
  if (!key0) return json({ ok: false, error: "bad_request" }, 400);
  const businessId = typeof body?.business_id === "string" && /^[0-9a-f-]{36}$/i.test(body.business_id) ? body.business_id.toLowerCase() : null;
  let custom: string | null = null;
  if (key0 === "custom") {
    const checked = checkCustom(body?.text);
    if (!checked.ok) return json({ ok: false, error: "custom_refused", reason: checked.reason, message: CUSTOM_WORDS[checked.reason] }, 400);
    custom = checked.text;
  }
  const auth = req.headers.get("authorization") ?? "";
  if (!/^Bearer\s+\S+/i.test(auth) || auth.includes(server)) return json({ ok: false, error: "sign_in_required" }, 401);

  const asUser = { apikey: anon, Authorization: auth }, asServer = { apikey: server, Authorization: `Bearer ${server}` };
  const rpc = (fn: string, args: unknown, headers: Record<string, string>) => fetch(`${base}/rest/v1/rpc/${fn}`, {
    method: "POST", headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(args), signal: AbortSignal.timeout(TIMEOUT_MS) });

  // who: the sign in, then an active Zella Voice admin (zella_admin_role) or an active member of a business (zella_my_workspaces)
  const who = await fetch(`${base}/auth/v1/user`, { headers: asUser, signal: AbortSignal.timeout(TIMEOUT_MS) });
  if (!who.ok) return who.status >= 500 ? tryAgain() : json({ ok: false, error: "sign_in_required" }, 401);
  const user = await who.json().catch(() => null);
  if (!user || typeof user.id !== "string" || !user.id) return json({ ok: false, error: "sign_in_required" }, 401);
  const role = await rpc("zella_admin_role", {}, asUser);
  if (!role.ok) return tryAgain();
  let name: string | null = null;
  if (typeof (await role.json().catch(() => null)) !== "string") {
    const spaces = await rpc("zella_my_workspaces", {}, asUser);
    if (!spaces.ok) return tryAgain();
    const list = await spaces.json().catch(() => null);
    if (Array.isArray(list) && list.length > 0) {
      const mine = businessId ? list.find((w) => w && typeof w === "object" && String(w.id).toLowerCase() === businessId) : null;
      name = businessName(mine?.name);
    } else {
      // someone signing up (ARCHITECTURE §10.21, D-333): their own sign-up application lets them hear the samples on the
      // "Give Ava a voice" step, only while sign-up is open and the application is still open; a failed status call is
      // "try again", not a refusal; {business} is their business's name once saved
      const status = await rpc("zella_signup_status", {}, asUser);
      if (!status.ok) return tryAgain();
      const answer = await status.json().catch(() => null);
      if (!signupMayListen(answer)) return json({ ok: false, error: "not_allowed" }, 403);
      name = businessName(answer.application?.business?.name);
    }
  }

  const limited = await checkLimits(base, server, [[`voice-sample:user:${user.id}`, USER_LIMIT.max, USER_LIMIT.seconds],
    [`voice-sample:voice:${user.id}:${voiceId}`, VOICE_LIMIT.max, VOICE_LIMIT.seconds]]);
  if (limited === "limited") return json({ ok: false, error: "rate_limited", limit: "samples", message: TOO_MANY_ATTEMPTS }, 429);
  if (limited === "unavailable") return tryAgain();

  // only a voice on the approved list
  const choicesRes = await rpc("zella_voice_choices", {}, asServer);
  if (!choicesRes.ok) return tryAgain();
  const choices = await choicesRes.json().catch(() => null);
  const choice = Array.isArray(choices) ? choices.find((c) => c && typeof c === "object" && c.id === voiceId) : null;
  if (!choice) return json({ ok: false, error: "unknown_voice" }, 400);
  const provider = choice.provider;
  if (!isSupported(provider) || !hasNativeId(provider, voiceId)) return notAvailable();
  const language = sampleLanguage(choice.language);
  const transcript = custom ?? presetText(key0 === "custom" ? "answer" : key0, language, name);
  const path = await samplePath(provider, voiceId, transcript);

  // a signed link, "missing" only when storage says the sample isn't there, or null for any other failure: a storage
  // outage must never send another paid request for a sample that already exists
  const sign = async (): Promise<string | "missing" | null> => {
    const r = await fetch(`${base}/storage/v1/object/sign/${BUCKET}/${path}`, { method: "POST", headers: { "Content-Type": "application/json", ...asServer },
      body: JSON.stringify({ expiresIn: LINK_SECONDS }), signal: AbortSignal.timeout(TIMEOUT_MS) });
    if (!r.ok) {
      const text = r.status === 400 || r.status === 404 ? await r.text().catch(() => "") : "";
      return r.status === 404 || /not.?found/i.test(text) ? "missing" : null;
    }
    const signed = (await r.json().catch(() => null))?.signedURL;
    return typeof signed === "string" && signed.startsWith("/object/sign/") ? `${base}/storage/v1${signed}` : null;
  };
  const raw = async (k: string) => {
    const r = await rpc("zella_setting", { p_key: k, p_default: null }, asServer);
    if (!r.ok) throw new Error("setting");
    return await r.json().catch(() => null);
  };
  // a line the person wrote needs the owner's switch even when it was made before, and counts against the person's custom
  // previews only once every check has passed (a refused request never uses one up)
  if (custom !== null) {
    if ((await raw("voice_samples_live")) !== true || !Deno.env.get(KEY_ENV[provider])) return notAvailable();
    for (const [limit, words] of [[CUSTOM_MINUTE, "minute_limit"], [CUSTOM_DAY, "day_limit"]] as const) {
      const r = await checkLimits(base, server, [[`voice-sample:custom:${limit.seconds}:${user.id}`, limit.max, limit.seconds]]);
      if (r === "limited") {
        return json({ ok: false, error: "rate_limited", limit: words === "day_limit" ? "custom_day" : "custom_minute", message: CUSTOM_WORDS[words] }, 429);
      }
      if (r === "unavailable") return tryAgain();
    }
  }
  const cached = await sign();
  if (cached === null) return tryAgain();
  if (cached !== "missing") return json({ ok: true, url: cached, expires_in: LINK_SECONDS }, 200);

  // not made yet: once, with the provider's key and model; nothing is said about the business
  const key = Deno.env.get(KEY_ENV[provider]);
  if (!key) return notAvailable();
  const setting = async (k: string) => {
    const v = await raw(k);
    return typeof v === "string" && /^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$/.test(v) ? v : null;
  };
  // a new sample is a paid request: only while the owner has switched voice_samples_live on (sql/zella_voice_samples.sql)
  if ((await raw("voice_samples_live")) !== true) return notAvailable();
  const model = await setting("voice_cartesia_model");
  if (!model) return notAvailable();
  const ask = providerRequest(voiceId, language, key, model, transcript);
  const made = await fetch(ask.url, { ...ask.init, signal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS) }).catch(() => null);
  if (!made?.ok) {
    console.error("voice sample not made", provider, made ? made.status : "no answer");   // the status only, never the key or the body
    return made && (made.status === 401 || made.status === 403) ? notAvailable() : tryAgain();
  }
  const bytes = new Uint8Array(await made.arrayBuffer());
  if (!looksLikeMp3(bytes)) return tryAgain();
  const put = await fetch(`${base}/storage/v1/object/${BUCKET}/${path}`, {
    method: "POST", headers: { "Content-Type": "audio/mpeg", "x-upsert": "false", "cache-control": "31536000", ...asServer },
    body: bytes, signal: AbortSignal.timeout(TIMEOUT_MS) });
  // another press may have stored the same sample a moment earlier: that copy is used
  if (!put.ok && put.status !== 409 && put.status !== 400) return tryAgain();
  const url = await sign();
  return url && url !== "missing" ? json({ ok: true, url, expires_in: LINK_SECONDS }, 200) : tryAgain();
}

if (import.meta.main) Deno.serve(withCors(handle));
