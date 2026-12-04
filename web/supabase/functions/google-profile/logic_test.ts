// google-profile's pure logic: the signed state, PKCE, Google's addresses (an allow-list), and reading Google's answers.
// Fake values only (SEC-4); nothing here reaches Google.
import { assert, assertEquals, assertNotEquals } from "jsr:@std/assert@1";
import {
  accountsUrl, allowedGoogleUrl, authorizeUrl, BUSINESS_SCOPE, dbError, googleIdentity, hasBusinessScope, locationsUrl, parseAccounts,
  parseLocations, pkceChallenge, pkceVerifier, signProfileState, STATE_SECONDS, tokenForm, verifyProfileState,
} from "./logic.ts";

const SECRET = "local-link-secret-test-only-0123456789abcdef";
const B = "c0000000-0000-4000-8000-000000000004", U = "a0000000-0000-4000-8000-000000000002", N = "nonce-value-0123456789";
const enc = (o: unknown) => btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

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
  const tok = (c: unknown) => `h.${enc(c)}.s`;
  assertEquals(googleIdentity(tok({ sub: "1234567890", email: "owner@example.com" })), { subject: "1234567890", email: "owner@example.com" });
  assertEquals(googleIdentity(tok({ sub: "1234567890" })), { subject: "1234567890", email: null });
  assertEquals(googleIdentity(tok({ email: "owner@example.com" })), null);
  assertEquals(googleIdentity(tok({ sub: "bad sub with spaces" })), null);
  assertEquals(googleIdentity("not a token"), null);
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
