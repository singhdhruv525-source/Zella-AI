import { test } from "node:test";
import assert from "node:assert/strict";
import { emergencyFact, emergencyPolicyFrom, focusRecheckPlan, handoverEmergencyNote, recheckDue } from "./emergencyPolicy.js";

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
test("only that function being missing counts: any other missing function or error is unknown", () => {
  // a helper the function calls is missing: the function exists, so nothing is known about the setting
  assert.equal(emergencyPolicyFrom({ data: null, error: { code: "42883", message: "function public.zella_some_helper(uuid) does not exist" } }), "unknown");
  assert.equal(emergencyPolicyFrom({ data: null, error: { message: "relation public.something does not exist" } }), "unknown");
  assert.equal(emergencyPolicyFrom({ data: null, error: { code: "42501", message: "permission denied for function zella_emergencies_always_on" } }), "unknown");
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
test("the hand over section mentions the emergency setting only while it is shown", () => {
  assert.equal(handoverEmergencyNote("setting"), "Emergencies follow the setting above.");
  assert.equal(handoverEmergencyNote("always"), "Emergencies are always passed on as urgent.");
  // loading or unknown: the setting isn't shown, so nothing refers to it and nothing is promised
  assert.equal(handoverEmergencyNote(null), "");
  assert.equal(handoverEmergencyNote("unknown"), "");
});
test("the screens ask again when the window comes back, at most every 30 seconds", () => {
  assert.equal(recheckDue(null, 1000), true);          // never asked
  assert.equal(recheckDue(1000, 20000), false);        // asked 19 s ago
  assert.equal(recheckDue(1000, 31000), true);         // asked 30 s ago
  assert.equal(recheckDue(1000, 31000, 60000), false); // a longer gap when asked for
});
test("coming back within 30 seconds schedules one check for when the 30 seconds end", () => {
  assert.deepEqual(focusRecheckPlan(null, 1000, false), { check: true });            // never asked: ask now
  assert.deepEqual(focusRecheckPlan(1000, 31000, true), { check: true });            // due: ask now (any waiting check is replaced)
  assert.deepEqual(focusRecheckPlan(1000, 11000, false), { waitMs: 20000 });         // asked 10 s ago: ask when the 30 s end
  assert.deepEqual(focusRecheckPlan(1000, 11000, true), {});                         // a check is already waiting: no second timer
  assert.deepEqual(focusRecheckPlan(1000, 11000, false, 60000), { waitMs: 50000 });  // a longer gap when asked for
});
test("only the latest answer updates the screen; each caller still gets its own answer", async () => {
  const { policyAsker } = await import("./emergencyPolicy.js");
  const deferred = () => { let resolve; const promise = new Promise((r) => { resolve = r; }); return { promise, resolve }; };
  const first = deferred(), second = deferred(), shown = [];
  const answers = [first.promise, second.promise];
  const ask = policyAsker(() => answers.shift(), (p) => shown.push(p));
  const mount = ask(), save = ask();          // the mount's question is still out when the save asks
  second.resolve("always");
  assert.equal(await save, "always");
  first.resolve("setting");                   // the older answer arrives last
  assert.equal(await mount, "setting");
  assert.deepEqual(shown, ["always"]);        // and never puts the old switch back
});
