// Owner decision D-152 (#683): managers, staff and viewers of a paused business see no money or billing words, on the
// banner or on the line a page shows where it hides a write. Owners and admins see the words for the stop's reason
// (UX writer, #683; D-76: calls go to the fallback number). A reason the browser doesn't know gets the general words.
import test from "node:test";
import assert from "node:assert/strict";
import { PAYMENT_STOP_NOTE, PAYMENT_STOP_NOTE_TEAM, paymentStopBanner, paymentStopNote } from "../src/paymentStop.js";

const TEAM = ["manager", "staff", "viewer", "unknown", undefined];
const REASONS = ["past_due", "paused_nonpayment", "renewal_unpaid", null, "something_new"];
const BILLING = /\b(bill|bills|billing|payment|payments|card|pay|paid|paying|invoice|plan)\b|\$|\d/i;

test("managers, staff and viewers: the owner's exact words, no billing words, for every reason", () => {
  for (const role of TEAM) for (const reason of REASONS) {
    const b = paymentStopBanner(role, { paused: true, since: "x", reason });
    assert.equal(b.kicker, "Service paused");
    assert.equal(`${b.title} ${b.body}`, "Service is paused. Calls are going to the business's fallback number. Your owner has the details.");
    assert.equal(b.action, null);
    assert.doesNotMatch(`${b.kicker} ${b.title} ${b.body}`, BILLING, `${role} ${reason}`);
    assert.equal(paymentStopNote(role), PAYMENT_STOP_NOTE_TEAM);
  }
  assert.equal(PAYMENT_STOP_NOTE_TEAM, "Service is paused. You can still see everything, but you can't add or change anything right now.");
  assert.doesNotMatch(PAYMENT_STOP_NOTE_TEAM, BILLING);
});

test("owners and admins: the words for the reason, calls go to the fallback number", () => {
  const titles = {
    past_due: "Your plan payment didn't go through. Calls are going to your fallback number.",
    paused_nonpayment: "Your plan bill is still unpaid. Calls are going to your fallback number.",
    renewal_unpaid: "Your plan bill wasn't paid by your renewal date. Calls are going to your fallback number.",
  };
  const bodies = {
    past_due: "Your AI receptionist and automations are paused until it's paid. Pay now, or update your card. You can still see everything, but you can't add or change anything until then.",
    paused_nonpayment: "Your card couldn't be charged after several tries, so your AI receptionist and automations are paused until the bill is paid. You can still see everything, but you can't add or change anything until then.",
    renewal_unpaid: "Your AI receptionist and automations are paused until it's paid. You can still see everything, but you can't add or change anything until then.",
  };
  for (const [reason, title] of Object.entries(titles)) {
    const o = paymentStopBanner("owner", { paused: true, since: "x", reason });
    assert.equal(o.kicker, "Action needed");
    assert.equal(o.title, title);
    assert.equal(o.body, bodies[reason]);
    assert.equal(o.action, "Pay now");
    const a = paymentStopBanner("admin", { paused: true, since: "x", reason });
    assert.equal(a.title, title);
    assert.equal(a.body, `${bodies[reason]} Only an owner can pay. Ask an owner to pay in Settings, Billing and subscription.`);
    assert.equal(a.action, null);
  }
  for (const reason of [null, undefined, "something_new"]) {
    const o = paymentStopBanner("owner", { paused: true, since: "x", reason });
    assert.equal(o.title, "Your plan bill isn't paid. Calls are going to your fallback number.");
    assert.equal(o.body, bodies.renewal_unpaid);
  }
  assert.equal(paymentStopNote("owner"), PAYMENT_STOP_NOTE);
  assert.equal(paymentStopNote("admin"), PAYMENT_STOP_NOTE);
});

test("the pages show the line for the viewer's role", async () => {
  const { readFileSync } = await import("node:fs");
  const ctx = readFileSync(new URL("../src/paymentStopContext.js", import.meta.url), "utf8");
  assert.match(ctx, /export const usePaymentStopNote = \(\) => paymentStopNote\(useContext\(PaymentStopRole\)\);/);
  assert.match(readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8"), /<PaymentStopRole\.Provider value=\{workspace\.role\}>/);
  for (const f of ["BusinessWork.jsx", "BusinessCallbacks.jsx", "BookingPanel.jsx", "BusinessScheduling.jsx", "BusinessPages.jsx", "BusinessLeads.jsx", "BusinessInbox.jsx"]) {
    assert.doesNotMatch(readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8"), /PAYMENT_STOP_NOTE|PAYMENT_STOP_READ_ONLY/, f);
  }
});
