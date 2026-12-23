import { test } from "node:test";
import assert from "node:assert/strict";
import { callResult, isAnswered } from "./copy/labels.js";
import { CALL_FILTERS, callResult as adminCallResult } from "./admin/aiPhone.js";

// "Answered" in the CRM and the admin AI and phone pages (D-286, UX-1): only the server's answered flag
// (calls_view.answered, zella_call_answered) says a call was answered, never the status alone.

test("a completed call is Answered only when the server says so", () => {
  assert.deepEqual(callResult({ status: "completed", answered: true }), { label: "Answered", tone: "success" });
  assert.equal(callResult({ status: "completed", answered: false }).label, "Not answered");
  assert.equal(callResult({ status: "completed" }).label, "Ended", "a row without the flag never claims Answered");
  assert.equal(callResult("completed").label, "Ended", "a bare status never claims Answered");
});

test("a call the AI picked up and is still on is in progress, not answered", () => {
  assert.equal(callResult({ status: "answered" }).label, "In progress");
  assert.equal(isAnswered({ status: "answered" }), false);
});

test("isAnswered reads only the flag", () => {
  assert.equal(isAnswered({ status: "completed", answered: true }), true);
  assert.equal(isAnswered({ status: "completed", answered: false }), false);
  assert.equal(isAnswered({ status: "completed" }), false);
  assert.equal(isAnswered("completed"), false);
  assert.equal(isAnswered(null), false);
});

test("missed and failed keep their words", () => {
  assert.equal(callResult({ status: "missed" }).label, "Missed");
  assert.equal(callResult({ status: "failed" }).label, "Didn't connect");
});

test("admin AI and phone: Answered only from the flag; the status chip says Completed", () => {
  assert.equal(adminCallResult({ status: "completed", answered: true }).word, "Answered");
  assert.equal(adminCallResult({ status: "completed", answered: false }).word, "Not answered");
  assert.equal(adminCallResult({ status: "completed" }).word, "Ended");
  assert.equal(adminCallResult({ status: "answered" }).word, "In progress");
  assert.equal(adminCallResult({ status: "completed", answered: true, transfer_status: "failed" }).word, "Transfer didn't connect");
  assert.deepEqual(CALL_FILTERS.find(([k]) => k === "completed"), ["completed", "Completed"]);
});
