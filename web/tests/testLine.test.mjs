import { test } from "node:test";
import assert from "node:assert/strict";
import { testLineView } from "../src/admin/numberOrders.js";

test("the test line: found and linked, in words, with its number", () => {
  const v = testLineView({ e164: "+13159161886", vapi_linked: true, credential_known: true });
  assert.equal(v.word, "Ready"); assert.equal(v.tone, "success"); assert.match(v.detail, /\(315\) 916 1886/);
  assert.match(v.detail, /linked/);
});
test("not found yet: says how, and offers Find in Vapi only to an owner", () => {
  const v = testLineView({ e164: null }, { owner: true });
  assert.equal(v.word, "Not found yet"); assert.equal(v.action, "Find in Vapi"); assert.match(v.detail, /Zella Voice test line/);
  assert.equal(testLineView({ e164: null }, { owner: false }).action, null);
});
test("couldn't read: never shown as not found", () => {
  assert.equal(testLineView(undefined).word, "Couldn't check");
});
