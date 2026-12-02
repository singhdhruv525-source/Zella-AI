// The discount at creation (owner decision P3): a percent on the plan fee only, entered by the admin creating the
// business. The amount is the server's answer (NN-6); the page only shows it. Pure rules in src/admin/planDiscount.js.
//   cd web && node --test tests/planDiscount.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DISCOUNT_NOTE, discountLines, readDiscountInput } from "../src/admin/planDiscount.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("the percent: empty is no discount, 0 to 100 with up to 2 decimals, anything else says what to fix", () => {
  assert.deepEqual(readDiscountInput(""), { value: 0, error: "" });
  assert.deepEqual(readDiscountInput(" 10 "), { value: 10, error: "" });
  assert.deepEqual(readDiscountInput("12.5"), { value: 12.5, error: "" });
  assert.deepEqual(readDiscountInput("100"), { value: 100, error: "" });
  for (const bad of ["101", "-5", "abc", "10.125", "1e2", "100.01"]) {
    const r = readDiscountInput(bad);
    assert.equal(r.value, null, bad);
    assert.equal(r.error, "Enter a percent from 0 to 100.", bad);
  }
});

test("before and after: the fee after the discount is the server's answer, never worked out here", () => {
  const server = { percent: 10, plan_fee_minor: 49900, plan_fee_after_minor: 44910 };
  const rows = Object.fromEntries(discountLines({ percent: 10, priceMinor: 49900, setupMinor: 34900, interval: "monthly", server }));
  assert.equal(rows["Plan fee before the discount"], "$499.00 a month");
  assert.equal(rows["Discount on the plan fee"], "10%");
  assert.equal(rows["Plan fee after the discount"], "$449.10 a month");
  assert.equal(rows["Setup fee"], "$349.00, not discounted");
  assert.equal(DISCOUNT_NOTE, "Usage, packs and add ons are never discounted.");
});

test("no server answer yet, or one for another percent: it says so, never a number of its own", () => {
  const waiting = Object.fromEntries(discountLines({ percent: 10, priceMinor: 49900, setupMinor: 34900, interval: "monthly", server: null }));
  assert.equal(waiting["Plan fee after the discount"], "Worked out by the server when checked");
  const old = Object.fromEntries(discountLines({ percent: 15, priceMinor: 49900, setupMinor: 0, interval: "yearly", server: { percent: 10, plan_fee_minor: 49900, plan_fee_after_minor: 44910 } }));
  assert.equal(old["Plan fee after the discount"], "Worked out by the server when checked");
  assert.equal(old["Plan fee before the discount"], "$499.00 a year");
  assert.equal(old["Setup fee"], "$0.00, not discounted");
  const none = Object.fromEntries(discountLines({ percent: 0, priceMinor: 49900, setupMinor: 0, interval: "monthly", server: null }));
  assert.equal(none["Discount on the plan fee"], "None");
  assert.equal(none["Plan fee after the discount"], "$499.00 a month");
  const bad = Object.fromEntries(discountLines({ percent: null, priceMinor: Number.NaN, setupMinor: 0, interval: "monthly", server: null }));
  assert.equal(bad["Plan fee before the discount"], "Not set");
  assert.equal(bad["Discount on the plan fee"], "Not set");
});

test("the plan step sends the percent to the server's field and shows the server's answer", () => {
  const s = src("PlanStep.jsx");
  assert.match(s, /discount_percent/);
  assert.match(s, /Discount on the plan fee/);
  assert.match(s, /DISCOUNT_NOTE/);
  assert.match(s, /discountLines\(/);
});
