// The discount at creation (owner decision P3, docs/admin/OWNER_DECISIONS.md "Pricing"): a percent on the plan fee
// only, never the setup fee, usage, packs or add-ons, entered by the admin creating the business. The database works
// out the amount and records who entered it (NN-6); these only read the percent typed and show the server's answer.
// Pure: web/tests/planDiscount.test.mjs.

import { moneyText } from "../lib/money.js";

export const DISCOUNT_NOTE = "Usage, packs and add ons are never discounted.";
const BAD = "Enter a percent from 0 to 100.";

// "" is no discount; 0 to 100 with up to 2 decimals, read as text so "12.5" stays 12.5
export function readDiscountInput(text) {
  const t = String(text ?? "").trim();
  if (t === "") return { value: 0, error: "" };
  if (!/^\d{1,3}(\.\d{1,2})?$/.test(t)) return { value: null, error: BAD };
  const value = Number(t);
  return value <= 100 ? { value, error: "" } : { value: null, error: BAD };
}

const per = (interval) => (interval === "yearly" ? " a year" : " a month");
const fee = (minor, interval) => (Number.isSafeInteger(minor) ? `${moneyText(minor, "USD")}${per(interval)}` : "Not set");

// [label, value] rows for the plan step. `server` is the discount the server's check returned for these values
// ({ percent, plan_fee_minor, plan_fee_after_minor }); only an answer for the percent and fee on screen counts.
export function discountLines({ percent, priceMinor, setupMinor, interval, server }) {
  const known = typeof percent === "number" && Number.isFinite(percent);
  const matches = server && known && server.percent === percent && server.plan_fee_minor === priceMinor && Number.isSafeInteger(server.plan_fee_after_minor);
  const after = !known || !Number.isSafeInteger(priceMinor) ? "Not set"
    : percent === 0 ? fee(priceMinor, interval)
    : matches ? fee(server.plan_fee_after_minor, interval) : "Worked out by the server when checked";
  return [
    ["Plan fee before the discount", fee(priceMinor, interval)],
    ["Discount on the plan fee", !known ? "Not set" : percent === 0 ? "None" : `${percent}%`],
    ["Plan fee after the discount", after],
    ["Setup fee", Number.isSafeInteger(setupMinor) ? `${moneyText(setupMinor, "USD")}, not discounted` : "Not set"],
  ];
}
