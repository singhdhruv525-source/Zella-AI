// Renewal stop (D-137 as changed by D-218; owner, 20 Dec 2026): with automatic payment off, a renewal not completed by
// the renewal date stops service (zella_payment_stop_state reason renewal_unpaid, for owners and admins). Zella Voice is
// prepaid and there is no separate plan bill (D-218), so the words never say "bill" or that a payment failed (NN-11); the
// owner's one action, Renew plan, opens the renewal checkout (settings/billing/renew), never Invoices. Admins are told an
// owner renews; everyone else gets the same short notice as any stop (TEN-9).
import test from "node:test";
import assert from "node:assert/strict";
import { paymentStopBanner } from "../src/paymentStop.js";

const renewal = { paused: true, since: "2026-12-05T15:00:00Z", reason: "renewal_unpaid" };

test("the owner: the renewal wasn't paid, the date it stopped, and Renew plan opens the renewal checkout", () => {
  const b = paymentStopBanner("owner", renewal);
  assert.equal(b.title, "Your plan renewal wasn't paid. Calls are being forwarded to your own phone.");
  assert.match(b.body, /^Your AI receptionist stopped answering on Dec 5, 2026 and automations are paused\. Renew your plan to turn it back on\./);
  assert.equal(b.action, "Renew plan");
  assert.equal(b.page, "settings/billing/renew");
});

test("an admin: the same words, and an owner renews (no button)", () => {
  const b = paymentStopBanner("admin", renewal);
  assert.match(b.title, /renewal wasn't paid/);
  assert.match(b.body, /An owner can renew the plan on the Billing page\.$/);
  assert.equal(b.action, null);
  assert.equal(b.page, null);
});

test("never a bill and never a failed payment, for any role", () => {
  for (const role of ["owner", "admin", "manager", "staff", "viewer"]) {
    const b = paymentStopBanner(role, renewal);
    const text = `${b.kicker} ${b.title} ${b.body} ${b.action ?? ""}`;
    assert.doesNotMatch(text, /\bbill\b/i, role);
    assert.doesNotMatch(text, /payment failed/i, role);
  }
});

test("a failed read keeps the words but never offers Renew plan (D-271)", () => {
  const b = paymentStopBanner("owner", { ...renewal, stale: true });
  assert.match(b.title, /renewal wasn't paid/);
  assert.equal(b.action, null);
  assert.equal(b.page, null);
  assert.ok(b.retry);
});

test("a failed payment keeps today's words and Pay now (reason past_due or none)", () => {
  for (const stop of [{ paused: true, since: renewal.since }, { paused: true, since: renewal.since, reason: "past_due" }]) {
    const b = paymentStopBanner("owner", stop);
    assert.match(b.title, /payment failed/);
    assert.equal(b.action, "Pay now");
    assert.equal(b.page, "settings/billing/invoices");
  }
});
