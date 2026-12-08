// The Google Business Profile sign-in (OAuth 2.0 authorization code with PKCE) for linking a business's Google profile
// (owner decisions D-87 and D-90; sql/zella_google_profile_sign_in.sql). Pure, unit tested in logic_test.ts. Nothing here
// logs or returns a token.
// The Google addresses and answer shapes follow Google's published Business Profile API documentation (Account Management
// v1 accounts.list, Business Information v1 accounts.locations.list with Location.metadata.hasVoiceOfMerchant); they are
// checked against Google during the owner's verification step before anything is switched on.
import { newNonce, nonceHash } from "../calendar-connect/logic.ts";
export { newNonce, nonceHash };

// the provider name in oauth_states, kept apart from the calendar's "google" and the mailbox's "gmail"
export const STATE_PROVIDER = "google_profile";
export const STATE_SECONDS = 300;
export const BUSINESS_SCOPE = "https://www.googleapis.com/auth/business.manage";
// Google offers only this one permission for the Business Profile APIs; the owner accepted it (D-90.4). This function
// only signs in and lists the person's accounts and locations; reading reviews and posting approved replies is the
// Review Replies worker's job.
export const GOOGLE = {
  authorize: "https://accounts.google.com/o/oauth2/v2/auth",
  token: "https://oauth2.googleapis.com/token",
  revoke: "https://oauth2.googleapis.com/revoke",
  accounts: "https://mybusinessaccountmanagement.googleapis.com/v1/accounts",
  info: "https://mybusinessbusinessinformation.googleapis.com/v1",
} as const;
export const MAX_ACCOUNTS = 10, MAX_LOCATIONS = 100;
// at most this many list requests to Google per sign-in, accounts and locations together (CodeAnt P2 on #268): pages with
// a next token but nothing usable can never make the function call Google without end
export const MAX_PAGES = 30;

const enc = new TextEncoder();
const b64url = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const fromB64url = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(s.length / 4) * 4, "=")), (c) => c.charCodeAt(0));
async function hmac(secret: string, data: string) {
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return b64url(new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(data))));
}
function same(a: string, b: string) { if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i); return d === 0; }
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// k: "gprofile" marks this kind of sign-in, so a calendar or mailbox state can never finish it, nor the other way round
export type ProfileState = { k: "gprofile"; b: string; u: string; n: string; exp: number };
// a state this function signs is under 350 characters; a longer one is refused before its signature is computed (CodeAnt
// nitpick on #268)
export const MAX_STATE_LENGTH = 512;
// now: when the sign-in started, read BEFORE the database's state is issued (index.ts), so exp, rounded down, is never
// later than the database's expiry, which is counted from the issue (CodeAnt on #268)
export async function signProfileState(secret: string, s: { b: string; u: string; n: string }, now = Date.now() / 1000): Promise<string> {
  const body = b64url(enc.encode(JSON.stringify({ k: "gprofile", b: s.b, u: s.u, n: s.n, exp: Math.floor(now) + STATE_SECONDS })));
  return `${body}.${await hmac(secret, body)}`;
}
export async function verifyProfileState(secret: string, token: string, now = Date.now() / 1000): Promise<ProfileState | null> {
  const t = String(token ?? "");
  if (t.length > MAX_STATE_LENGTH) return null;
  const [body, sig, extra] = t.split(".");
  if (!body || !sig || extra !== undefined || !same(sig, await hmac(secret, body))) return null;
  try {
    const s = JSON.parse(new TextDecoder().decode(fromB64url(body)));
    if (!s || s.k !== "gprofile" || !UUID.test(s.b) || !UUID.test(s.u) || typeof s.exp !== "number" || s.exp < now
        || typeof s.n !== "string" || !/^[A-Za-z0-9_-]{16,64}$/.test(s.n)) return null;
    return { k: "gprofile", b: s.b, u: s.u, n: s.n, exp: s.exp };
  } catch { return null; }
}

// PKCE (RFC 7636, S256). The verifier is derived from the server secret and this sign-in's random value, so it is never
// stored: Google's sign-in page sees only the challenge, and the verifier goes only to Google's token endpoint, from the
// server, with the code.
export async function pkceVerifier(secret: string, nonce: string): Promise<string> { return await hmac(secret, `pkce:${nonce}`); }
export async function pkceChallenge(verifier: string): Promise<string> {
  return b64url(new Uint8Array(await crypto.subtle.digest("SHA-256", enc.encode(verifier))));
}

export function authorizeUrl(clientId: string, redirectUri: string, state: string, challenge: string): string {
  return `${GOOGLE.authorize}?${new URLSearchParams({ client_id: clientId, redirect_uri: redirectUri, response_type: "code",
    scope: `openid email ${BUSINESS_SCOPE}`, state, code_challenge: challenge, code_challenge_method: "S256",
    access_type: "offline", prompt: "consent", include_granted_scopes: "false" })}`;
}
export function tokenForm(clientId: string, clientSecret: string, redirectUri: string, code: string, verifier: string): URLSearchParams {
  return new URLSearchParams({ client_id: clientId, client_secret: clientSecret, code, redirect_uri: redirectUri, grant_type: "authorization_code", code_verifier: verifier });
}
export function hasBusinessScope(scope: unknown): boolean {
  return typeof scope === "string" && scope.split(/\s+/).includes(BUSINESS_SCOPE);
}

// Google's account id ("sub") and email from the ID token the token endpoint returned over TLS (OpenID Connect: a token
// received directly from the provider's token endpoint needs no signature check)
// The ID token comes straight from Google's token endpoint over TLS, in answer to this function's own code exchange, so
// its signature is not checked here; its claims still must say it is Google's (iss, either spelling Google uses) and
// for Zella Voice's own client (aud, the client id; a list only when it names that client alone). Anything else is
// refused with a short name, before anything is saved (coordinator hardening of #268).
const GOOGLE_ISSUERS = ["accounts.google.com", "https://accounts.google.com"];
export function googleIdentity(idToken: unknown, clientId: string): { subject: string; email: string | null } | { error: string } {
  const none = { error: "no_google_account" };
  if (typeof idToken !== "string" || idToken.length > 16_000) return none;
  let c: Record<string, unknown>;
  try { c = JSON.parse(new TextDecoder().decode(fromB64url(idToken.split(".")[1] ?? ""))); } catch { return none; }
  if (!c || typeof c !== "object") return none;
  const aud = Array.isArray(c.aud) && c.aud.length === 1 ? c.aud[0] : c.aud;
  if (typeof clientId !== "string" || !clientId || typeof aud !== "string" || aud !== clientId) return { error: "wrong_audience" };
  if (typeof c.iss !== "string" || !GOOGLE_ISSUERS.includes(c.iss)) return { error: "wrong_issuer" };
  if (typeof c.sub !== "string" || !/^[A-Za-z0-9_.-]{1,255}$/.test(c.sub)) return none;
  const email = typeof c.email === "string" && /^[^@\s]{1,200}@[^@\s]{1,118}$/.test(c.email) ? c.email : null;
  return { subject: c.sub, email };
}

// The only Google addresses this function calls (D-90.4): sign-in, revoke, and listing the person's accounts and an
// account's locations. Anything else is refused before a request is made.
// Both lists come in pages (CodeAnt on #268): pageToken is Google's nextPageToken, checked with nextPage first
export function accountsUrl(pageToken?: string): string {
  return `${GOOGLE.accounts}?${new URLSearchParams({ pageSize: "20", ...(pageToken ? { pageToken } : {}) })}`;
}
export function locationsUrl(accountId: string, pageToken?: string): string {
  if (!/^[0-9]{1,30}$/.test(accountId)) throw new Error("bad account id");
  return `${GOOGLE.info}/accounts/${accountId}/locations?${new URLSearchParams({ readMask: "name,title,storefrontAddress,metadata", pageSize: "100", ...(pageToken ? { pageToken } : {}) })}`;
}
// Google's nextPageToken: "none" when there is no next page, "bad" when there is one we won't follow
export function nextPage(body: unknown): { token: string } | "none" | "bad" {
  const t = body && typeof body === "object" ? (body as { nextPageToken?: unknown }).nextPageToken : undefined;
  if (t === undefined || t === null || t === "") return "none";
  // opaque (CodeAnt P2 on #268): any text is followed, sent encoded by URLSearchParams; only control characters or a
  // token over 2048 characters are refused
  return typeof t === "string" && t.length <= 2048 && !/[\u0000-\u001f\u007f]/.test(t) ? { token: t } : "bad";
}
export function allowedGoogleUrl(url: string): boolean {
  let u: URL;
  try { u = new URL(url); } catch { return false; }
  const path = u.origin + u.pathname;
  return path === GOOGLE.token || path === GOOGLE.revoke || path === GOOGLE.accounts
    || /^https:\/\/mybusinessbusinessinformation\.googleapis\.com\/v1\/accounts\/[0-9]{1,30}\/locations$/.test(path);
}

// accounts.list: numeric ids and the signed-in person's role on each (PRIMARY_OWNER, OWNER, MANAGER, SITE_MANAGER)
export type Account = { id: string; role: string };
export function parseAccounts(body: unknown): Account[] {
  const list = body && typeof body === "object" && Array.isArray((body as { accounts?: unknown }).accounts) ? (body as { accounts: unknown[] }).accounts : [];
  const out: Account[] = [];
  for (const a of list) {
    if (out.length >= MAX_ACCOUNTS) break;
    const x = a && typeof a === "object" ? a as Record<string, unknown> : {};
    const m = typeof x.name === "string" ? /^accounts\/([0-9]{1,30})$/.exec(x.name) : null;
    if (!m) continue;
    out.push({ id: m[1], role: typeof x.role === "string" ? x.role.toUpperCase().slice(0, 40) : "" });
  }
  return out;
}

// accounts.locations.list: what the database stores as a choice (sql/zella_google_profile_candidates_save). Google's
// "verified" is Location.metadata.hasVoiceOfMerchant: the profile is verified and this account controls it.
export type Candidate = { account_id: string; location_id: string; title: string; address_line: string | null; google_verified: boolean; google_role: string };
export function parseLocations(accountId: string, role: string, body: unknown): Candidate[] {
  const list = body && typeof body === "object" && Array.isArray((body as { locations?: unknown }).locations) ? (body as { locations: unknown[] }).locations : [];
  const out: Candidate[] = [];
  for (const l of list) {
    if (out.length >= MAX_LOCATIONS) break;
    const x = l && typeof l === "object" ? l as Record<string, unknown> : {};
    const m = typeof x.name === "string" ? /^locations\/([0-9]{1,30})$/.exec(x.name) : null;
    const title = typeof x.title === "string" ? x.title.trim().slice(0, 200) : "";
    if (!m || !title) continue;
    const a = x.storefrontAddress && typeof x.storefrontAddress === "object" ? x.storefrontAddress as Record<string, unknown> : {};
    const parts = [...(Array.isArray(a.addressLines) ? a.addressLines : []), a.locality, a.administrativeArea, a.postalCode]
      .filter((p): p is string => typeof p === "string" && p.trim() !== "").map((p) => p.trim());
    const meta = x.metadata && typeof x.metadata === "object" ? x.metadata as Record<string, unknown> : {};
    out.push({ account_id: accountId, location_id: m[1], title, address_line: parts.length ? parts.join(", ").slice(0, 300) : null,
      google_verified: meta.hasVoiceOfMerchant === true, google_role: role });
  }
  return out;
}

// the database's stable refusal codes (DB-12) as the short names the page translates; anything else is try_again
const DB_ERRORS: Record<string, string> = {
  NOT_ALLOWED: "not_allowed", MFA_REQUIRED: "two_step_required", CANDIDATE_EXPIRED: "choice_expired", PROFILE_NOT_VERIFIED: "profile_not_verified",
  GOOGLE_ROLE_NOT_ALLOWED: "google_role_not_allowed", LOCATION_LINKED_ELSEWHERE: "linked_elsewhere", BUSINESS_NOT_ACTIVE: "business_not_active",
  SCOPE_MISSING: "scope_missing", NOT_CONNECTED: "not_connected", BAD_REQUEST: "bad_request", STALE_SIGN_IN: "link_expired",
};
export function dbError(body: unknown): string {
  const m = body && typeof body === "object" ? (body as { message?: unknown }).message : null;
  return typeof m === "string" && Object.prototype.hasOwnProperty.call(DB_ERRORS, m) ? DB_ERRORS[m] : "try_again";
}
// short, safe names for Google's refusals (never Google's own text)
export function problem(code: unknown): string {
  return typeof code === "string" ? code.replace(/[^a-z_]/gi, "").slice(0, 40) || "failed" : "failed";
}
