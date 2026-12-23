// google-profile with Auth, the database and Google mocked: nothing reaches a real provider. Fake keys only (SEC-4).
import { assert, assertEquals } from "jsr:@std/assert@1";
import { handle } from "./index.ts";
import { allowedGoogleUrl, MAX_PAGES, nonceHash, pkceChallenge, pkceVerifier, signProfileState } from "./logic.ts";

const SECRET = "local-link-secret-test-only-0123456789abcdef";
for (const [k, v] of Object.entries({ SUPABASE_URL: "http://db.test", ZELLA_SERVER_SECRET_KEY: "server-key", SUPABASE_ANON_KEY: "anon-key",
  ZELLA_APP_URL: "https://app.test", ZELLA_LINK_SECRET: SECRET, GOOGLE_PROFILE_CLIENT_ID: "gp-client", GOOGLE_PROFILE_CLIENT_SECRET: "gp-secret" })) Deno.env.set(k, v);
const B = "c0000000-0000-4000-8000-000000000004", U = "a0000000-0000-4000-8000-000000000002", OTHER = "a0000000-0000-4000-8000-000000000009";
const CAND = "d0000000-0000-4000-8000-000000000001";
const N = "nonce-value-0123456789abcd";
type Call = { url: string; method: string; headers: Record<string, string>; body: string };
const realFetch = globalThis.fetch;
const j = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s });
const idToken = (c: unknown) => `h.${btoa(JSON.stringify(c)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")}.s`;
const TOKEN = { access_token: "test-access-token", refresh_token: "test-refresh-token", scope: "openid email https://www.googleapis.com/auth/business.manage",
  id_token: idToken({ iss: "https://accounts.google.com", aud: "gp-client", sub: "1234567890", email: "owner@example.com" }) };
const LIST = [{ id: CAND, title: "Shop A", address_line: "1 Main St", can_link: true, reason: null }];

function mock(route: (c: Call) => Response | null, fn: (calls: Call[]) => Promise<void>, limiter: (c: Call) => Response = () => j(true)) {
  return async () => {
    const calls: Call[] = [];
    globalThis.fetch = (async (url: string | URL, init: RequestInit = {}) => {
      const c = { url: String(url), method: init.method ?? "GET", headers: (init.headers ?? {}) as Record<string, string>, body: String(init.body ?? "") };
      if (c.url.endsWith("/rpc/zella_rate_limit")) return limiter(c);
      calls.push(c);
      return route(c) ?? base(c);
    }) as typeof fetch;
    try { await fn(calls); } finally { globalThis.fetch = realFetch; }
  };
}
function base(c: Call): Response {
  if (c.url.endsWith("/auth/v1/user")) return j({ id: U });
  if (c.url.endsWith("/rpc/zella_google_profile_connect_check")) return j("ok");
  if (c.url.endsWith("/rpc/zella_mfa_satisfied")) return j(true);
  if (c.url.endsWith("/rpc/zella_oauth_state_issue") || c.url.endsWith("/rpc/zella_oauth_state_consume")) return j(true);
  if (c.url.endsWith("/rpc/zella_google_profile_connection_save")) return j({ connection_id: "e0000000-0000-4000-8000-000000000001" });
  if (c.url.endsWith("/rpc/zella_google_profile_candidates_save") || c.url.endsWith("/rpc/zella_google_profile_candidates")) return j(LIST);
  if (c.url.endsWith("/rpc/zella_google_profile_link")) return j({ linked: true, location_title: "Shop A", not_posted: 0 });
  if (c.url.endsWith("/rpc/zella_google_profile_disconnect")) return j({ disconnected: true, token: "test-refresh-token" });
  if (c.url.endsWith("/rpc/zella_google_profile_status")) return j({ status: "connected", can_connect: true });
  if (c.url.endsWith("/rpc/zella_google_profile_revoke_result")) return j("recorded");
  if (c.url === "https://oauth2.googleapis.com/token") return j(TOKEN);
  if (c.url === "https://oauth2.googleapis.com/revoke") return j({});
  if (c.url.startsWith("https://mybusinessaccountmanagement.googleapis.com/v1/accounts")) return j({ accounts: [{ name: "accounts/111", role: "OWNER" }] });
  if (c.url.startsWith("https://mybusinessbusinessinformation.googleapis.com/v1/accounts/111/locations")) {
    return j({ locations: [{ name: "locations/500", title: "Shop A", storefrontAddress: { addressLines: ["1 Main St"] }, metadata: { hasVoiceOfMerchant: true } }] });
  }
  return j({}, 500);
}
const post = (body: unknown, auth = "Bearer user-jwt") => handle(new Request("http://fn/google-profile", { method: "POST", body: JSON.stringify(body),
  headers: { "content-type": "application/json", authorization: auth, origin: "https://app.test" } }));
const rpcName = (c: Call) => c.url.replace("http://db.test/rest/v1/rpc/", "");
const state = (u = U, b = B, n = N) => signProfileState(SECRET, { b, u, n });

// ---------------------------------------------------------------- start
Deno.test("start: a sign-in is required", mock(() => null, async (calls) => {
  const r = await post({ action: "start", business_id: B }, "");
  assertEquals([r.status, (await r.json()).error], [401, "sign_in_required"]);
  assertEquals(calls.length, 0);
}));
Deno.test("start: the database is asked as the person (their own token), and a no stops before any state", mock(
  (c) => c.url.endsWith("connect_check") ? j("not_allowed") : null, async (calls) => {
    const r = await post({ action: "start", business_id: B, user_id: OTHER });
    assertEquals([r.status, (await r.json()).error], [403, "not_allowed"]);
    const ask = calls.find((c) => c.url.endsWith("connect_check"))!;
    assertEquals([ask.headers.Authorization, ask.headers.apikey, JSON.parse(ask.body)], ["Bearer user-jwt", "anon-key", { p_business_id: B }]);
    assert(!calls.some((c) => c.url.endsWith("state_issue")));
  }));
Deno.test("start: a state for this person and business, then Google's address with PKCE", mock(() => null, async (calls) => {
  const r = await post({ action: "start", business_id: B });
  const body = await r.json();
  assertEquals([r.status, body.ok], [200, true]);
  const issue = calls.find((c) => c.url.endsWith("state_issue"))!;
  const p = JSON.parse(issue.body);
  assertEquals([issue.headers.Authorization, p.p_user_id, p.p_business_id, p.p_provider, p.p_seconds], ["Bearer server-key", U, B, "google_profile", 300]);
  const q = new URL(body.url).searchParams;
  assertEquals([q.get("client_id"), q.get("code_challenge_method"), q.get("redirect_uri")], ["gp-client", "S256", "http://db.test/functions/v1/google-profile"]);
  // the stored hash is of the value in the signed state; the challenge is of the verifier derived from it
  const s = JSON.parse(atob(q.get("state")!.split(".")[0].replace(/-/g, "+").replace(/_/g, "/")));
  assertEquals(p.p_nonce_hash, await nonceHash(s.n));
  assertEquals(q.get("code_challenge"), await pkceChallenge(await pkceVerifier(SECRET, s.n)));
  assertEquals([s.b, s.u, s.k], [B, U, "gprofile"]);
}));
Deno.test("start: the signed state never outlives the database's sign-in state, across a second boundary", async () => {
  // the database's state expires 300 seconds after it is issued, by the clock when it is issued; the signed state's exp
  // must come from a time taken before that, never from a later clock reading rounded down (CodeAnt on #268). Here the
  // clock reads x.999 when the state is issued and has passed x+1 when the answer comes back
  const realNow = Date.now; let clock = 1_700_000_000_999, dbExpiry = 0;
  Date.now = () => clock;
  try {
    await mock((c) => {
      if (!c.url.endsWith("/rpc/zella_oauth_state_issue")) return null;
      dbExpiry = clock / 1000 + JSON.parse(c.body).p_seconds; clock += 3; return j(true);
    }, async () => {
      const body = await (await post({ action: "start", business_id: B })).json();
      const s = JSON.parse(atob(new URL(body.url).searchParams.get("state")!.split(".")[0].replace(/-/g, "+").replace(/_/g, "/")));
      assert(dbExpiry > 0, "the state was issued");
      assert(s.exp <= dbExpiry, `signed exp ${s.exp} is after the database's expiry ${dbExpiry}`);
      assertEquals(s.exp, 1_700_000_000 + 300);
    })();
  } finally { Date.now = realNow; }
});
Deno.test("start: without the Google client set up, nothing starts", mock(() => null, async (calls) => {
  Deno.env.delete("GOOGLE_PROFILE_CLIENT_SECRET");
  try {
    const r = await post({ action: "start", business_id: B });
    assertEquals([r.status, (await r.json()).error], [503, "provider_not_configured"]);
    assert(!calls.some((c) => c.url.endsWith("state_issue")));
  } finally { Deno.env.set("GOOGLE_PROFILE_CLIENT_SECRET", "gp-secret"); }
}));
Deno.test("start: a bad business id is refused before anything", mock(() => null, async (calls) => {
  const r = await post({ action: "start", business_id: "x" });
  assertEquals(r.status, 400); assertEquals(calls.length, 0);
}));
Deno.test("rate limited: 429, nothing else asked", mock(() => null, async (calls) => {
  const r = await post({ action: "start", business_id: B });
  assertEquals(r.status, 429);
  assert(!calls.some((c) => c.url.includes("/rpc/zella_google_profile")));
}, () => j(false)));
Deno.test("a body over the size limit is refused", mock(() => null, async () => {
  const r = await post({ action: "start", business_id: B, pad: "x".repeat(10_000) });
  assertEquals(r.status, 413);
}));

// ---------------------------------------------------------------- Google sends the person back
const back = (q: string) => handle(new Request(`http://fn/google-profile?${q}`));
Deno.test("back from Google: the code goes on to the app in the fragment, never exchanged here", mock(() => null, async (calls) => {
  const t = await state();
  const r = await back(new URLSearchParams({ code: "CODE", state: t }).toString());
  assertEquals(r.status, 302);
  const to = new URL(r.headers.get("location")!);
  assertEquals(to.origin + to.pathname, "https://app.test/app/reviews");
  const f = new URLSearchParams(to.hash.slice(1));
  assertEquals([f.get("google_code"), f.get("google_state")], ["CODE", t]);
  assertEquals(calls.length, 0);
}));
Deno.test("back from Google: a bad state or a cancel goes back with a short reason", mock(() => null, async () => {
  let r = await back("code=CODE&state=forged.x");
  assertEquals(new URL(r.headers.get("location")!).search, "?google=error&reason=link_expired");
  r = await back(new URLSearchParams({ error: "access_denied", state: await state() }).toString());
  assertEquals(new URL(r.headers.get("location")!).search, "?google=cancelled&reason=access_denied");
}));

// ---------------------------------------------------------------- finish
Deno.test("finish: only the person who started can finish", mock(() => null, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state(OTHER) });
  assertEquals([r.status, (await r.json()).error], [403, "not_your_sign_in"]);
  assert(!calls.some((c) => c.url.endsWith("state_consume")));
}));
Deno.test("finish: asked again as the person (role or two-step sign-in may have changed) before the state is used", mock(
  (c) => c.url.endsWith("connect_check") ? j("not_allowed") : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [403, "not_allowed"]);
    assert(!calls.some((c) => c.url.endsWith("state_consume") || c.url.includes("googleapis")));
  }));
Deno.test("finish: a used or expired state is refused before Google is asked", mock((c) => c.url.endsWith("state_consume") ? j(false) : null, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  assertEquals([r.status, (await r.json()).error], [400, "link_expired"]);
  assert(!calls.some((c) => c.url.includes("googleapis")));
  const used = JSON.parse(calls.find((c) => c.url.endsWith("state_consume"))!.body);
  assertEquals([used.p_user_id, used.p_business_id, used.p_provider, used.p_nonce_hash], [U, B, "google_profile", await nonceHash(N)]);
}));
Deno.test("finish: the whole sign-in, with the person's own token listing their profiles", mock(() => null, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  const body = await r.json();
  assertEquals([r.status, body.ok, body.candidates], [200, true, LIST]);
  const tok = calls.find((c) => c.url === "https://oauth2.googleapis.com/token")!;
  const form = Object.fromEntries(new URLSearchParams(tok.body));
  assertEquals([form.code, form.code_verifier, form.client_secret], ["CODE", await pkceVerifier(SECRET, N), "gp-secret"]);
  const saved = JSON.parse(calls.find((c) => c.url.endsWith("connection_save"))!.body);
  assertEquals(saved, { p_user_id: U, p_business_id: B, p_google_subject: "1234567890", p_google_email: "owner@example.com",
    p_scopes: TOKEN.scope, p_refresh_token: "test-refresh-token", p_nonce_hash: await nonceHash(N) });
  const google = calls.filter((c) => c.url.includes("mybusiness"));
  assertEquals(google.map((c) => c.headers.Authorization), ["Bearer test-access-token", "Bearer test-access-token"]);
  const items = JSON.parse(calls.find((c) => c.url.endsWith("candidates_save"))!.body);
  // the list goes with the Google account that fetched it, so a late list from an earlier sign-in is refused (PR #267)
  assertEquals(items, { p_user_id: U, p_business_id: B, p_items: [{ account_id: "111", location_id: "500", title: "Shop A", address_line: "1 Main St",
    google_verified: true, google_role: "OWNER" }], p_google_subject: "1234567890" });
  // every outside call is the database or an allowed Google address, and no token comes back
  assert(calls.every((c) => c.url.startsWith("http://db.test/") || allowedGoogleUrl(c.url)));
  assert(!JSON.stringify(body).includes("test-"));
}));
Deno.test("finish: without the Business Profile scope nothing is saved", mock(
  (c) => c.url === "https://oauth2.googleapis.com/token" ? j({ ...TOKEN, scope: "openid email" }) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [400, "scope_missing"]);
    assert(!calls.some((c) => c.url.endsWith("connection_save")));
  }));
// an ID token for another client, or not from Google, is refused before anything is saved (coordinator hardening of #268)
// the claims are typed loosely and laid over the good ones with Object.assign, so the override type checks on every
// Deno this repository runs (2.5.6 refused a spread that always overwrites a literal key, TS2783)
const BAD_ID: [Record<string, unknown>, string][] = [[{ aud: "other-client" }, "wrong_audience"], [{ iss: "https://evil.example.com" }, "wrong_issuer"]];
for (const [claims, error] of BAD_ID) {
  Deno.test(`finish: an ID token with ${error.replace("_", " ")} is refused, nothing saved`, mock(
    (c) => c.url === "https://oauth2.googleapis.com/token"
      ? j({ ...TOKEN, id_token: idToken(Object.assign({ iss: "https://accounts.google.com", aud: "gp-client", sub: "1234567890" }, claims)) }) : null, async (calls) => {
      const r = await post({ action: "finish", code: "CODE", state: await state() });
      assertEquals([r.status, (await r.json()).error], [400, error]);
      assert(!calls.some((c) => c.url.endsWith("connection_save")));
    }));
}
Deno.test("finish: no refresh token, nothing saved", mock(
  (c) => c.url === "https://oauth2.googleapis.com/token" ? j({ ...TOKEN, refresh_token: undefined }) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [400, "no_refresh_token"]);
    assert(!calls.some((c) => c.url.endsWith("connection_save")));
  }));
// CodeAnt nitpick on #268: an answer without the access token isn't "no lasting access"; the link is used up either way
for (const refresh_token of [TOKEN.refresh_token, undefined]) {
  Deno.test(`finish: no access token (${refresh_token ? "with" : "without"} a refresh token) is Google's unusable answer: start again, nothing saved`, mock(
    (c) => c.url === "https://oauth2.googleapis.com/token" ? j({ ...TOKEN, access_token: undefined, refresh_token }) : null, async (calls) => {
      const r = await post({ action: "finish", code: "CODE", state: await state() });
      const body = await r.json();
      assertEquals([r.status, body.error, body.start_again], [502, "provider_unavailable", true]);
      assert(!calls.some((c) => c.url.endsWith("connection_save")));
    }));
}
Deno.test("finish: Google's sign-in refusal comes back as a short name, never Google's text", mock(
  (c) => c.url === "https://oauth2.googleapis.com/token" ? j({ error: "invalid_grant", error_description: "Bad Request <secret detail>" }, 400) : null, async () => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    const t = await r.text();
    assertEquals([r.status, JSON.parse(t).error], [400, "invalid_grant"]);
    assert(!t.includes("secret detail"));
  }));
Deno.test("finish: Google unreachable at the token step", mock(
  (c) => { if (c.url === "https://oauth2.googleapis.com/token") throw new TypeError("network"); return null; }, async () => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [502, "provider_unavailable"]);
  }));
// CodeAnt on #268 (1d98728a): the state is used up before the token exchange, so Google's own outage (a 5xx) is not a
// bad request: 502, provider_unavailable, and the page is told to start the sign-in again (this link can't be retried)
for (const status of [500, 502, 503]) {
  Deno.test(`finish: Google's token step answering ${status} is an outage (502), never a bad request, and says start again`, mock(
    (c) => c.url === "https://oauth2.googleapis.com/token" ? j({ error: "backend_error" }, status) : null, async (calls) => {
      const r = await post({ action: "finish", code: "CODE", state: await state() });
      const body = await r.json();
      assertEquals([r.status, body.ok, body.error, body.start_again], [502, false, "provider_unavailable", true]);
      assert(!calls.some((c) => c.url.endsWith("connection_save")));
    }));
}
Deno.test("finish: Google unreachable at the token step also says start again (the link is used up)", mock(
  (c) => { if (c.url === "https://oauth2.googleapis.com/token") throw new TypeError("network"); return null; }, async () => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals((await r.json()).start_again, true);
  }));
// CodeAnt nitpick on #268 (1d98728a): without the Google client set up, the state is never used up, so the owner's
// link still works once it is set up
Deno.test("finish: without the Google client set up, the state is not used up", mock(() => null, async (calls) => {
  Deno.env.delete("GOOGLE_PROFILE_CLIENT_SECRET");
  try {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [503, "provider_not_configured"]);
    assert(!calls.some((c) => c.url.endsWith("state_consume")));
  } finally { Deno.env.set("GOOGLE_PROFILE_CLIENT_SECRET", "gp-secret"); }
}));
Deno.test("finish: signed in but Google's list failed: says the sign-in was saved and the list was not", mock(
  (c) => c.url.includes("mybusinessaccountmanagement") ? j({}, 503) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    const body = await r.json();
    assertEquals([r.status, body.error, body.saved], [502, "google_list_unavailable", true]);
    assert(!calls.some((c) => c.url.endsWith("candidates_save")));
  }));
// CodeAnt on #268 (677514a1): a success answer from Google that isn't a JSON object (cut off, an HTML page, an array, a
// bare value) is a failed list, never an empty one: the list is not saved (it would wipe the saved candidates)
for (const [label, where, bad] of [
  ["the accounts page is not JSON", "mybusinessaccountmanagement", () => new Response("<html>oops</html>", { status: 200 })],
  ["the accounts page is cut off", "mybusinessaccountmanagement", () => new Response('{"accounts": [', { status: 200 })],
  ["the accounts page is an array", "mybusinessaccountmanagement", () => j([])],
  ["a locations page is not JSON", "mybusinessbusinessinformation", () => new Response("", { status: 200 })],
  ["a locations page is a bare value", "mybusinessbusinessinformation", () => j(null)],
] as const) {
  Deno.test(`finish: ${label}: says the sign-in was saved and the list was not, and saves no list`, mock(
    (c) => c.url.includes(where) ? bad() : null, async (calls) => {
      const r = await post({ action: "finish", code: "CODE", state: await state() });
      const body = await r.json();
      assertEquals([r.status, body.error, body.saved], [502, "google_list_unavailable", true]);
      assert(!calls.some((c) => c.url.endsWith("candidates_save")));
    }));
}
// CodeAnt on #271: the connection is saved before the list; when only the list's save fails, the answer says the
// sign in was saved, so the page never says "nothing was changed"
Deno.test("finish: signed in but the list couldn't be saved: says the sign-in was saved", mock(
  (c) => c.url.endsWith("candidates_save") ? j({ message: "boom" }, 500) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    const body = await r.json();
    assertEquals([body.ok, body.saved], [false, true]);
    assert(calls.some((c) => c.url.endsWith("connection_save")));
  }));
// CodeAnt nitpick on #268: a disconnect while the list was being read leaves no connection (the list's save answers
// NOT_CONNECTED), so the answer never says the sign-in was saved
Deno.test("finish: disconnected while the list was read: never says the sign-in was saved", mock(
  (c) => c.url.endsWith("candidates_save") ? j({ message: "NOT_CONNECTED" }, 400) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    const body = await r.json();
    assertEquals([r.status, body.ok, body.error, body.saved], [400, false, "not_connected", false]);
    assert(calls.some((c) => c.url.endsWith("connection_save")));
  }));
// CodeAnt nitpick on #268 (index.ts:235): a disconnect while Google's list was read, and then the list failed: the
// connection is asked for again, so the answer never says the sign-in was saved when it no longer is
Deno.test("finish: disconnected while a failed list was read: never says the sign-in was saved", mock(
  (c) => c.url.includes("mybusinessaccountmanagement") ? j({}, 503) : c.url.endsWith("/rpc/zella_google_profile_status") ? j({ status: "disconnected" }) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    const body = await r.json();
    assertEquals([r.status, body.ok, body.error, body.saved], [400, false, "not_connected", false]);
    const ask = calls.find((c) => c.url.endsWith("/rpc/zella_google_profile_status"))!;
    assertEquals([ask.headers.Authorization, JSON.parse(ask.body)], ["Bearer user-jwt", { p_business_id: B }]);
  }));

Deno.test("finish: no profiles on that Google account is an empty list, not an error", mock(
  (c) => c.url.includes("mybusinessaccountmanagement") ? j({}) : c.url.endsWith("candidates_save") ? j([]) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).candidates], [200, []]);
    assertEquals(JSON.parse(calls.find((c) => c.url.endsWith("candidates_save"))!.body).p_items, []);
  }));
// CodeAnt P2 on #268: Google's account and location lists come in pages; every page is read, up to 10 accounts and 100
// locations, and the answer says whether the choices are complete
const ACC = "https://mybusinessaccountmanagement.googleapis.com/v1/accounts", LOC = "https://mybusinessbusinessinformation.googleapis.com/v1/accounts/";
const loc = (id: number) => ({ name: `locations/${id}`, title: `Shop ${id}`, metadata: { hasVoiceOfMerchant: true } });
Deno.test("finish: every page of accounts and locations is read", mock((c) => {
  const u = new URL(c.url), page = u.searchParams.get("pageToken");
  if (c.url.startsWith(ACC)) return page === "acc-2" ? j({ accounts: [{ name: "accounts/222", role: "OWNER" }] }) : j({ accounts: [{ name: "accounts/111", role: "OWNER" }], nextPageToken: "acc-2" });
  if (c.url.startsWith(LOC + "111/")) return page === "loc-2" ? j({ locations: [loc(502)] }) : j({ locations: [loc(501)], nextPageToken: "loc-2" });
  if (c.url.startsWith(LOC + "222/")) return j({ locations: [loc(601)] });
  return null;
}, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  const body = await r.json();
  assertEquals([r.status, body.ok, body.complete], [200, true, true]);
  const items = JSON.parse(calls.find((c) => c.url.endsWith("candidates_save"))!.body).p_items;
  assertEquals(items.map((i: { account_id: string; location_id: string }) => `${i.account_id}/${i.location_id}`), ["111/501", "111/502", "222/601"]);
  assert(calls.filter((c) => c.url.includes("googleapis.com/v1")).every((c) => allowedGoogleUrl(c.url)));
}));
Deno.test("finish: past 100 locations the list stops, and the answer says it is not complete", mock((c) => {
  const u = new URL(c.url), page = Number(u.searchParams.get("pageToken") ?? "0");
  if (c.url.startsWith(ACC)) return j({ accounts: [{ name: "accounts/111", role: "OWNER" }] });
  if (c.url.startsWith(LOC + "111/")) return j({ locations: Array.from({ length: 60 }, (_, i) => loc(1000 + page * 60 + i)), nextPageToken: String(page + 1) });
  return null;
}, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  const body = await r.json();
  assertEquals([r.status, body.complete], [200, false]);
  assertEquals(JSON.parse(calls.find((c) => c.url.endsWith("candidates_save"))!.body).p_items.length, 100);
  assertEquals(calls.filter((c) => c.url.startsWith(LOC)).length, 2);
}));
Deno.test("finish: more than 10 accounts on one page: the first 10 are read, and the answer says it is not complete", mock((c) => {
  if (c.url.startsWith(ACC)) return j({ accounts: Array.from({ length: 15 }, (_, i) => ({ name: `accounts/${300 + i}`, role: "OWNER" })) });
  if (c.url.startsWith(LOC)) return j({ locations: [] });
  return null;
}, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  assertEquals((await r.json()).complete, false);
  assertEquals(calls.filter((c) => c.url.startsWith(LOC)).length, 10);
}));
// CodeAnt P2 on #268 (6 Dec 12:12): Google's page tokens are opaque, so any token is followed, sent encoded; a token
// with control characters or too long is not, and the list says it is not complete
Deno.test("finish: an opaque page token is followed, sent encoded, never changing the address", mock((c) => {
  const page = new URL(c.url).searchParams.get("pageToken");
  if (c.url.startsWith(ACC)) return page === "../../x?y/z+=" ? j({ accounts: [{ name: "accounts/222", role: "OWNER" }] }) : j({ accounts: [{ name: "accounts/111", role: "OWNER" }], nextPageToken: "../../x?y/z+=" });
  if (c.url.startsWith(LOC)) return j({ locations: [] });
  return null;
}, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  assertEquals((await r.json()).complete, true);
  const acc = calls.filter((c) => c.url.startsWith(ACC));
  assertEquals(acc.length, 2);
  assert(acc.every((c) => allowedGoogleUrl(c.url) && new URL(c.url).pathname === "/v1/accounts"));
  assertEquals(calls.filter((c) => c.url.startsWith(LOC)).length, 2);
}));
Deno.test("finish: a page token with a control character is never followed, and the list says it is not complete", mock((c) => {
  if (c.url.startsWith(ACC)) return j({ accounts: [{ name: "accounts/111", role: "OWNER" }], nextPageToken: "abc\ndef" });
  if (c.url.startsWith(LOC)) return j({ locations: [] });
  return null;
}, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  assertEquals((await r.json()).complete, false);
  assertEquals(calls.filter((c) => c.url.startsWith(ACC)).length, 1);
}));
// pages with a next token but nothing usable never make the function call Google without end: at most MAX_PAGES list
// requests per sign-in, and a token Google already sent stops that list; either way the list says it is not complete
Deno.test("finish: empty pages with new tokens stop at the page limit, and the list says it is not complete", mock((c) => {
  const page = Number(new URL(c.url).searchParams.get("pageToken") ?? "0");
  if (c.url.startsWith(ACC)) return j({ accounts: [], nextPageToken: `p${page + 1}`.slice(1) });
  return null;
}, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  assertEquals((await r.json()).complete, false);
  assertEquals(calls.filter((c) => c.url.includes("googleapis.com/v1")).length, MAX_PAGES);
}));
Deno.test("finish: a page token Google sent before stops that list, and the list says it is not complete", mock((c) => {
  const page = new URL(c.url).searchParams.get("pageToken");
  if (c.url.startsWith(ACC)) return j({ accounts: page ? [] : [{ name: "accounts/111", role: "OWNER" }], nextPageToken: "same" });
  if (c.url.startsWith(LOC)) return j({ locations: [], nextPageToken: "again" });
  return null;
}, async (calls) => {
  const r = await post({ action: "finish", code: "CODE", state: await state() });
  assertEquals((await r.json()).complete, false);
  assertEquals(calls.filter((c) => c.url.startsWith(ACC)).length, 2);
  assertEquals(calls.filter((c) => c.url.startsWith(LOC)).length, 2);
}));
// CodeAnt P1 on #267: the save names the sign-in it is for, so one still finishing when the owner disconnected is refused
Deno.test("finish: a sign-in a disconnect replaced is refused as an expired sign in", mock(
  (c) => c.url.endsWith("connection_save") ? j({ code: "P0001", message: "STALE_SIGN_IN" }, 400) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [400, "link_expired"]);
    assert(!calls.some((c) => c.url.includes("mybusiness")));
  }));
// CodeAnt P2 on #268 (both rounds): the database says why (zella_google_profile_connect_check, asked as the person), so
// the two-step sign-in is named only to the owner of an active business; other refusals keep their own answer
Deno.test("start: an owner without the two-step sign-in they set up is told to use it", mock(
  (c) => c.url.endsWith("connect_check") ? j("two_step_required") : null, async (calls) => {
    const r = await post({ action: "start", business_id: B });
    assertEquals([r.status, (await r.json()).error], [403, "two_step_required"]);
    assertEquals(calls.find((c) => rpcName(c) === "zella_google_profile_connect_check")!.headers.Authorization, "Bearer user-jwt");
    assert(!calls.some((c) => c.url.endsWith("state_issue") || rpcName(c) === "zella_mfa_satisfied"));
  }));
Deno.test("finish: the same before the state is used", mock(
  (c) => c.url.endsWith("connect_check") ? j("two_step_required") : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [403, "two_step_required"]);
    assert(!calls.some((c) => c.url.endsWith("state_consume") || c.url.includes("googleapis")));
  }));
Deno.test("start: someone who isn't the owner is not_allowed, never told about the two-step sign-in", mock(
  (c) => c.url.endsWith("connect_check") ? j("not_allowed") : null, async () => {
    const r = await post({ action: "start", business_id: B });
    assertEquals([r.status, (await r.json()).error], [403, "not_allowed"]);
  }));
Deno.test("start: a paused or closed business says so", mock(
  (c) => c.url.endsWith("connect_check") ? j("business_not_active") : null, async (calls) => {
    const r = await post({ action: "start", business_id: B });
    assertEquals([r.status, (await r.json()).error], [403, "business_not_active"]);
    assert(!calls.some((c) => c.url.endsWith("state_issue")));
  }));
Deno.test("start: an unknown answer is refused (fails closed); an unanswered check is try_again", mock(
  (c) => c.url.endsWith("connect_check") ? j("maybe") : null, async () => {
    const r = await post({ action: "start", business_id: B });
    assertEquals([r.status, (await r.json()).error], [403, "not_allowed"]);
  }));
Deno.test("start: the check unanswered is try_again, never not_allowed", mock(
  (c) => c.url.endsWith("connect_check") ? j({ message: "boom" }, 500) : null, async () => {
    const r = await post({ action: "start", business_id: B });
    assertEquals([r.status, (await r.json()).error], [502, "try_again"]);
  }));
Deno.test("finish: the database refusing the save stops there", mock(
  (c) => c.url.endsWith("connection_save") ? j({ code: "P0001", message: "NOT_ALLOWED" }, 400) : null, async (calls) => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [403, "not_allowed"]);
    assert(!calls.some((c) => c.url.includes("mybusiness")));
  }));

// ---------------------------------------------------------------- candidates and link (as the person)
Deno.test("candidates: read as the person", mock(() => null, async (calls) => {
  const r = await post({ action: "candidates", business_id: B });
  assertEquals([r.status, (await r.json()).candidates], [200, LIST]);
  const c = calls.find((x) => x.url.endsWith("/rpc/zella_google_profile_candidates"))!;
  assertEquals([c.headers.Authorization, JSON.parse(c.body)], ["Bearer user-jwt", { p_business_id: B }]);
}));
Deno.test("link: as the person; the database decides", mock(() => null, async (calls) => {
  const r = await post({ action: "link", candidate_id: CAND });
  assertEquals([r.status, await r.json()], [200, { ok: true, location_title: "Shop A", not_posted: 0 }]);
  const c = calls.find((x) => x.url.endsWith("zella_google_profile_link"))!;
  assertEquals([c.headers.Authorization, JSON.parse(c.body)], ["Bearer user-jwt", { p_candidate_id: CAND }]);
}));
Deno.test("link: refusals come back as short names", mock(
  (c) => c.url.endsWith("zella_google_profile_link") ? j({ code: "P0001", message: "PROFILE_NOT_VERIFIED" }, 400) : null, async () => {
    const r = await post({ action: "link", candidate_id: CAND });
    assertEquals([r.status, (await r.json()).error], [400, "profile_not_verified"]);
  }));
Deno.test("link: a location linked to another business", mock(
  (c) => c.url.endsWith("zella_google_profile_link") ? j({ linked: false, code: "LOCATION_LINKED_ELSEWHERE" }) : null, async () => {
    const r = await post({ action: "link", candidate_id: CAND });
    assertEquals([r.status, (await r.json()).error], [409, "linked_elsewhere"]);
  }));

// ---------------------------------------------------------------- disconnect
Deno.test("disconnect: the person from the sign-in, the token revoked at Google, the answer recorded", mock(() => null, async (calls) => {
  const r = await post({ action: "disconnect", business_id: B, user_id: OTHER });
  const body = await r.json();
  assertEquals([r.status, body], [200, { ok: true, revoked: true }]);
  const mfa = calls.find((c) => rpcName(c) === "zella_mfa_satisfied")!, off = calls.find((c) => rpcName(c) === "zella_google_profile_disconnect")!;
  assertEquals(mfa.headers.Authorization, "Bearer user-jwt");   // the two-step sign-in is asked as the person (D-90.1)
  assert(calls.indexOf(mfa) < calls.indexOf(off));
  assertEquals([off.headers.Authorization, JSON.parse(off.body)], ["Bearer server-key", { p_user_id: U, p_business_id: B }]);
  const rev = calls.find((c) => c.url === "https://oauth2.googleapis.com/revoke")!;
  assertEquals([rev.method, Object.fromEntries(new URLSearchParams(rev.body))], ["POST", { token: "test-refresh-token" }]);
  assertEquals(JSON.parse(calls.find((c) => c.url.endsWith("revoke_result"))!.body), { p_business_id: B, p_ok: true });
}));
Deno.test("disconnect: Google not confirming is recorded, and said truthfully", mock(
  (c) => c.url === "https://oauth2.googleapis.com/revoke" ? j({ error: "invalid_token" }, 400) : null, async (calls) => {
    const r = await post({ action: "disconnect", business_id: B });
    assertEquals([r.status, await r.json()], [200, { ok: true, revoked: false }]);
    assertEquals(JSON.parse(calls.find((c) => c.url.endsWith("revoke_result"))!.body).p_ok, false);
  }));
// CodeAnt P2 on #268: Google didn't confirm and the database couldn't record it: tried once more, then said so (the
// token is already gone, so a later disconnect can't record it)
Deno.test("disconnect: a failed revoke that can't be recorded is tried again, then said", mock(
  (c) => c.url === "https://oauth2.googleapis.com/revoke" ? j({}, 400) : c.url.endsWith("revoke_result") ? j({ message: "boom" }, 500) : null, async (calls) => {
    const r = await post({ action: "disconnect", business_id: B });
    assertEquals([r.status, await r.json()], [200, { ok: true, revoked: false, recorded: false }]);
    assertEquals(calls.filter((c) => c.url.endsWith("revoke_result")).length, 2);
  }));
Deno.test("disconnect: a failed revoke recorded on the second try", mock((() => {
  let n = 0;
  return (c: Call) => c.url === "https://oauth2.googleapis.com/revoke" ? j({}, 400) : c.url.endsWith("revoke_result") ? (++n === 1 ? j({ message: "boom" }, 500) : j("recorded")) : null;
})(), async () => {
    const r = await post({ action: "disconnect", business_id: B });
    assertEquals([r.status, await r.json()], [200, { ok: true, revoked: false }]);
  }));
Deno.test("disconnect: nothing to revoke when already disconnected", mock(
  (c) => c.url.endsWith("_disconnect") ? j({ disconnected: true, token: null }) : null, async (calls) => {
    const r = await post({ action: "disconnect", business_id: B });
    assertEquals([r.status, await r.json()], [200, { ok: true, revoked: null }]);
    assert(!calls.some((c) => c.url.includes("revoke")));
  }));
Deno.test("disconnect: someone who isn't the owner", mock(
  (c) => c.url.endsWith("_disconnect") ? j({ code: "P0001", message: "NOT_ALLOWED" }, 400) : null, async (calls) => {
    const r = await post({ action: "disconnect", business_id: B });
    assertEquals([r.status, (await r.json()).error], [403, "not_allowed"]);
    assert(!calls.some((c) => c.url.includes("googleapis")));
  }));
Deno.test("disconnect: an owner without the two-step sign-in they set up is refused before anything changes (D-90.1)", mock(
  (c) => c.url.endsWith("/rpc/zella_mfa_satisfied") ? j(false) : null, async (calls) => {
    const r = await post({ action: "disconnect", business_id: B });
    assertEquals([r.status, (await r.json()).error], [403, "two_step_required"]);
    assert(!calls.some((c) => c.url.endsWith("_disconnect") || c.url.includes("googleapis")));
  }));
Deno.test("disconnect: the two-step check unanswered stops it too", mock(
  (c) => c.url.endsWith("/rpc/zella_mfa_satisfied") ? j({ message: "boom" }, 500) : null, async (calls) => {
    const r = await post({ action: "disconnect", business_id: B });
    assertEquals([r.status, (await r.json()).error], [502, "try_again"]);
    assert(!calls.some((c) => c.url.endsWith("_disconnect") || c.url.includes("googleapis")));
  }));
Deno.test("finish: a list from an earlier sign-in with another account is refused, as an expired sign in", mock(
  (c) => c.url.endsWith("candidates_save") ? j({ code: "P0001", message: "STALE_SIGN_IN" }, 400) : null, async () => {
    const r = await post({ action: "finish", code: "CODE", state: await state() });
    assertEquals([r.status, (await r.json()).error], [400, "link_expired"]);
  }));
// CodeAnt (PR #268): the per business limit is taken only after the database said the person may act for it, so
// someone who isn't the owner can't use up the owner's disconnects; the per person limit still applies
Deno.test("disconnect: no per business limit is used up before the database decides", async () => {
  const keys: string[] = [];
  await mock(() => null, async () => {
    assertEquals((await post({ action: "disconnect", business_id: B })).status, 200);
  }, (c) => { keys.push(JSON.parse(c.body).p_key); return j(true); })();
  assert(keys.length > 0 && !keys.some((k) => k.startsWith("google-profile:business:")), keys.join(","));
});
Deno.test("an unknown action", mock(() => null, async () => {
  const r = await post({ action: "post_reply", business_id: B });
  assertEquals(r.status, 400);
}));

// CodeAnt nitpick on #268 (index.ts:246): a business paused or closed after its profiles were listed can't link one
// (link refuses business_not_active), so the list never offers it: each choice says why
Deno.test("candidates: a business no longer active offers no profile to link, and says why", mock(
  (c) => c.url.endsWith("connect_check") ? j("business_not_active") : null, async () => {
    const r = await post({ action: "candidates", business_id: B });
    const body = await r.json();
    assertEquals([r.status, body.ok], [200, true]);
    assertEquals(body.candidates.map((x: { can_link: boolean; reason: string | null }) => [x.can_link, x.reason]), [[false, "business_not_active"]]);
  }));
Deno.test("candidates: an active business's list is as the database sent it", mock(() => null, async () => {
  const body = await (await post({ action: "candidates", business_id: B })).json();
  assertEquals(body.candidates, LIST);
}));
