// The CRM stays on screen while the same person's sign in is checked again (a token refresh, coming back to the tab), so a
// half typed form isn't lost, and it still locks at once when the answer says so. A check that couldn't be made is never
// treated as passed. The same cases run in a real browser in tests/browser/keep-forms.cjs.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { gateIsOpen, gateNext, gateState } from "../src/mfaGate.js";
import { AFTER, couldNotLoad, refused, retryDelay } from "../src/lib/recheck.js";

test("the same person checked again: the gate stays open while the check runs", () => {
  for (const state of ["ok", "rechecking"]) assert.equal(gateNext(state, "start"), "rechecking");
  assert.equal(gateNext("unconfirmed", "start"), "unconfirmed", "still not confirmed while it is tried again");
  assert.ok(["ok", "rechecking", "unconfirmed"].every(gateIsOpen));
});

test("a first check, and one after a code or a failed first check, keeps the gate shut", () => {
  for (const state of ["checking", "needs_code", "error"]) {
    assert.equal(gateNext(state, "start"), "checking");
    assert.equal(gateNext(gateNext(state, "start"), "fail"), "error");
  }
  assert.ok(!["checking", "needs_code", "error", undefined].some(gateIsOpen));
});

test("a code now needed, or no session any more, shuts an open gate at once; a failed check is unconfirmed, not ok", () => {
  for (const state of ["ok", "rechecking", "unconfirmed"]) {
    assert.equal(gateNext(state, "code"), "needs_code");
    assert.equal(gateNext(state, "gone"), "error");
    assert.equal(gateNext(state, "fail"), "unconfirmed");
    assert.equal(gateNext(state, "pass"), "ok");
  }
});

test("another person never inherits an open gate", () => {
  for (const state of ["ok", "rechecking", "unconfirmed"]) assert.equal(gateState({ uid: "a", state }, "b", true), "checking");
});

test("only a read that couldn't be made keeps the screen: any answer from the server that refuses does not", () => {
  for (const [error, status] of [[{ message: "TypeError: Failed to fetch", code: "" }, 0], [{ message: "x" }, 503], [{ message: "x", code: "57014" }, 500], [{ message: "x" }, 429], [{ message: "x" }, 408]]) {
    assert.equal(couldNotLoad(error, status), true, JSON.stringify([error, status]));
  }
  for (const [error, status] of [[{ message: "MFA_REQUIRED", code: "42501" }, 403], [{ message: "JWT expired", code: "PGRST303" }, 401], [{ message: "NOT_ALLOWED", code: "P0001" }, 400], [{ message: "x", code: "PGRST202" }, 404], [{ message: "x", code: "42501" }, undefined]]) {
    assert.equal(couldNotLoad(error, status), false, JSON.stringify([error, status]));
  }
});

test("a clear no is told apart from a failure nothing is known about", () => {
  for (const [error, status] of [[{ message: "NOT_ALLOWED", code: "P0001" }, 400], [{ message: "x" }, 403], [{ message: "x", code: "session_not_found" }, undefined]]) assert.equal(refused(error, status), true, JSON.stringify([error, status]));
  for (const [error, status] of [[null, 200], [{ message: "x" }, 503], [{ message: "x", code: "57014" }, 500], [{ message: "Failed to fetch", code: "" }, 0], [new Error("Failed to fetch"), undefined]]) assert.equal(refused(error, status), false, JSON.stringify([String(error), status]));
  // the sign in check: a refused one shuts the gate, any other keeps it unconfirmed
  assert.match(readFileSync(new URL("../src/mfa.js", import.meta.url), "utf8"), /if \(refused\(error, error\?\.status\)\) \{ next\("gone"\); return; \}/);
});

// CodeAnt on #960: a page that returned early skipped the message, so an old answer stood there with no way to ask again
test("signup: every page shown from an old answer says it couldn't be checked, with Try again; a refusal keeps none", () => {
  const src = readFileSync(new URL("../src/signup/SignupApp.jsx", import.meta.url), "utf8");
  const after = src.slice(src.indexOf("const keeps = "), src.indexOf("function signupPage("));
  assert.match(after, /const keeps = Boolean\(problem && status\);/);
  assert.match(src, /if \(p\.refused\) setStatus\(null\); setProblem\(p\);/);
  const returns = after.slice(after.indexOf("const notice = keeps ? (")).split(/\n {2,4}return /).slice(1);
  assert.equal(returns.length, 3);
  for (const r of returns) assert.match(r, /\{notice\}/);
  // the status of a failed call travels with it, so a refusal can be told from a failure
  const api = readFileSync(new URL("../src/signup/signupApi.js", import.meta.url), "utf8");
  assert.match(api, /const \{ data, error, status \} = await supabase\.rpc\(fn, args\);/);
  assert.match(api, /e\.status = error\.context\?\.status \?\? 0;/);
});

test("it is tried again by itself, less often as it goes on, and said from the second failure", () => {
  const waits = [1, 2, 3, 4, 9].map(retryDelay);
  assert.deepEqual(waits, [5000, 15000, 30000, 60000, 60000]);
  assert.equal(AFTER, 2);
});

test("signup: everything read or typed belongs to one person's page, made new for the next one", () => {
  const src = readFileSync(new URL("../src/signup/SignupApp.jsx", import.meta.url), "utf8");
  const [outer, inner] = src.split("function PersonSignup(");
  assert.match(outer, /const who = session\?\.user\?\.id \?\? null;\s+return <PersonSignup key=\{who \?\? "signed out"\}/);
  // the part that outlives a person holds the address and the session, nothing else
  assert.deepEqual([...outer.matchAll(/const \[(\w+), \w+\] = useState/g)].map((m) => m[1]), ["path", "session"]);
  assert.match(inner, /if \(here\.current\) goTo\(/);
});
