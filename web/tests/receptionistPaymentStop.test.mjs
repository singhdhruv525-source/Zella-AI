// R12e (UX-1, NN-11): while the failed payment stop is enforced, the receptionist is never shown as "Online" or
// "Handling calls 24/7": it reads as paused for the payment, and says calls go to the business's own phone.
import test from "node:test";
import assert from "node:assert/strict";
import { receptionistState } from "../src/businessWorkspace.js";

const live = { receptionist: { status: "active" }, phone_connected: true };

test("stopped for payment: paused, not live, says where calls go", () => {
  const a = receptionistState(live, { paused: true, since: "2026-12-05T10:00:00Z" });
  assert.equal(a.live, false);
  assert.equal(a.label, "Paused for payment");
  assert.equal(a.tone, "warning");
  assert.match(a.note, /forwarded to your own phone until the plan is paid/);
});

test("otherwise unchanged", () => {
  assert.deepEqual(receptionistState(live, { paused: false, since: null }), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState({ receptionist: { status: "paused" } }), { label: "Paused", tone: "warning", live: false });
  assert.deepEqual(receptionistState({ receptionist: { status: "paused" } }, { unknown: true, paused: false }), { label: "Paused", tone: "warning", live: false });
});

// CodeAnt on #683 (businessWorkspace.js:17), wording chosen by the coordinator (option A, 9 Dec): with no answer yet,
// or one that couldn't be read, the receptionist is never claimed Online: "Checking…" while loading (no note), "Status
// unknown" with the banner's sentence when the read failed or is out of date; neutral, no live dot
test("payment stop not known: never Online", () => {
  const checking = { label: "Checking…", tone: "", live: false, note: "" };
  assert.deepEqual(receptionistState(live), checking);
  assert.deepEqual(receptionistState(live, null), checking);
  const unknown = { label: "Status unknown", tone: "", live: false, note: "We couldn't check the payment status." };
  assert.deepEqual(receptionistState(live, { paused: false, since: null, unknown: true }), unknown);
  assert.deepEqual(receptionistState(live, { paused: false, since: null, stale: true }), unknown);
  // an out of date "paused" answer still reads as paused for payment
  assert.equal(receptionistState(live, { paused: true, since: null, stale: true }).label, "Paused for payment");
});

// reviewer P3 on #683 (4ce19f45): the development preview turns the stop read off (usePaymentStop(..., false)); the
// stop then never answers, so it is marked read off and the receptionist shows its plain state, never "Checking…"
test("the stop read turned off: the plain state", async () => {
  const { readFileSync } = await import("node:fs");
  const { PAYMENT_STOP_READ_OFF } = await import("../src/paymentStop.js");
  assert.deepEqual(receptionistState(live, PAYMENT_STOP_READ_OFF), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState({ receptionist: { status: "paused" } }, PAYMENT_STOP_READ_OFF), { label: "Paused", tone: "warning", live: false });
  const { paymentStopBanner } = await import("../src/paymentStop.js");
  assert.equal(paymentStopBanner("owner", PAYMENT_STOP_READ_OFF), null, "no banner");
  const hook = readFileSync(new URL("../src/usePaymentStop.js", import.meta.url), "utf8");
  assert.match(hook, /if \(!enabled\) return PAYMENT_STOP_READ_OFF;/);
});

// Owner, 20 Dec 2026: "Test your AI receptionist" is hidden while the business is stopped for payment
test("the test call button is hidden while the business is stopped for payment", async () => {
  const { readFileSync } = await import("node:fs");
  // the receptionist card moved from the sidebar to Home (22 Dec 2026); the search offers the test call too
  const card = readFileSync(new URL("../src/home/HomeCards.jsx", import.meta.url), "utf8");
  assert.match(card, /\{!stopped && <Button variant="outline" className="tw:flex-1" onClick=\{onTest\}>/);
  assert.match(readFileSync(new URL("../src/BusinessToday.jsx", import.meta.url), "utf8"), /<AvaCard [^\n]*stopped=\{Boolean\(paymentStop\?\.paused\)\}/);
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(app, /\.\.\.\(stopped \? \[\] : \[\{ key: "test", label: "Test your AI receptionist"/);
  assert.match(app, /modal === "test-voice" && !stopped && <TestVoiceModal/);
});
