// Saving a look or folding the sidebar updates the sign in account, so the sign in library announces a "changed" session.
// Nothing about who is signed in changed: the CRM keeps the session it has, or the two step check would start again and
// the whole workspace (an open Customize panel, a half typed form) would be thrown away. Anything else still counts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { keepSession } from "../src/lib/keepSession.js";

const session = (over = {}, user = {}) => ({ access_token: "t1", ...over, user: { id: "u1", email: "a@example.com", factors: [], updated_at: "1", user_metadata: { full_name: "A" }, ...user } });

test("a saved look keeps the same session object", () => {
  const before = session();
  assert.equal(keepSession(before, session({}, { updated_at: "2", user_metadata: { full_name: "A", zella_appearance: { crm: { look: { color: "pink" } } } } })), before);
});

test("a new token, another person, a changed name or email, a new two step factor and signing out are all taken over", () => {
  const before = session();
  for (const next of [
    session({ access_token: "t2" }), session({}, { id: "u2" }), session({}, { email: "b@example.com" }), session({}, { user_metadata: { full_name: "B" } }),
    session({}, { factors: [{ id: "f", status: "verified" }] }), null,
  ]) assert.equal(keepSession(before, next), next);
  const first = session();
  assert.equal(keepSession(undefined, first), first);
  assert.equal(keepSession(null, first), first);
});

test("the CRM takes every announced session through it", () => {
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(app, /onAuthStateChange\(\(_event, next\) => setSession\(\(current\) => keepSession\(current, next\)\)\)/);
});
