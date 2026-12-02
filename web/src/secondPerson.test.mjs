// node web/src/secondPerson.test.mjs: the words for requests that wait for a second person.
import assert from "node:assert/strict";
import { EVAL_STATE, REQUEST_STATUS, evalState, requestStatus, whyNotYou } from "./copy/secondPerson.js";

for (const s of ["requested", "applied", "rejected", "cancelled", "expired"]) assert.ok(REQUEST_STATUS[s].text, s);
assert.equal(requestStatus("requested").text, "Waiting for a second person");
assert.equal(requestStatus("nonsense").text, "Unknown state");
// a waiting request never reads as done, and an expired one says nothing changed
assert.notEqual(requestStatus("requested").tone, "success");
assert.match(requestStatus("expired").text, /nothing changed/);
assert.equal(whyNotYou({ status: "requested", mine: true }, true), "You asked for this, so someone else decides it.");
assert.match(whyNotYou({ status: "requested", mine: false }, false), /approving admin/);
assert.equal(whyNotYou({ status: "requested", mine: false }, true), "");
assert.equal(whyNotYou({ status: "applied", mine: true }, true), "");
// no evaluation run means it can't be applied, in those words
assert.equal(evalState("none").text, "Needs a passing evaluation");
assert.equal(evalState(undefined).text, "Needs a passing evaluation");
assert.equal(EVAL_STATE.passed.tone, "success");
// no dashes in the words (house style) and the brand in full
for (const t of [...Object.values(REQUEST_STATUS), ...Object.values(EVAL_STATE)].map((x) => x.text)) assert.doesNotMatch(t, /[–—]|Zella(?! Voice)/);
console.log("secondPerson: all checks passed");
