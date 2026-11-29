import { test } from "node:test";
import assert from "node:assert/strict";
import { gateState } from "../src/mfaGate.js";

test("the two step gate's answer belongs to one person", () => {
  assert.equal(gateState({ uid: "a", state: "ok" }, "a", true), "ok");
  // account B signs in over account A: A's "ok" is not B's
  assert.equal(gateState({ uid: "a", state: "ok" }, "b", true), "checking");
  assert.equal(gateState({ uid: "a", state: "needs_code" }, "b", true), "checking");
  assert.equal(gateState({ uid: "b", state: "needs_code" }, "b", true), "needs_code");
  // signed out: nothing to check
  assert.equal(gateState({ uid: "a", state: "ok" }, null, false), "ok");
  assert.equal(gateState(null, null, false), "ok");
});
