// node web/src/secondPerson.test.mjs: the words for requests that wait for a second person.
import assert from "node:assert/strict";
import { EVAL_STATE, REQUEST_STATUS, accessDecideNotice, aiDecideOutcome, decideOutcome, evalState, failureNote, listOrNull, requestStatus, whyNotYou } from "./copy/secondPerson.js";

for (const s of ["requested", "applied", "rejected", "cancelled", "expired"]) assert.ok(REQUEST_STATUS[s].text, s);
assert.equal(requestStatus("requested").text, "Waiting for a second person");
assert.equal(requestStatus("nonsense").text, "Unknown state");
// a waiting request never reads as done, and an expired one says nothing changed
assert.notEqual(requestStatus("requested").tone, "success");
assert.match(requestStatus("expired").text, /nothing changed/);
assert.equal(whyNotYou({ status: "requested", mine: true }, true), "You asked for this, so someone else decides it.");
assert.equal(whyNotYou({ status: "requested", mine: false }, false), "A Zella Voice owner decides this.");   // D-80: the two owners, nobody else
assert.equal(whyNotYou({ status: "requested", mine: false }, true), "");
assert.equal(whyNotYou({ status: "applied", mine: true }, true), "");
// no evaluation run means it can't be applied, in those words
assert.equal(evalState("none").text, "Needs a passing evaluation");
assert.equal(evalState(undefined).text, "Needs a passing evaluation");
assert.equal(EVAL_STATE.passed.tone, "success");
// no dashes in the words (house style) and the brand in full
for (const t of [...Object.values(REQUEST_STATUS), ...Object.values(EVAL_STATE)].map((x) => x.text)) assert.doesNotMatch(t, /[–—]|Zella(?! Voice)/);
// a failure says "nothing was changed" only when the server refused it; a lost answer says it couldn't be confirmed
assert.equal(failureNote({ status: 409 }), "Nothing was changed.");
assert.equal(failureNote({ status: 403 }), "Nothing was changed.");
for (const e of [{}, { status: 500 }, { status: 502 }, new Error("Failed to fetch"), undefined]) assert.match(failureNote(e), /couldn't confirm/i);
// a list the server didn't send is not an empty list
assert.deepEqual(listOrNull({ requests: [] }, "requests"), []);
assert.deepEqual(listOrNull({ requests: [1] }, "requests"), [1]);
assert.equal(listOrNull({}, "requests"), null);
assert.equal(listOrNull({ requests: "x" }, "requests"), null);
assert.equal(listOrNull(null, "requests"), null);
// a decision on switching on: a half approved request is never reported as rejected or as on
assert.equal(decideOutcome({ status: "applied" }), "Approved and on.");
// D-80: one name for both owners on screen, whichever of the two is missing
assert.equal(decideOutcome({ status: "waiting", waiting_for: "partner" }), "Your yes is saved. It switches on once the other Zella Voice owner says yes too.");
assert.equal(decideOutcome({ status: "waiting", waiting_for: "owner" }), "Your yes is saved. It switches on once the other Zella Voice owner says yes too.");
assert.doesNotMatch(decideOutcome({ status: "waiting" }), /reject|on\.$/i);
assert.equal(decideOutcome({ status: "rejected" }), "Rejected. Nothing was changed.");
assert.match(decideOutcome({ status: "expired" }), /expired/);
assert.doesNotMatch(decideOutcome({}), /reject/i);
// review 6182355085: an AI model decision this page doesn't recognise is never reported as rejected
assert.equal(aiDecideOutcome({ status: "applied" }), "Approved and applied for every business.");
assert.equal(aiDecideOutcome({ status: "rejected" }), "Rejected. Nothing was changed.");
assert.match(aiDecideOutcome({ status: "expired" }), /expired/);
assert.doesNotMatch(aiDecideOutcome({}), /reject/i);
assert.doesNotMatch(aiDecideOutcome({ status: "something_new" }), /reject/i);
console.log("secondPerson: all checks passed");
// review 6194759454: an access decision that applied but couldn't sign the person out says so (UX-1), keeps "applied",
// and points to Sign out everywhere, never to approving again; an answer this page doesn't know is never a rejection
const WARN = "The change is saved, but their devices could not be signed out. Use Sign out everywhere on Users and access.";
assert.deepEqual(accessDecideNotice({ status: "applied" }), { text: "Approved and applied.", tone: "success" });
assert.deepEqual(accessDecideNotice({ status: "applied", sessionsWarning: WARN }), { text: `Approved and applied. ${WARN}`, tone: "warn" });
assert.doesNotMatch(accessDecideNotice({ status: "applied", sessionsWarning: WARN }).text, /approve (it )?again/i);
assert.deepEqual(accessDecideNotice({ status: "expired" }), { text: "That request had expired. Nothing was changed.", tone: "success" });
assert.deepEqual(accessDecideNotice({ status: "rejected" }), { text: "Rejected. Nothing was changed.", tone: "success" });
assert.deepEqual(accessDecideNotice({ status: "something new" }), { text: "Sent. Refresh the page to see where the request stands.", tone: "" });
assert.deepEqual(accessDecideNotice(null), { text: "Sent. Refresh the page to see where the request stands.", tone: "" });
