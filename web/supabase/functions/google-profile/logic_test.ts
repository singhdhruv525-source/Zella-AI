// google-profile's pure logic: the signed state, PKCE, Google's addresses (an allow-list), and reading Google's answers.
// Fake values only (SEC-4); nothing here reaches Google.
import { assert, assertEquals, assertNotEquals } from "jsr:@std/assert@1";
import {
  accountsUrl, allowedGoogleUrl, authorizeUrl, BUSINESS_SCOPE, dbError, googleIdentity, hasBusinessScope, locationsUrl, parseAccounts,
  MAX_STATE_LENGTH, parseLocations, pkceChallenge, pkceVerifier, signProfileState, STATE_SECONDS, tokenForm, verifyProfileState,
} from "./logic.ts";

const SECRET = "local-link-secret-test-only-0123456789abcdef";
const B = "c0000000-0000-4000-8000-000000000004", U = "a0000000-0000-4000-8000-000000000002", N = "nonce-value-0123456789";
const enc = (o: unknown) => btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
// any text, correctly signed as this function signs
async function signed(body: string, secret = SECRET) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body)));
  return `${body}.${btoa(String.fromCharCode(...sig)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}`;
}

Deno.test("state: signed, names the business and person, expires after 5 minutes", async () => {
  const t = await signProfileState(SECRET, { b: B, u: U, n: N }, 1000);
  assertEquals(await verifyProfileState(SECRET, t, 1000), { k: "gprofile", b: B, u: U, n: N, exp: 1000 + STATE_SECONDS });
  assertEquals(STATE_SECONDS, 300);
  assertEquals(await verifyProfileState(SECRET, t, 1000 + STATE_SECONDS + 1), null);
  assertEquals(await verifyProfileState("another-secret-0123456789abcdef0123456789", t, 1000), null);
});
Deno.test("state: an altered body, an extra part or another kind of state is refused", async () => {
  const t = await signProfileState(SECRET, { b: B, u: U, n: N }, 1000);
  const [body, sig] = t.split(".");
  const changed = enc({ ...JSON.parse(atob(body.replace(/-/g, "+").replace(/_/g, "/"))), b: "c0000000-0000-4000-8000-000000000999" });
  assertEquals(await verifyProfileState(SECRET, `${changed}.${sig}`, 1000), null);
  assertEquals(await verifyProfileState(SECRET, `${t}.x`, 1000), null);
  assertEquals(await verifyProfileState(SECRET, "", 1000), null);
  // correctly signed, so only its kind refuses it (CodeAnt nitpick on #268)
  const of = (k?: string) => signed(enc({ k, b: B, u: U, n: N, exp: 2000 }));
  assertEquals((await verifyProfileState(SECRET, await of("gprofile"), 1000))?.b, B);
  for (const k of ["calendar", "gmail", "", undefined]) assertEquals(await verifyProfileState(SECRET, await of(k), 1000), null);
});
Deno.test("PKCE: the verifier comes from the server secret and the value, never stored; S256 challenge", async () => {
  const v = await pkceVerifier(SECRET, N);
  assert(/^[A-Za-z0-9_-]{43,128}$/.test(v));
  assertEquals(v, await pkceVerifier(SECRET, N));
  assertNotEquals(v, await pkceVerifier(SECRET, "another-nonce-0123456789"));
  assertNotEquals(v, await pkceVerifier("another-secret-0123456789abcdef0123456789", N));
  // RFC 7636 appendix B
  assertEquals(await pkceChallenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM");
});
Deno.test("the Google sign-in address: the Business Profile scope, offline, PKCE S256, the state", () => {
  const u = new URL(authorizeUrl("cid", "https://fn.test/google-profile", "STATE", "CHAL"));
  assertEquals(u.origin + u.pathname, "https://accounts.google.com/o/oauth2/v2/auth");
  const q = Object.fromEntries(u.searchParams);
  assertEquals([q.client_id, q.redirect_uri, q.response_type, q.state, q.code_challenge, q.code_challenge_method, q.access_type, q.prompt],
    ["cid", "https://fn.test/google-profile", "code", "STATE", "CHAL", "S256", "offline", "consent"]);
  assertEquals(q.scope, `openid email ${BUSINESS_SCOPE}`);
  assertEquals(BUSINESS_SCOPE, "https://www.googleapis.com/auth/business.manage");
});
Deno.test("the token form carries the verifier", () => {
  const f = Object.fromEntries(tokenForm("cid", "csecret", "https://fn.test/google-profile", "CODE", "VER"));
  assertEquals(f, { client_id: "cid", client_secret: "csecret", code: "CODE", redirect_uri: "https://fn.test/google-profile", grant_type: "authorization_code", code_verifier: "VER" });
});
Deno.test("the granted scope must include the Business Profile scope", () => {
  assert(hasBusinessScope(`openid ${BUSINESS_SCOPE} email`));
  assert(!hasBusinessScope("openid email"));
  assert(!hasBusinessScope(`${BUSINESS_SCOPE}x`));
  assert(!hasBusinessScope(undefined));
});
Deno.test("the Google account id and email from the ID token", () => {
  const tok = (c: object) => `h.${enc({ iss: "https://accounts.google.com", aud: "gp-client", ...c })}.s`;
  assertEquals(googleIdentity(tok({ sub: "1234567890", email: "owner@example.com" }), "gp-client"), { subject: "1234567890", email: "owner@example.com" });
  assertEquals(googleIdentity(tok({ sub: "1234567890" }), "gp-client"), { subject: "1234567890", email: null });
  assertEquals(googleIdentity(tok({ email: "owner@example.com" }), "gp-client"), { error: "no_google_account" });
  assertEquals(googleIdentity(tok({ sub: "bad sub with spaces" }), "gp-client"), { error: "no_google_account" });
  assertEquals(googleIdentity("not a token", "gp-client"), { error: "no_google_account" });
});
// the ID token must be for Zella Voice's own client, from Google (coordinator hardening of #268): its aud is the client
// id and its iss Google's sign-in, either spelling Google uses; anything else is refused with a short name
Deno.test("the ID token must name Zella Voice's client (aud) and Google (iss)", () => {
  const tok = (c: object) => `h.${enc({ sub: "1234567890", ...c })}.s`;
  for (const iss of ["accounts.google.com", "https://accounts.google.com"]) {
    assertEquals(googleIdentity(tok({ iss, aud: "gp-client" }), "gp-client"), { subject: "1234567890", email: null }, iss);
  }
  assertEquals(googleIdentity(tok({ iss: "accounts.google.com", aud: ["gp-client"] }), "gp-client"), { subject: "1234567890", email: null });
  for (const aud of ["other-client", "", undefined, ["gp-client", "other-client"], ["other-client"], 1, "gp-client "]) {
    assertEquals(googleIdentity(tok({ iss: "accounts.google.com", aud }), "gp-client"), { error: "wrong_audience" }, JSON.stringify(aud));
  }
  for (const iss of ["https://evil.example.com", "accounts.google.com.evil", "http://accounts.google.com", "", undefined]) {
    assertEquals(googleIdentity(tok({ iss, aud: "gp-client" }), "gp-client"), { error: "wrong_issuer" }, String(iss));
  }
  // with no client id configured nothing matches
  assertEquals(googleIdentity(tok({ iss: "accounts.google.com", aud: "" }), ""), { error: "wrong_audience" });
});
Deno.test("only Google's sign-in and Business Profile read addresses are allowed (D-90.4)", () => {
  assert(allowedGoogleUrl(accountsUrl()));
  assert(allowedGoogleUrl(locationsUrl("123")));
  assert(allowedGoogleUrl("https://oauth2.googleapis.com/token"));
  assert(allowedGoogleUrl("https://oauth2.googleapis.com/revoke"));
  assert(!allowedGoogleUrl("https://mybusiness.googleapis.com/v4/accounts/1/locations/2/reviews"));
  assert(!allowedGoogleUrl("https://mybusinessbusinessinformation.googleapis.com/v1/locations/2"));
  assert(!allowedGoogleUrl("https://evil.test/oauth2.googleapis.com/token"));
  assertEquals(new URL(locationsUrl("123")).searchParams.get("readMask"), "name,title,storefrontAddress,metadata");
  let threw = false; try { locationsUrl("12a"); } catch { threw = true; } assert(threw);
});
Deno.test("accounts: numeric ids and the person's role, at most 10", () => {
  const body = { accounts: [{ name: "accounts/111", role: "PRIMARY_OWNER" }, { name: "accounts/222", role: "manager" }, { name: "groups/333", role: "OWNER" },
    { name: "accounts/44x", role: "OWNER" }, ...Array.from({ length: 12 }, (_, i) => ({ name: `accounts/9${i}`, role: "OWNER" }))] };
  const a = parseAccounts(body);
  assertEquals(a.slice(0, 2), [{ id: "111", role: "PRIMARY_OWNER" }, { id: "222", role: "MANAGER" }]);
  assertEquals(a.length, 10);
  assertEquals(parseAccounts(null), []);
  assertEquals(parseAccounts({ accounts: "x" }), []);
});
Deno.test("locations: id, title, a one-line address, Google's verification, the account's role", () => {
  const body = { locations: [
    { name: "locations/500", title: " Shop A ", storefrontAddress: { addressLines: ["1 Main St"], locality: "Springfield", administrativeArea: "IL", postalCode: "62701" }, metadata: { hasVoiceOfMerchant: true } },
    { name: "locations/501", title: "Shop B", metadata: { hasVoiceOfMerchant: false } },
    { name: "locations/502", title: "Shop C" },
    { name: "locations/bad", title: "Bad" },
    { name: "locations/503", title: "" },
  ] };
  assertEquals(parseLocations("111", "OWNER", body), [
    { account_id: "111", location_id: "500", title: "Shop A", address_line: "1 Main St, Springfield, IL, 62701", google_verified: true, google_role: "OWNER" },
    { account_id: "111", location_id: "501", title: "Shop B", address_line: null, google_verified: false, google_role: "OWNER" },
    { account_id: "111", location_id: "502", title: "Shop C", address_line: null, google_verified: false, google_role: "OWNER" },
  ]);
  assertEquals(parseLocations("111", "OWNER", { locations: Array.from({ length: 150 }, (_, i) => ({ name: `locations/${i + 1}`, title: "T" })) }).length, 100);
});
Deno.test("database refusals become short names; anything else is try_again", () => {
  assertEquals(dbError({ message: "NOT_ALLOWED" }), "not_allowed");
  assertEquals(dbError({ message: "MFA_REQUIRED" }), "two_step_required");
  assertEquals(dbError({ message: "CANDIDATE_EXPIRED" }), "choice_expired");
  assertEquals(dbError({ message: "PROFILE_NOT_VERIFIED" }), "profile_not_verified");
  assertEquals(dbError({ message: "GOOGLE_ROLE_NOT_ALLOWED" }), "google_role_not_allowed");
  assertEquals(dbError({ message: "LOCATION_LINKED_ELSEWHERE" }), "linked_elsewhere");
  assertEquals(dbError({ message: "BUSINESS_NOT_ACTIVE" }), "business_not_active");
  assertEquals(dbError({ message: "relation \"x\" does not exist" }), "try_again");
  assertEquals(dbError(null), "try_again");
});

Deno.test("state: one over the size limit is refused before its signature is computed, even when correctly signed", async () => {
  // correctly signed, so its size alone refuses it (CodeAnt nitpick on #268). A state is its body, a dot and a 43 letter
  // signature; padded to exactly the limit it is accepted, one byte or one letter more is refused
  const padded = (n: number) => enc({ k: "gprofile", b: B, u: U, n: N, exp: 2000, pad: "x".repeat(n) });
  let pad = 0; while (padded(pad).length < MAX_STATE_LENGTH - 44) pad++;
  const most = await signed(padded(pad)), over = await signed(padded(pad + 1)), letter = await signed(`${padded(pad)}A`);
  assertEquals([most.length, letter.length], [MAX_STATE_LENGTH, MAX_STATE_LENGTH + 1]);
  assert(over.length > MAX_STATE_LENGTH);
  const real = crypto.subtle.sign; let signs = 0;
  crypto.subtle.sign = ((...a: Parameters<typeof real>) => { signs++; return real.apply(crypto.subtle, a); }) as typeof real;
  try {
    assertEquals(await verifyProfileState(SECRET, letter, 1000), null);
    assertEquals(await verifyProfileState(SECRET, over, 1000), null);
    assertEquals(signs, 0);
    assertEquals((await verifyProfileState(SECRET, most, 1000))?.b, B);
    assertEquals(signs, 1);
  } finally { crypto.subtle.sign = real; }
  // an ordinary state is well under the limit
  assert((await signProfileState(SECRET, { b: B, u: U, n: "n".repeat(64) }, 1e10)).length <= MAX_STATE_LENGTH);
});
