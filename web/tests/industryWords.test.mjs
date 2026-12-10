// The industry words layer: a business's own override wins over its industry's word, which wins over the generic
// fallback; termSentence gives the word for use mid sentence.
import { test } from "node:test";
import assert from "node:assert/strict";
import { makeTerm, termSentence } from "../src/businessWorkspace.js";

test("override, then industry word, then fallback", () => {
  const term = makeTerm({ terminology: { customer: "Patient" }, terminology_overrides: { customer: "Client" } });
  assert.equal(term("customer"), "Client");
  assert.equal(makeTerm({ terminology: { customer: "Patient" } })("customer"), "Patient");
  assert.equal(makeTerm({})("bookings"), "Appointments");
  assert.equal(makeTerm({})("leads"), "Leads");
  assert.equal(makeTerm({})("plans"), "Recurring visits");
});

test("never undefined, even with no workspace", () => {
  for (const key of ["customer", "booking", "lead", "plan", "job", "staff_plural", "made_up"]) {
    assert.equal(typeof makeTerm(undefined)(key), "string");
    assert.equal(typeof makeTerm({ terminology: null, terminology_overrides: null })(key), "string");
  }
});

test("a blank override falls through to the industry word", () => {
  assert.equal(makeTerm({ terminology: { customer: "Patient" }, terminology_overrides: { customer: "  " } })("customer"), "Patient");
});

test("termSentence lowers the first letter unless the word starts with an acronym", () => {
  assert.equal(termSentence(makeTerm({ terminology: { booking: "Reservation" } }))("booking"), "reservation");
  assert.equal(termSentence(makeTerm({ terminology: { job: "HVAC job" } }))("job"), "HVAC job");
  assert.equal(termSentence(makeTerm({}))("bookings"), "appointments");
});
