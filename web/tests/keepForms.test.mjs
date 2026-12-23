// The CRM stays on screen while the same person's sign in is checked again (a token refresh, coming back to the tab), so a
// half typed form isn't lost, and it still locks at once when the answer says so. A check that couldn't be made is never
// treated as passed. The same cases run in a real browser in tests/browser/keep-forms.cjs.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { gateIsOpen, gateNext, gateState } from "../src/mfaGate.js";
import { AFTER, couldNotLoad, retryDelay } from "../src/lib/recheck.js";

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
