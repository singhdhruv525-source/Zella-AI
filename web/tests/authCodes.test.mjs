// Auth errors are told apart by error.code, with the message only as a fallback (audit SB3). Supabase may reword a
// message at any time; the codes below are the installed library's (error-codes.d.ts, checked here).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const codesFile = new URL("../src/authCodes.js", import.meta.url);
const codes = existsSync(codesFile) ? await import(codesFile) : {};

// a source file as a module, its imports replaced by the given stand-ins (none reaches a server)
async function load(path, stubs) {
  const key = `__authCodes_${Math.random().toString(36).slice(2)}`;
  globalThis[key] = { ...codes, ...stubs };
  const source = read(path).replace(/^import \{([^}]+)\} from .*$/gm, (_, names) => `const {${names.replace(/ as /g, ": ")}} = globalThis.${key};`);
  return import(`data:text/javascript;base64,${Buffer.from(source).toString("base64")}`);
}

const store = new Map();
globalThis.localStorage = { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: (k) => store.delete(k) };
const PENDING = "zella-admin-mfa-added-pending";

async function mfaWith({ verify = [], enroll, unenroll, factors = ["f1", "f2"], role = null }) {
  store.clear();
  const tried = [];
  const mfa = {
    listFactors: async () => ({ data: { totp: factors.map((id) => ({ id, status: "verified" })), all: factors.map((id) => ({ id, status: "verified" })) } }),
    challengeAndVerify: async ({ factorId }) => { tried.push(factorId); const e = verify[Math.min(tried.length, verify.length) - 1]; return { error: e ?? null }; },
    enroll: async () => ({ data: null, error: enroll }),
    unenroll: async () => ({ error: unenroll ?? null }),
    getAuthenticatorAssuranceLevel: async () => ({ data: {} }),
  };
  const supabase = { auth: { mfa, getUser: async () => ({ data: { user: { id: "u1" } } }) }, rpc: async () => ({ data: role }) };
  const m = await load("../src/mfa.js", { supabase, useCallback: null, useEffect: null, useRef: null, useState: null, latestOnly: null, gateState: null, pendingFactorAction: null });
  return { m, tried };
}
const err = (code, message) => Object.assign(new Error(message), { code });
const words = async (promise) => { try { await promise; return "no error"; } catch (e) { return e.message; } };

test("the installed library exposes every Auth code this app reads", () => {
  const known = read("../node_modules/@supabase/auth-js/dist/module/lib/error-codes.d.ts");
  const source = read("../src/authCodes.js").replace(/\/\/.*$/gm, "");
  const quoted = (text) => [...text.matchAll(/"([^"]+)"/g)].map((x) => x[1]);
  // every place a code is written: the meanings' lists, the general codes, and a comparison on its own (weak_password)
  const lists = [...source.matchAll(/codes: \[([^\]]+)\]/g)].flatMap((m) => quoted(m[1]));
  const general = quoted(source.match(/SAYS_NOTHING = new Set\(\[([^\]]+)\]\)/)[1]);
  const alone = [...source.matchAll(/(?<!typeof )code [!=]== "([^"]+)"/g)].map((m) => m[1]);
  assert.ok(lists.length > 15);
  assert.deepEqual(general.includes("unexpected_failure") && alone.includes("weak_password"), true, "the general codes and the lone one were found");
  const used = [...lists, ...general, ...alone];
  assert.deepEqual(used.filter((c) => !known.includes(`'${c}'`)), []);
});

test("sign in: a wrong code tries the next app and says so, whatever the message says", async () => {
  for (const code of ["mfa_verification_failed", "mfa_challenge_expired"]) {
    const { m, tried } = await mfaWith({ verify: [err(code, "Something new")] });
    assert.match(await words(m.verifyMfaCode("123456")), /^That code didn't work\./);
    assert.deepEqual(tried, ["f1", "f2"]);
  }
  const { m, tried } = await mfaWith({ verify: [err("mfa_verification_failed", "Something new"), null] });
  assert.equal(await words(m.verifyMfaCode("123456")), "no error");
  assert.deepEqual(tried, ["f1", "f2"]);
});

test("sign in: another error stops, even when its message says invalid or expired", async () => {
  const { m, tried } = await mfaWith({ verify: [err("session_expired", "Session expired")] });
  assert.equal(await words(m.verifyMfaCode("123456")), "Session expired");
  assert.deepEqual(tried, ["f1"]);
  const off = await mfaWith({ verify: [err("mfa_totp_verify_not_enabled", "Something new")] });
  assert.match(await words(off.m.verifyMfaCode("123456")), /isn't switched on/);
});

test("sign in: without a code the message still decides", async () => {
  for (const e of [{ message: "Invalid TOTP code entered" }, err("unexpected_failure", "MFA challenge has expired")]) {
    const { m, tried } = await mfaWith({ verify: [e] });
    assert.match(await words(m.verifyMfaCode("123456")), /^That code didn't work\./);
    assert.deepEqual(tried, ["f1", "f2"]);
  }
  const { m, tried } = await mfaWith({ verify: [{ message: "Failed to fetch" }] });
  assert.equal(await words(m.verifyMfaCode("123456")), "Failed to fetch");
  assert.deepEqual(tried, ["f1"]);
});

test("set up: switched off is told by its code", async () => {
  const { m } = await mfaWith({ enroll: err("mfa_totp_enroll_not_enabled", "Something new") });
  assert.match(await words(m.startMfaEnrollment()), /isn't switched on/);
  const other = await mfaWith({ enroll: err("too_many_enrolled_mfa_factors", "Enrollment disabled: too many apps") });
  assert.equal(await words(other.m.startMfaEnrollment()), "Enrollment disabled: too many apps");
});

test("set up: only a wrong code means the authenticator was surely not turned on", async () => {
  const finish = async (e, role) => {
    const { m } = await mfaWith({ verify: [e], role });
    let out; try { await m.finishMfaEnrollment("new", "123456"); } catch (x) { out = x; }
    return { message: out.message, maybeOn: out.maybeOn, listed: JSON.parse(store.get(PENDING) ?? "[]") };
  };
  const wrong = await finish(err("mfa_verification_failed", "Something new"), "zella_owner");
  assert.deepEqual([wrong.message, wrong.maybeOn, wrong.listed], ["That code didn't work. Try the newest one.", false, []]);
  // an unclear failure is remembered as one that may have turned it on, even when its words say expired
  const unclear = await finish(err("request_timeout", "Request expired"), "zella_owner");
  assert.deepEqual([unclear.message, unclear.maybeOn, unclear.listed[0]?.maybeOn], ["Request expired", true, true]);
  // the database's refusal of an admin's late extra authenticator has only a general code, so its words decide
  const late = await finish(err("unexpected_failure", "Database error updating factor"), "zella_owner");
  assert.match(late.message, /more than 5 minutes ago/);
  assert.equal(late.maybeOn, true);
  assert.equal((await finish(err("unexpected_failure", "Database error updating factor"), null)).message, "Database error updating factor");
});

test("remove: the two step code is asked for by its code", async () => {
  const a = await mfaWith({ unenroll: err("insufficient_aal", "Something new") });
  assert.equal(await words(a.m.removeMfaFactor("f1")), "Sign in with your code first, then remove it.");
  const b = await mfaWith({ unenroll: { message: "AAL2 required to unenroll verified factor" } });
  assert.equal(await words(b.m.removeMfaFactor("f1")), "Sign in with your code first, then remove it.");
  const c = await mfaWith({ unenroll: err("mfa_factor_not_found", "No aal2 factor") });
  assert.equal(await words(c.m.removeMfaFactor("f1")), "No aal2 factor");
});

test("sign in screens: every error by its code, then by its words", async () => {
  const { friendlyAuthError: say } = await load("../src/authErrors.js", { LANDING_URL: {} });
  const by = {
    invalid_credentials: /doesn't match/, email_not_confirmed: /hasn't been confirmed/, over_email_send_rate_limit: /Wait a minute/,
    over_request_rate_limit: /Wait a minute/, same_password: /haven't used here before/, otp_expired: /This link has expired/,
    session_expired: /sign in again/i, refresh_token_not_found: /sign in again/i,
  };
  for (const [code, want] of Object.entries(by)) assert.match(say(err(code, "Something new")), want, code);
  assert.match(say(Object.assign(err("weak_password", "Something new"), { reasons: ["pwned"] })), /data breach/);
  // too short is not a breach
  assert.equal(say(Object.assign(err("weak_password", "Password is too weak: use 12 characters"), { reasons: ["length"] })), "Password is too weak: use 12 characters");
  // a code we have no words for keeps Auth's own, never another error's
  assert.equal(say(err("captcha_failed", "captcha token invalid")), "captcha token invalid");
  assert.match(say(Object.assign(new Error("{}"), { name: "AuthRetryableFetchError" })), /Couldn't reach Zella Voice/);
  // the words, when there is no code, or only a general or a database one
  const words = { "Invalid login credentials": /doesn't match/, "Email not confirmed": /hasn't been confirmed/, "For security purposes, you can only request this after 5 seconds": /Wait a minute/,
    "New password should be different from the old password.": /haven't used here before/, "Password is known to be weak": /data breach/, "Token has expired or is invalid": /This link has expired/, "Failed to fetch": /Couldn't reach/ };
  for (const [message, want] of Object.entries(words)) for (const e of [{ message }, err("unexpected_failure", message), err("P0001", message)]) assert.match(say(e), want, message);
  assert.equal(say(new Error("")), "That didn't work. Check your connection and try again.");
});

test("password change, other providers and the CRM's own errors read the code first", () => {
  assert.equal(codes.authErrorIs(err("reauthentication_needed", "Something new"), "signInAgain"), true);
  assert.equal(codes.authErrorIs(err("reauthentication_not_valid", "Something new"), "signInAgain"), true);
  assert.equal(codes.authErrorIs({ message: "Password update requires reauthentication" }, "signInAgain"), true);
  assert.equal(codes.authErrorIs(err("same_password", "Not a recent password"), "signInAgain"), false);
  assert.equal(codes.authErrorIs(err("provider_disabled", "Something new"), "providerOff"), true);
  assert.equal(codes.authErrorIs(err("validation_failed", "Unsupported provider: provider is not enabled"), "providerOff"), true);
  assert.equal(codes.authErrorIs(err("PGRST303", "JWT expired"), "sessionEnded"), true);
  assert.match(read("../src/settings/PersonalPanels.jsx"), /authErrorIs\(error, "signInAgain"\)/);
  assert.match(read("../src/BusinessAuth.jsx"), /authErrorIs\(err, "providerOff"\)/);
  assert.match(read("../src/BusinessShared.jsx"), /authErrorIs\(error, "sessionEnded"\)/);
});
