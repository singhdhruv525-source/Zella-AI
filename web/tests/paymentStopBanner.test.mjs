// R12e (D-63, D-112, D-123, D-125; #169 Q1): while a business is stopped for a failed plan payment and the stop is
// enforced, the CRM shows one banner. Owners: calls forwarded to their own phone, automations paused, Pay now. Admins:
// the same, and an owner pays (the pay page is the owner's, TEN-9). Everyone else: a short notice, no amounts. While the
// switch is off (paused false) nothing is shown. A failed read keeps the last answer (UX-1), never "all good".
import test from "node:test";
import assert from "node:assert/strict";
import { nextPaymentStop, paymentStopBanner } from "../src/paymentStop.js";

const on = { paused: true, since: "2026-12-05T10:00:00Z" };

test("nothing while the stop isn't enforced or isn't known", () => {
  for (const role of ["owner", "admin", "manager", "staff", "viewer"]) {
    assert.equal(paymentStopBanner(role, { paused: false, since: null }), null, role);
    assert.equal(paymentStopBanner(role, null), null, role);
    assert.equal(paymentStopBanner(role, undefined), null, role);
  }
});

test("the owner: forwarded to their own phone, automations paused, one Pay now", () => {
  const b = paymentStopBanner("owner", on);
  assert.match(b.title, /forwarded to your own phone/);
  assert.match(b.body, /automations are paused until the payment is made/);
  assert.match(b.body, /nothing can be added or changed/);
  assert.equal(b.action, "Pay now");
  assert.equal(b.page, "settings/billing/invoices");
});

test("an admin: the same words, and an owner pays (no Pay now)", () => {
  const b = paymentStopBanner("admin", on);
  assert.match(b.title, /forwarded to your own phone/);
  assert.match(b.body, /automations are paused/);
  assert.match(b.body, /An owner can pay on the Billing page/);
  assert.equal(b.action, null);
});

test("managers, staff and viewers: a short notice, no money words beyond the fact", () => {
  for (const role of ["manager", "staff", "viewer", "unknown"]) {
    const b = paymentStopBanner(role, on);
    assert.match(b.title, /forwarded to the business's own phone/, role);
    assert.match(b.body, /paused/, role);
    assert.equal(b.action, null, role);
    assert.doesNotMatch(`${b.title} ${b.body}`, /[$\d]|invoice|Billing page/, role);
  }
});

test("plain words: Zella Voice in full, no long dashes, no codes", () => {
  for (const role of ["owner", "admin", "staff"]) {
    const b = paymentStopBanner(role, on);
    const words = `${b.kicker} ${b.title} ${b.body}`;
    assert.doesNotMatch(words, /[—–]|PAYMENT_REQUIRED|past_due|\bZella\b(?! Voice)/, role);
  }
});

test("the read: an answer replaces the last; a failure keeps it; not installed yet is no stop", () => {
  assert.deepEqual(nextPaymentStop(null, { data: on, error: null }), on);
  assert.deepEqual(nextPaymentStop(on, { data: { paused: false, since: null }, error: null }), { paused: false, since: null });
  assert.deepEqual(nextPaymentStop(on, { data: null, error: { code: "08006", message: "network" } }), on, "a passing failure keeps the banner");
  assert.equal(nextPaymentStop(null, { data: null, error: { code: "08006" } }), null, "never known: nothing claimed");
  assert.deepEqual(nextPaymentStop(on, { data: null, error: { code: "PGRST202" } }), { paused: false, since: null }, "the function isn't there");
  assert.deepEqual(nextPaymentStop(null, { data: null, error: { code: "42883" } }), { paused: false, since: null });
});
