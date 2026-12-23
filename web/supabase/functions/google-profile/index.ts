// Zella Voice - linking a business's Google Business Profile by its owner signing in to Google (owner decisions D-87
// and D-90, 4 Dec 2026; plan docs/archive/plans/2026-12-04-google-profile-sign-in.md; database sql/zella_google_profile_sign_in.sql).
// Every POST is signed in; the person comes from their own sign-in (never the body, TEN-4), and the database decides
// (ARC-2): who may connect and link is asked with the person's OWN token (so the two-step sign-in counts), the
// server-only steps with the server key and the person from their sign-in.
//   POST { action: "start", business_id }        answers { url } for Google's sign-in page: a random value for this one
//        sign-in is stored (its hash) for that person and business, five minutes; PKCE (S256) with a verifier derived
//        on the server, never stored
//   GET  ?code=...&state=...                      Google sends the person back; nothing is exchanged here: the code and
//        state go on to the app (/app/reviews) in the address fragment, which never reaches a server
//   POST { action: "finish", code, state }        the SAME person, signed in: asked again, the stored value used up once,
//        the code exchanged (with the verifier), the scope checked, the refresh token saved in Vault by the database
//        for that one sign-in (its stored value's hash; a sign-in a disconnect replaced is refused as link_expired),
//        and the person's own Google accounts and locations listed with their own token and saved as the choices
//   POST { action: "candidates", business_id }    the choices again (as the person), for a page reload within 30 minutes
//   POST { action: "link", candidate_id }         the owner's pick (as the person); the database checks everything
//   POST { action: "disconnect", business_id }    the two-step sign-in asked as the person, then the database disconnects
//        and hands the token back once; it is revoked
//        at Google and Google's answer recorded (a failure is audited and alerted, and said truthfully; when even
//        recording it fails twice, the answer says recorded: false and the failure is logged)
// Thin adapter (ARC-3): authenticate, ask the database, call Google with a time limit, report, answer in short names.
// Google's own error text, the keys and any token never leave it. verify_jwt is off (config.toml): Google's redirect
// carries no Supabase sign-in; every POST is checked through Auth. It never reads reviews or posts replies.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { asObject, readJsonLimited } from "../_shared/body.ts";
import { withCors } from "../_shared/cors.ts";
import { checkLimits, idKey, type Limit, TOO_MANY_ATTEMPTS } from "../_shared/rate_limit.ts";
import {
  accountsUrl, allowedGoogleUrl, authorizeUrl, type Candidate, dbError, GOOGLE, googleIdentity, hasBusinessScope, locationsUrl, MAX_ACCOUNTS, MAX_LOCATIONS,
  MAX_PAGES, newNonce, nextPage, nonceHash,
  parseAccounts, parseLocations, pkceChallenge, pkceVerifier, problem, signProfileState, STATE_PROVIDER, STATE_SECONDS, tokenForm, verifyProfileState,
} from "./logic.ts";

const json = (body: unknown, status: number) => new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const env = (k: string) => Deno.env.get(k) ?? "";
const T = 10_000;   // BE-3: every outside call has a time limit
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const STATUS: Record<string, number> = { not_allowed: 403, two_step_required: 403, business_not_active: 403, linked_elsewhere: 409, try_again: 502 };

// SEC-12: per person, then per business once the database has said the person may act for it
export const USER_LIMIT = { max: 20, seconds: 60 }, BUSINESS_LIMIT = { max: 30, seconds: 60 };
async function limit(base: string, server: string, l: Limit): Promise<Response | null> {
  const answer = await checkLimits(base, server, [l]);
  if (answer === "limited") return json({ ok: false, error: "rate_limited", message: TOO_MANY_ATTEMPTS }, 429);
  if (answer === "unavailable") return json({ ok: false, error: "try_again" }, 502);
  return null;
}

type Signed = { ok: true; id: string; auth: string } | { ok: false; res: Response };
async function signedIn(req: Request, base: string, anon: string, server: string): Promise<Signed> {
  const auth = req.headers.get("authorization") ?? "";
  if (!/^Bearer\s+\S+/i.test(auth) || auth.includes(server)) return { ok: false, res: json({ ok: false, error: "sign_in_required" }, 401) };
  try {
    const who = await fetch(`${base}/auth/v1/user`, { headers: { apikey: anon, Authorization: auth }, signal: AbortSignal.timeout(T) });
    if (who.status === 401 || who.status === 403) return { ok: false, res: json({ ok: false, error: "sign_in_required" }, 401) };
    if (!who.ok) return { ok: false, res: json({ ok: false, error: "try_again" }, 502) };
    const user = await who.json();
    if (!user || typeof user.id !== "string" || !UUID.test(user.id)) return { ok: false, res: json({ ok: false, error: "sign_in_required" }, 401) };
    return { ok: true, id: user.id, auth };
  } catch (error) { console.error("sign in check", error instanceof Error ? error.name : "unknown"); return { ok: false, res: json({ ok: false, error: "try_again" }, 502) }; }
}

// One database call. As the person (their token, the public key) or as the server. { ok, value } or { ok: false, error }
type Db = { ok: true; value: unknown } | { ok: false; error: string };
async function db(base: string, key: string, auth: string, name: string, body: unknown): Promise<Db> {
  try {
    const r = await fetch(`${base}/rest/v1/rpc/${name}`, { method: "POST", headers: { "Content-Type": "application/json", apikey: key, Authorization: auth },
      body: JSON.stringify(body), signal: AbortSignal.timeout(T) });
    const v = await r.json().catch(() => null);
    return r.ok ? { ok: true, value: v } : { ok: false, error: dbError(v) };
  } catch (error) { console.error("database call", name, error instanceof Error ? error.name : "unknown"); return { ok: false, error: "try_again" }; }
}
const failed = (e: string) => json({ ok: false, error: e }, STATUS[e] ?? 400);

// One Google call, only to an allowed address (D-90.4). { status: 0 } when it timed out or couldn't be reached.
// object: whether the answer was a JSON object; body is {} when it wasn't (CodeAnt on #268: a caller that reads a list
// from it must treat that as a failure, never as an empty list)
async function google(url: string, init: RequestInit): Promise<{ status: number; body: Record<string, unknown>; object: boolean }> {
  if (!allowedGoogleUrl(url)) throw new Error("google address not allowed");
  try {
    const r = await fetch(url, { ...init, signal: AbortSignal.timeout(T) });
    const b = await r.json().catch(() => null);
    const object = !!b && typeof b === "object" && !Array.isArray(b);
    return { status: r.status, body: object ? b : {}, object };
  } catch (error) { console.error("google", new URL(url).hostname, error instanceof Error ? error.name : "unknown"); return { status: 0, body: {}, object: false }; }
}
// a page of a list: a success answer that is a JSON object (anything else is a failed read, not an empty page)
const listPage = (p: { status: number; object: boolean }) => p.status >= 200 && p.status <= 299 && p.object;

const client = () => ({ id: env("GOOGLE_PROFILE_CLIENT_ID"), secret: env("GOOGLE_PROFILE_CLIENT_SECRET") });
const redirect = () => env("GOOGLE_PROFILE_REDIRECT_URL") || `${env("SUPABASE_URL")}/functions/v1/google-profile`;

// how many entries Google sent in a page (valid or not), so a limit that cut some off is never missed
const listLength = (body: unknown, key: string) => {
  const v = body && typeof body === "object" ? (body as Record<string, unknown>)[key] : null;
  return Array.isArray(v) ? v.length : 0;
};
// The person's own accounts and each account's locations, with their own access token, every page (CodeAnt on #268) up
// to MAX_ACCOUNTS accounts and MAX_LOCATIONS locations. complete: false when a limit, or a page token we won't follow,
// left something out. null when Google failed, or answered a page with something that isn't a JSON object.
async function listProfiles(accessToken: string): Promise<{ list: Candidate[]; complete: boolean } | null> {
  const headers = { Authorization: `Bearer ${accessToken}` };
  const accounts: ReturnType<typeof parseAccounts> = [];
  let complete = true, token: string | undefined, pages = 0;
  const seen = new Set<string>();
  // a page past the limit, or a token Google already sent for this list, is not followed: the list is not complete
  const follow = (next: { token: string }, list: Set<string>) => {
    if (pages >= MAX_PAGES || list.has(next.token)) { complete = false; return false; }
    list.add(next.token); return true;
  };
  for (;;) {
    pages++;
    const a = await google(accountsUrl(token), { headers });
    if (!listPage(a)) return null;
    const got = parseAccounts(a.body), room = MAX_ACCOUNTS - accounts.length;
    if (Math.max(got.length, listLength(a.body, "accounts")) > room) complete = false;
    accounts.push(...got.slice(0, room));
    const next = nextPage(a.body);
    if (next === "none") break;
    if (next === "bad" || accounts.length >= MAX_ACCOUNTS) { complete = false; break; }
    if (!follow(next, seen)) break;
    token = next.token;
  }
  const out: Candidate[] = [];
  for (const acc of accounts) {
    let page: string | undefined;
    const seenHere = new Set<string>();
    for (;;) {
      if (out.length >= MAX_LOCATIONS) { complete = false; break; }
      if (pages >= MAX_PAGES) { complete = false; break; }
      pages++;
      const l = await google(locationsUrl(acc.id, page), { headers });
      if (!listPage(l)) return null;
      const got = parseLocations(acc.id, acc.role, l.body);
      if (Math.max(got.length, listLength(l.body, "locations")) > MAX_LOCATIONS - out.length) complete = false;
      out.push(...got.slice(0, MAX_LOCATIONS - out.length));
      const next = nextPage(l.body);
      if (next === "none") break;
      if (next === "bad") { complete = false; break; }
      if (!follow(next, seenHere)) break;
      page = next.token;
    }
    if ((out.length >= MAX_LOCATIONS || pages >= MAX_PAGES) && !complete) break;
  }
  return { list: out, complete };
}

export const handle = withCors(async (req: Request): Promise<Response> => {
  const base = env("SUPABASE_URL"), server = env("ZELLA_SERVER_SECRET_KEY"), anon = env("SUPABASE_ANON_KEY");
  const secret = env("ZELLA_LINK_SECRET"), app = env("ZELLA_APP_URL");
  if (!base || !server || !anon || secret.length < 32 || !app) return json({ ok: false, error: "not_configured" }, 503);
  const page = `${app.replace(/\/+$/, "")}/app/reviews`;
  const asServer = (name: string, body: unknown) => db(base, server, `Bearer ${server}`, name, body);

  if (req.method === "GET") {
    const q = new URL(req.url).searchParams;
    const back = (outcome: string, why: string) => Response.redirect(`${page}?google=${outcome}&reason=${encodeURIComponent(why)}`, 302);
    const token = q.get("state") ?? "";
    if (!(await verifyProfileState(secret, token))) return back("error", "link_expired");
    if (q.get("error")) return back("cancelled", problem(q.get("error")));
    const code = q.get("code");
    if (!code || code.length > 4096) return back("error", "no_code");
    return Response.redirect(`${page}#${new URLSearchParams({ google_code: code, google_state: token })}`, 302);
  }
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);
  const read = await readJsonLimited(req, 8_000);
  if (!read.ok) return json({ ok: false, error: read.error }, read.error === "too_large" ? 413 : 400);
  const body = asObject(read.value);
  const action = String(body?.action ?? "");
  if (!["start", "finish", "candidates", "link", "disconnect"].includes(action)) return json({ ok: false, error: "bad_request" }, 400);
  const biz = typeof body?.business_id === "string" ? body.business_id : "";
  if (["start", "candidates", "disconnect"].includes(action) && !UUID.test(biz)) return json({ ok: false, error: "bad_request" }, 400);
  const cand = typeof body?.candidate_id === "string" ? body.candidate_id : "";
  if (action === "link" && !UUID.test(cand)) return json({ ok: false, error: "bad_request" }, 400);
  const code = typeof body?.code === "string" ? body.code : "", token = typeof body?.state === "string" ? body.state : "";
  if (action === "finish" && (!code || code.length > 4096 || !token || token.length > 2048)) return json({ ok: false, error: "bad_request" }, 400);

  const who = await signedIn(req, base, anon, server);
  if (!who.ok) return who.res;
  const mine = await limit(base, server, [`google-profile:user:${who.id}`, USER_LIMIT.max, USER_LIMIT.seconds]);
  if (mine) return mine;
  const asPerson = (name: string, b: unknown) => db(base, anon, who.auth, name, b);
  const business = (b: string) => limit(base, server, [`google-profile:business:${idKey(b)}`, BUSINESS_LIMIT.max, BUSINESS_LIMIT.seconds]);
  // the database says why not (asked as the person, so the two-step sign-in counts): the two-step sign-in is named only
  // to the owner of an active business; anything unknown is refused
  const mayConnect = async (b: string): Promise<Response | null> => {
    const why = await asPerson("zella_google_profile_connect_check", { p_business_id: b });
    if (!why.ok) return failed(why.error);
    if (why.value === "ok") return null;
    return failed(["two_step_required", "business_not_active"].includes(String(why.value)) ? String(why.value) : "not_allowed");
  };

  if (action === "start") {
    const no = await mayConnect(biz); if (no) return no;
    const theirs = await business(biz); if (theirs) return theirs;
    const c = client();
    if (!c.id || !c.secret) return json({ ok: false, error: "provider_not_configured" }, 503);
    const n = newNonce();
    // read before the state is issued: the signed state's exp then never outlives the database's (CodeAnt on #268)
    const started = Date.now() / 1000;
    const issued = await asServer("zella_oauth_state_issue", { p_nonce_hash: await nonceHash(n), p_user_id: who.id, p_business_id: biz, p_provider: STATE_PROVIDER, p_seconds: STATE_SECONDS });
    if (!issued.ok || issued.value !== true) return failed("try_again");
    const state = await signProfileState(secret, { b: biz, u: who.id, n }, started);
    return json({ ok: true, url: authorizeUrl(c.id, redirect(), state, await pkceChallenge(await pkceVerifier(secret, n))) }, 200);
  }

  if (action === "finish") {
    const s = await verifyProfileState(secret, token);
    if (!s) return json({ ok: false, error: "link_expired" }, 400);
    // the person finishing must be the person who started
    if (s.u !== who.id) return json({ ok: false, error: "not_your_sign_in" }, 403);
    const no = await mayConnect(s.b); if (no) return no;
    const theirs = await business(s.b); if (theirs) return theirs;
    // the Google client is checked before the state is used up, so the link still works once it is set up (CodeAnt
    // nitpick on #268)
    const c = client();
    if (!c.id || !c.secret) return json({ ok: false, error: "provider_not_configured" }, 503);
    const used = await asServer("zella_oauth_state_consume", { p_nonce_hash: await nonceHash(s.n), p_user_id: s.u, p_business_id: s.b, p_provider: STATE_PROVIDER });
    if (!used.ok) return failed("try_again");
    if (used.value !== true) return json({ ok: false, error: "link_expired" }, 400);
    const t = await google(GOOGLE.token, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: tokenForm(c.id, c.secret, redirect(), code, await pkceVerifier(secret, s.n)) });
    // Google unreachable or answering 5xx is its outage, not a bad request (502); the state is used up, so the page is
    // told to start the sign-in again (CodeAnt on #268)
    if (t.status === 0 || t.status >= 500) return json({ ok: false, error: "provider_unavailable", start_again: true }, 502);
    if (t.status < 200 || t.status > 299) return json({ ok: false, error: problem(t.body.error ?? "token_exchange_failed") }, 400);
    // no access token: Google's answer can't be used, whatever else it holds (CodeAnt nitpick on #268)
    if (typeof t.body.access_token !== "string") return json({ ok: false, error: "provider_unavailable", start_again: true }, 502);
    if (typeof t.body.refresh_token !== "string") return json({ ok: false, error: "no_refresh_token", start_again: true }, 400);
    if (!hasBusinessScope(t.body.scope)) return json({ ok: false, error: "scope_missing" }, 400);
    const id = googleIdentity(t.body.id_token, c.id);
    if ("error" in id) return json({ ok: false, error: id.error }, 400);
    const saved = await asServer("zella_google_profile_connection_save", { p_user_id: s.u, p_business_id: s.b, p_google_subject: id.subject,
      p_google_email: id.email, p_scopes: t.body.scope, p_refresh_token: t.body.refresh_token, p_nonce_hash: await nonceHash(s.n) });
    if (!saved.ok) return failed(saved.error);
    const found = await listProfiles(t.body.access_token);
    if (found === null) {
      // the connection is asked for again (CodeAnt nitpick on #268): a disconnect while the list was read leaves none, so
      // the answer never says the sign-in was saved; when it can't be read, it was saved just before, so that stands
      const now = await asPerson("zella_google_profile_status", { p_business_id: s.b });
      if (now.ok && asObject(now.value)?.status !== "connected") return json({ ok: false, error: "not_connected", saved: false }, 400);
      return json({ ok: false, error: "google_list_unavailable", saved: true }, 502);
    }
    // with the Google account that fetched it: a late list from an earlier sign-in is refused (STALE_SIGN_IN)
    const list = await asServer("zella_google_profile_candidates_save", { p_user_id: s.u, p_business_id: s.b, p_items: found.list, p_google_subject: id.subject });
    // the connection is already saved: say so, so the page never says nothing changed; unless a disconnect while the
    // list was read removed it (not_connected), when it is not (CodeAnt nitpick on #268)
    if (!list.ok) return json({ ok: false, error: list.error, saved: list.error !== "not_connected" }, STATUS[list.error] ?? 400);
    return json({ ok: true, business_id: s.b, candidates: list.value, complete: found.complete }, 200);
  }

  if (action === "candidates") {
    const r = await asPerson("zella_google_profile_candidates", { p_business_id: biz });
    if (!r.ok) return failed(r.error);
    // a business paused or closed since the list was made can't link (link refuses business_not_active), so no choice is
    // offered and each says why (CodeAnt nitpick on #268); asked as the person, as linking is
    const why = await asPerson("zella_google_profile_connect_check", { p_business_id: biz });
    if (why.ok && why.value === "business_not_active" && Array.isArray(r.value)) {
      return json({ ok: true, candidates: r.value.map((x) => ({ ...(asObject(x) ?? {}), can_link: false, reason: "business_not_active" })) }, 200);
    }
    return json({ ok: true, candidates: r.value }, 200);
  }

  if (action === "link") {
    const r = await asPerson("zella_google_profile_link", { p_candidate_id: cand });
    if (!r.ok) return failed(r.error);
    const v = asObject(r.value);
    if (v?.linked === true) return json({ ok: true, location_title: v.location_title ?? null, not_posted: v.not_posted ?? 0 }, 200);
    return failed(v?.code === "LOCATION_LINKED_ELSEWHERE" ? "linked_elsewhere" : "try_again");
  }

  // disconnect: the two-step sign-in asked as the person (their own token, so it counts; D-90.1), then the database
  // checks the owner (the person from the sign-in) and hands the token back once. Unlike connecting, a suspended or
  // cancelled business's owner may still disconnect.
  const twoStep = await asPerson("zella_mfa_satisfied", {});
  if (!twoStep.ok) return failed(twoStep.error);
  if (twoStep.value !== true) return failed("two_step_required");
  // no per business limit here: it would be used up before the database says this person is the owner (the per
  // person limit above still applies, and a disconnect changes nothing once disconnected)
  const r = await asServer("zella_google_profile_disconnect", { p_user_id: who.id, p_business_id: biz });
  if (!r.ok) return failed(r.error);
  const tokenBack = asObject(r.value)?.token;
  if (typeof tokenBack !== "string" || !tokenBack) return json({ ok: true, revoked: null }, 200);
  const rev = await google(GOOGLE.revoke, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body: new URLSearchParams({ token: tokenBack }) });
  const ok = rev.status >= 200 && rev.status <= 299;
  // the token is already gone from the database, so this is the only chance to record a failed revoke (its audit row
  // and the team's alert): tried twice, then logged and said (recorded: false), never treated as done
  let recorded = (await asServer("zella_google_profile_revoke_result", { p_business_id: biz, p_ok: ok })).ok;
  if (!recorded) recorded = (await asServer("zella_google_profile_revoke_result", { p_business_id: biz, p_ok: ok })).ok;
  if (!recorded) {
    console.error("google-profile revoke result not recorded", JSON.stringify({ business_id: biz, revoked: ok }));
    return json({ ok: true, revoked: ok, recorded: false }, 200);
  }
  return json({ ok: true, revoked: ok }, 200);
});

if (import.meta.main) Deno.serve(handle);
