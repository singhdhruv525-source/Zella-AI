// CodeAnt on #929 (21 Dec 2026): the payment page's held or paid state comes from the server's hold or payment state,
// never from "status is not paid"; the Teach step panel's heading takes focus like the ID and test-call panels.
// node --test web/tests/signupReviewFixes929b.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { payKind } from "../src/signup/signupModel.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("held: a valid or ending hold is held, whatever the application status says", () => {
  assert.equal(payKind({ status: "held", hold: { state: "held" } }), "held");
  assert.equal(payKind({ status: "submitted", hold: { state: "ending" } }), "held");
  assert.equal(payKind({ status: "paid", hold: { state: "held" } }), "held");
});

test("released: a hold that ended is released, not held", () => {
  assert.equal(payKind({ status: "hold_released", hold: { state: "released" } }), "released");
  assert.equal(payKind({ status: "submitted", hold: { state: "released" } }), "released");
});

test("paid: a captured hold, or a payment from before the hold", () => {
  assert.equal(payKind({ status: "approved", hold: { state: "captured" } }), "paid");
  assert.equal(payKind({ status: "paid", hold: null }), "paid");
  assert.equal(payKind({ status: "checklist_done" }), "none");
});

test("none: nothing paid or held yet", () => {
  assert.equal(payKind({}), "none");
  assert.equal(payKind(undefined), "none");
  assert.equal(payKind({ status: "draft", hold: null }), "none");
});

test("the payment page reads payKind, not the application status", () => {
  const pay = src("signup/SignupPay.jsx");
  assert.doesNotMatch(pay, /app\.status !== "paid"/);
  assert.match(pay, /const kind = payKind\(app\);/);
});

test("the Teach step panel's heading takes focus like the other panels", () => {
  const teach = src("signup/SignupTeach.jsx");
  assert.match(teach, /<h2 id="teach-panel-title" tabIndex=\{-1\} data-panel-heading/);
});

test("a released hold opens Pay again even when the status still reads submitted", () => {
  const pay = src("signup/SignupPay.jsx");
  assert.match(pay, /const payAgain = app\.status === "hold_released" \|\| kind === "released";/);
  assert.match(pay, /const already = kind !== "released" &&/);
});
