// R12d: an item skipped as message_only while the business is paused for a failed plan payment reads "Paused: plan
// payment needed"; any other message_only skip keeps today's words (UX-1, AUT-4, NN-11).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PAYMENT_PAUSED, pausedForPayment } from "../src/paymentStop.js";

const stop = { paused: true, since: "2026-12-05T10:00:00Z" };

test("a message_only skip during the stop reads as paused for payment", () => {
  assert.equal(PAYMENT_PAUSED, "Paused: plan payment needed");
  assert.equal(pausedForPayment({ outcome: "message_only", completed_at: "2026-12-05T11:00:00Z" }, stop), true);
  assert.equal(pausedForPayment({ outcome: "message_only", updated_at: "2026-12-05T10:00:00Z" }, stop), true);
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
  assert.match(callbacks, /pausedForPayment\(c, data\.stop\)/);
  assert.match(callbacks, /pausedForPayment\(cb, stop\)/);
});

test("the phone callback queue shows the same label as the desktop table", () => {
  // CodeAnt #682: the phone rows were drawn without the pause label (UX-1, UX-14: status always has a word)
  const callbacks = readFileSync(new URL("../src/BusinessCallbacks.jsx", import.meta.url), "utf8");
  const phone = callbacks.slice(callbacks.indexOf('<ul className="pn-list pn-swipes">'), callbacks.indexOf('<section className="ba-panel">'));
  assert.ok(phone.length > 0, "the phone branch is there");
  assert.match(phone, /const paused = pausedForPayment\(c, data\.stop\);/);
  assert.match(phone, /\{paused && <small>\{PAYMENT_PAUSED\}<\/small>\}/, "its own line, so it isn't cut off");
});
