import { test } from "node:test";
import assert from "node:assert/strict";
import { emergencyFact, emergencyPolicyFrom } from "./emergencyPolicy.js";

// The screens say what the server does (UX-1, NN-11): with sql/zella_tool_policy_shared.sql applied the server answers
// zella_emergencies_always_on() = true; before it is applied (or after its rollback) the function doesn't exist and the
// business's own emergency setting still decides; anything else is unknown and nothing is promised.
test("the server says emergencies are always on", () => {
  assert.equal(emergencyPolicyFrom({ data: true, error: null }), "always");
});
test("the function is missing: the business's setting still decides", () => {
  assert.equal(emergencyPolicyFrom({ data: null, error: { code: "PGRST202", message: "Could not find the function public.zella_emergencies_always_on" } }), "setting");
  assert.equal(emergencyPolicyFrom({ data: null, error: { code: "42883", message: "function public.zella_emergencies_always_on() does not exist" } }), "setting");
});
test("any other failure is unknown", () => {
  assert.equal(emergencyPolicyFrom({ data: null, error: { message: "Failed to fetch" } }), "unknown");
  assert.equal(emergencyPolicyFrom({ data: false, error: null }), "unknown");
  assert.equal(emergencyPolicyFrom(null), "unknown");
});
test("the settings summary says what the server does", () => {
  assert.equal(emergencyFact({}, "always"), "Always on: flags the call, alerts the owners at once, creates an urgent callback");
  assert.equal(emergencyFact({ emergency_enabled: false }, "always"), "Always on: flags the call, alerts the owners at once, creates an urgent callback");
  assert.equal(emergencyFact({ emergency_enabled: false }, "setting"), "Off");
  assert.equal(emergencyFact({}, "setting"), "Flags the call, alerts the owners at once, creates an urgent callback");
  assert.equal(emergencyFact({}, "unknown"), "Couldn't be checked right now. Try again later.");
  assert.equal(emergencyFact({}, null), "Checking…");
});
