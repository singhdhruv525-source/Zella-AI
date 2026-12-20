// R12d: an item skipped as message_only while the business is paused for a failed plan payment reads "Paused: plan
// payment needed"; any other message_only skip keeps today's words (UX-1, AUT-4, NN-11).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { NOT_SENT, PAYMENT_PAUSED, PAYMENT_STOP_NOT_INSTALLED, loadPaymentStop, pausedForPayment, paymentStopStatus } from "../src/paymentStop.js";

const stop = { paused: true, since: "2026-12-05T10:00:00Z" };

test("a message_only skip during the stop reads as paused for payment", () => {
  assert.equal(PAYMENT_PAUSED, "Paused: plan payment needed");
  assert.equal(pausedForPayment({ outcome: "message_only", completed_at: "2026-12-05T11:00:00Z" }, stop), true);
  assert.equal(pausedForPayment({ outcome: "message_only", status: "needs_review", updated_at: "2026-12-05T10:00:00Z" }, stop), true);
});

// CodeAnt design review on #887 (paymentStop.js:10): updated_at changes with every later edit, so it stands for the
// skip time only while the callback is still in the skipped needs-review state; one skipped before the pause and later
// picked up, assigned or rescheduled by staff is never relabelled as paused for payment
test("a callback's last change counts as the skip time only while it still needs a person", () => {
  for (const status of ["scheduled", "in_progress", "retry_scheduled", "waiting_on_customer", undefined]) {
    assert.equal(pausedForPayment({ outcome: "message_only", status, updated_at: "2026-12-05T11:00:00Z" }, stop), false, String(status));
  }
  assert.equal(pausedForPayment({ outcome: "message_only", status: "needs_review", updated_at: "2026-12-05T11:00:00Z" }, stop), true);
  // a follow up skipped during the pause records completed_at, whatever its status
  assert.equal(pausedForPayment({ outcome: "message_only", status: "skipped", completed_at: "2026-12-05T11:00:00Z", updated_at: "2026-12-05T11:00:00Z" }, stop), true);
});

test("otherwise today's words stay", () => {
  assert.equal(pausedForPayment({ outcome: "message_only", completed_at: "2026-12-05T09:59:00Z" }, stop), false, "skipped before the stop");
  assert.equal(pausedForPayment({ outcome: "no_answer", completed_at: "2026-12-05T11:00:00Z" }, stop), false, "another outcome");
  assert.equal(pausedForPayment({ outcome: "message_only", completed_at: "2026-12-05T11:00:00Z" }, { paused: false }), false, "not paused");
  assert.equal(pausedForPayment({ outcome: "message_only", completed_at: "2026-12-05T11:00:00Z" }, null), false, "state unknown");
  assert.equal(pausedForPayment({ outcome: "message_only" }, stop), false, "no time");
});

test("the follow-up and callback screens use it", () => {
  const profile = readFileSync(new URL("../src/BusinessProfile.jsx", import.meta.url), "utf8");
  const callbacks = readFileSync(new URL("../src/BusinessCallbacks.jsx", import.meta.url), "utf8");
  // the profile's follow up words live in followUps.js since CodeAnt's nitpicks on #682; the profile loads the state
  const followUps = readFileSync(new URL("../src/followUps.js", import.meta.url), "utf8");
  assert.match(followUps, /if \(pausedForPayment\(f, stop\)\) return PAYMENT_PAUSED;/);
  assert.match(profile, /followLabel\(e\.follow, data\.stop\)/);
  assert.match(profile, /zella_payment_stop_state/);
  assert.match(callbacks, /paymentStopStatus\(c, data\.stop\)\?\.\[0\]/);   // the phone row
  assert.match(callbacks, /paymentStopStatus\(cb, stop\)/);   // the detail pill (paused, or Not sent when unknown)
});

test("the phone callback queue shows the same label as the desktop table", () => {
  // CodeAnt #682: the phone rows were drawn without the pause label (UX-1, UX-14: status always has a word)
  const callbacks = readFileSync(new URL("../src/BusinessCallbacks.jsx", import.meta.url), "utf8");
  const phone = callbacks.slice(callbacks.indexOf('<ul className="pn-list pn-swipes">'), callbacks.indexOf('<section className="ba-panel">'));
  assert.ok(phone.length > 0, "the phone branch is there");
  // the same words as the desktop pill, from paymentStopStatus: "Paused: plan payment needed", or "Not sent" when the
  // state couldn't be read (CodeAnt nitpick on #682, BusinessCallbacks.jsx:283)
  assert.match(phone, /const stopWord = paymentStopStatus\(c, data\.stop\)\?\.\[0\];/);
  assert.match(phone, /\{stopWord && <small>\{stopWord\}<\/small>\}/, "its own line, so it isn't cut off");
  assert.match(phone, /\{!stopWord && <span className=\{`pn-meta wide/);
});

// CodeAnt design review on #682 (coordinator's wording A, 9 Dec 2026): a failed read of the state is kept apart from a
// confirmed "not paused", and then a message_only skip never reads "Done": it reads "Not sent" (true for every
// message_only skip, paused or not)
// CodeAnt design review on #887 (BusinessCallbacks.jsx:111): a callback paused for payment goes to a person, so its
// detail never also says the AI receptionist will call or that Zella Voice retries it
test("a callback paused for payment never says the AI receptionist will call", () => {
  const callbacks = readFileSync(new URL("../src/BusinessCallbacks.jsx", import.meta.url), "utf8");
  const detail = callbacks.slice(callbacks.indexOf("function CallbackDetail("), callbacks.indexOf("export function CallbacksPage("));
  assert.match(detail, /const paused = pausedForPayment\(cb, stop\);/);
  assert.match(detail, /\{!paused && cb\.status === "retry_scheduled" && <Pill tone="info">Zella Voice retries/);
  assert.match(detail, /\{!paused && cb\.auto_call && !closed && <Pill tone="info">Your AI receptionist will call<\/Pill>\}/);
});

test("a failed read is unknown, never not paused", async () => {
  const fail = { rpc: async () => ({ data: null, error: { message: "down" } }) };
  const ok = { rpc: async () => ({ data: { paused: false }, error: null }) };
  assert.deepEqual(await loadPaymentStop(fail, "b"), { unknown: true });
  assert.deepEqual(await loadPaymentStop(ok, "b"), { paused: false });
});

// reviewer P2 (on #702 at 3f2a9a91): the state function not installed yet (PGRST202, or 42883) means no stop can be
// enforced, a confirmed "not paused" (the shell's read says the same), never unknown, so no page shows a lasting
// "couldn't check" line before the SQL is applied
test("the state function not installed yet is not paused, never unknown", async () => {
  for (const code of ["PGRST202", "42883"]) {
    const missing = { rpc: async () => ({ data: null, error: { code, message: "Could not find the function" } }) };
    assert.deepEqual(await loadPaymentStop(missing, "b"), { paused: false, since: null }, code);
  }
  assert.ok(PAYMENT_STOP_NOT_INSTALLED.has("PGRST202") && PAYMENT_STOP_NOT_INSTALLED.has("42883"));
});

test("with the state unknown a message_only skip reads Not sent, never Done", () => {
  assert.equal(NOT_SENT, "Not sent");
  const item = { outcome: "message_only", status: "completed", completed_at: "2026-12-05T11:00:00Z" };
  assert.deepEqual(paymentStopStatus(item, { unknown: true }), [NOT_SENT, ""]);
  assert.deepEqual(paymentStopStatus(item, stop), [PAYMENT_PAUSED, "warning"]);
  assert.equal(paymentStopStatus(item, { paused: false }), null, "known not paused: today's words");
  assert.equal(paymentStopStatus({ outcome: "no_answer", status: "completed" }, { unknown: true }), null, "another outcome: today's words");
  const callbacks = readFileSync(new URL("../src/BusinessCallbacks.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(callbacks, /pausedForPayment\((cb|c), (stop|data\.stop)\) \? \[PAYMENT_PAUSED, "warning"\]/, "the callback pills use paymentStopStatus");
  assert.match(callbacks, /paymentStopStatus\(cb, stop\) \?\? CB_STATUS/);
  assert.match(callbacks, /paymentStopStatus\(c, data\.stop\) \?\? CB_STATUS/);
});
