// R12e (D-63, D-112, D-123, D-125; #169 Q1): while a business is stopped for a failed plan payment and the stop is
// enforced, the CRM shows one banner. Owners: calls forwarded to their own phone, automations paused, Pay now. Admins:
// the same, and an owner pays (the pay page is the owner's, TEN-9). Everyone else: a short notice, no amounts. While the
// switch is off (paused false) nothing is shown. A failed read keeps the last answer (UX-1), never "all good".
import test from "node:test";
import assert from "node:assert/strict";
import { nextPaymentStop, paymentStopBanner, payableBillListed } from "../src/paymentStop.js";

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
  // CodeAnt on #683 (paymentStop.js:23): opt outs, billing, support and exports stay open, so never "nothing"
  assert.match(b.body, /Until then you can look at everything, but most things can't be added or changed\. Opt outs, billing, support and exports still work\.$/);
  assert.doesNotMatch(b.body, /nothing can be added/);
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
  // CodeAnt on #683 (paymentStop.js:51): a failure keeps the last answer, marked out of date; with none, unknown (never
  // "not paused" and never paused: write controls are never hidden on a failed read alone)
  assert.deepEqual(nextPaymentStop(on, { data: null, error: { code: "08006", message: "network" } }), { ...on, stale: true }, "a passing failure keeps the banner, out of date");
  assert.deepEqual(nextPaymentStop(null, { data: null, error: { code: "08006" } }), { paused: false, since: null, unknown: true }, "never known: unknown");
  assert.deepEqual(nextPaymentStop({ ...on, stale: true }, { data: on, error: null }), on, "an answer clears the mark");
  assert.deepEqual(nextPaymentStop(on, { data: null, error: { code: "PGRST202" } }), { paused: false, since: null }, "the function isn't there");
  assert.deepEqual(nextPaymentStop(null, { data: null, error: { code: "42883" } }), { paused: false, since: null });
});

test("an unpaid renewal never reads as a failed payment (CodeAnt PR risk on #691, NN-11)", () => {
  // R12f (#691): with auto pay off, a renewal that passed unpaid stops the business with the reason renewal_unpaid; no
  // payment was tried, so "payment failed" would be untrue. Owners and admins get the reason (D-152)
  for (const role of ["owner", "admin"]) {
    const b = paymentStopBanner(role, { ...on, reason: "renewal_unpaid" });
    // the notification's words (sql/zella_payment_stop_renewal.sql): the plan bill, paid, never "the payment is made"
    assert.equal(b.title, "Your plan bill is unpaid. Calls are being forwarded to your own phone.", role);
    assert.doesNotMatch(b.title, /failed/, role);
    assert.match(b.body, /until the bill is paid\./, role);
    assert.doesNotMatch(b.body, /payment is made/, role);
    const f = paymentStopBanner(role, { ...on, reason: "past_due" });
    assert.equal(f.title, "Your plan payment failed. Calls are being forwarded to your own phone.", role);
    assert.match(f.body, /until the payment is made\./, role);
  }
  // managers, staff and viewers never get the reason, and their words never say why
  const n = paymentStopBanner("staff", { ...on, reason: "renewal_unpaid" });
  assert.doesNotMatch(`${n.title} ${n.body}`, /failed/);
});

test("a failed read never looks like not paused (CodeAnt on #683, coordinator's words)", () => {
  for (const role of ["owner", "admin", "manager", "staff", "viewer"]) {
    // nothing known at all, or the last answer (not paused) out of date: a neutral notice with Try again
    for (const stop of [{ paused: false, since: null, unknown: true }, { paused: false, since: null, stale: true }]) {
      const n = paymentStopBanner(role, stop);
      assert.equal(n.title, "We couldn't check the payment status.", role);
      assert.equal(n.body, "", role);
      assert.equal(n.retry, true, role);
      assert.equal(n.tone, "neutral", role);
      assert.equal(n.action, null, role);
    }
    // the last answer was paused: kept, and marked out of date
    const p = paymentStopBanner(role, { ...on, stale: true });
    assert.equal(p.stale, "We couldn't check the payment status just now, so this may be out of date.", role);
    assert.equal(p.retry, true, role);
    assert.equal(paymentStopBanner(role, on).stale, undefined, role);
  }
});

test("managers, staff and viewers: the coordinator's notice, no billing words", () => {
  for (const role of ["manager", "staff", "viewer"]) {
    assert.equal(paymentStopBanner(role, on).body, "The AI receptionist and automations are paused. An owner can turn it back on. Until then you can look at everything, but most things can't be added or changed.", role);
    assert.doesNotMatch(paymentStopBanner(role, on).body, /paid|plan|bill/i, role);
  }
});

test("the banner shows the out of date mark and Try again, which reads the stop again", async () => {
  const { readFileSync } = await import("node:fs");
  const banner = readFileSync(new URL("../src/PaymentStopBanner.jsx", import.meta.url), "utf8");
  const hook = readFileSync(new URL("../src/usePaymentStop.js", import.meta.url), "utf8");
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(banner, /\{b\.stale && <span className="ba-stale"> \{b\.stale\}<\/span>\}/);
  assert.match(banner, /\{b\.retry && <button type="button" className="ba-btn sm" onClick=\{onRetry\}>Try again<\/button>\}/);
  assert.match(banner, /className=\{b\.tone === "neutral" \? "ba-banner" : "ba-banner alert"\} role=\{b\.tone === "neutral" \? "status" : "alert"\}/);
  assert.match(hook, /window\.addEventListener\(RETRY_EVENT, read\);/);
  assert.match(app, /<PaymentStopBanner role=\{workspace\.role\} stop=\{paymentStop\} onGo=\{setPage\} onRetry=\{retryPaymentStop\}[^\n]*\/>/);
  // write controls follow paused only: unknown or out of date never hides them by itself
  assert.match(app, /const stopped = Boolean\(paymentStop\?\.paused\);/);
});

// Owner decision D-271 (9 Dec 2026, "Pay now for owners only"): the owner's banner has Pay now, which opens the existing
// Invoices and payments page (no new billing logic); admins, managers, staff and viewers never see it; staff are told an
// owner can turn it back on, with no billing words; and a failed read never shows Pay now.
test("D-271: Pay now for owners only, never on a failed read", () => {
  const owner = paymentStopBanner("owner", on);
  assert.equal(owner.action, "Pay now");
  assert.equal(owner.page, "settings/billing/invoices", "the existing Invoices and payments page");
  for (const role of ["admin", "manager", "staff", "viewer"]) {
    assert.equal(paymentStopBanner(role, on).action, null, role);
    assert.equal(paymentStopBanner(role, on).page, null, role);
  }
  for (const role of ["manager", "staff", "viewer"]) {
    const b = paymentStopBanner(role, on);
    assert.match(b.body, /An owner can turn it back on\./, role);
    assert.doesNotMatch(b.body, /knows what to do/, role);
    assert.doesNotMatch(`${b.title} ${b.body}`, /pay|paid|plan|bill|invoice/i, role);
  }
  // failed reads: never known, the last answer not paused out of date, and the last answer paused out of date
  for (const role of ["owner", "admin", "manager", "staff", "viewer"]) {
    for (const stop of [{ paused: false, since: null, unknown: true }, { paused: false, since: null, stale: true }, { ...on, stale: true }]) {
      const b = paymentStopBanner(role, stop);
      assert.equal(b.action, null, `${role} ${JSON.stringify(stop)}`);
      assert.equal(b.page, null, `${role} ${JSON.stringify(stop)}`);
    }
  }
});

// Impeccable Design Review on #691 (paymentStop.js:64), the coordinator's option A (9 Dec, NN-11): an unpaid renewal
// offers Pay now only when a payable plan bill is listed under Invoices; with none listed there is no button and the
// banner says the bill will appear there shortly; while that isn't known (loading, or the read failed) no button and no
// claim. D-271 still holds: owners only, never on an unknown or out of date stop. A failed payment (past_due) is unchanged.
test("an unpaid renewal: Pay now only with a payable plan bill listed", () => {
  const ru = { ...on, reason: "renewal_unpaid" };
  const listed = paymentStopBanner("owner", ru, { billPayable: true });
  assert.equal(listed.action, "Pay now"); assert.equal(listed.page, "settings/billing/invoices");
  assert.doesNotMatch(listed.body, /will appear/);
  const none = paymentStopBanner("owner", ru, { billPayable: false });
  assert.equal(none.action, null); assert.equal(none.page, null);
  assert.match(none.body, / Your new plan bill will appear under Invoices shortly\.$/);
  for (const billPayable of [null, undefined]) {
    const unknown = paymentStopBanner("owner", ru, { billPayable });
    assert.equal(unknown.action, null); assert.doesNotMatch(unknown.body, /will appear/);
  }
  assert.equal(paymentStopBanner("owner", { ...ru, stale: true }, { billPayable: true }).action, null, "never on an out of date stop");
  assert.equal(paymentStopBanner("admin", ru, { billPayable: true }).action, null, "owners only");
  assert.equal(paymentStopBanner("owner", { ...on, reason: "past_due" }).action, "Pay now", "a failed payment is unchanged");
  // listed: an open or failed bill with an amount due that the server marks payable
  assert.equal(payableBillListed([{ status: "open", amount_due_minor: 109900, payable: true }]), true);
  assert.equal(payableBillListed([{ status: "open", amount_due_minor: 109900, payable: false }]), false);
  assert.equal(payableBillListed([{ status: "paid", amount_due_minor: 0, payable: false }]), false);
  assert.equal(payableBillListed([]), false);
  assert.equal(payableBillListed(null), null, "no answer is not known");
});

test("the shell reads the invoices only for an owner's fresh unpaid renewal, through the existing invoices read", async () => {
  const { readFileSync } = await import("node:fs");
  const banner = readFileSync(new URL("../src/PaymentStopBanner.jsx", import.meta.url), "utf8");
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(app, /loadInvoices=\{\(\) => realBillingApi\.invoices\(workspace\.id\)\}/);
  assert.match(banner, /const wants = role === "owner" && stop\?\.paused === true && stop\?\.reason === "renewal_unpaid" && !stop\?\.stale && !stop\?\.unknown;/);
  assert.match(banner, /paymentStopBanner\(role, stop, \{ billPayable: wants \? billPayable : null \}\)/);
});
