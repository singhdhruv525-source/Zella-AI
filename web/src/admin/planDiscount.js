// The discount at creation (owner decision P3, docs/admin/OWNER_DECISIONS.md "Pricing"): a percent on the plan fee
// only, never the setup fee, usage, packs or add-ons, entered by the admin creating the business. It is saved in basis
// points with plan_discount_save and read back with business_plan_pricing (docs/admin/PRICING_BUILD.md section 7).
// The database works out every amount and records who entered it (NN-6); these only read the percent typed and show
// the server's answer. Pure: web/tests/planDiscount.test.mjs.

import { moneyText } from "../lib/money.js";

export const DISCOUNT_NOTE = "The discount applies to the plan fee only, never the setup fee, usage, packs or add ons.";
const BAD = "Enter a percent from 0 to 100.";

// "12.5" -> 1250 basis points, read as text so no floating point; "" is no discount
export function percentToBp(text) {
  const t = String(text ?? "").trim();
  if (t === "") return { bp: 0, error: "" };
  const m = /^(\d{1,3})(?:\.(\d{1,2}))?$/.exec(t);
  if (!m) return { bp: null, error: BAD };
  const bp = Number(m[1]) * 100 + Number((m[2] ?? "").padEnd(2, "0"));
  return bp <= 10000 ? { bp, error: "" } : { bp: null, error: BAD };
}

// 1250 -> "12.5%", by integer arithmetic
export function bpText(bp) {
  if (!Number.isSafeInteger(bp) || bp < 0) return "Not set";
  if (bp === 0) return "None";
  const frac = bp % 100;
  return `${(bp - frac) / 100}${frac ? `.${String(frac).padStart(2, "0").replace(/0$/, "")}` : ""}%`;
}
// the percent field's text for a saved discount: 1250 -> "12.5", none -> ""
export const bpInput = (bp) => (Number.isSafeInteger(bp) && bp > 0 ? bpText(bp).replace("%", "") : "");

// business_plan_pricing, checked: null when this server hasn't got it, the answer, or an error (never "no discount")
export function readPlanPricing(answer) {
  if (answer && answer.available === false) return null;
  const obj = (v) => v === null || v === undefined || (typeof v === "object" && !Array.isArray(v));
  if (!answer || typeof answer !== "object" || !obj(answer.plan_fee) || !obj(answer.setup_fee) || !obj(answer.discount)) {
    throw new Error("The plan's pricing didn't load. Try again.");
  }
  return { ...answer, plan: answer.plan ?? null, plan_fee: answer.plan_fee ?? null, setup_fee: answer.setup_fee ?? null, discount: answer.discount ?? null };
}

const per = (interval) => (interval === "yearly" ? " a year" : " a month");
const day = (iso) => {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
};

// [label, value] rows: every number is the server's
export function discountLines(p) {
  const fee = p?.plan_fee, cur = fee?.currency || p?.currency || "USD";
  const money = (m) => moneyText(m, cur);
  const bp = p?.discount?.percent_bp ?? 0;
  const rows = [
    ["Plan fee before the discount", fee ? `${money(fee.list_minor)}${per(fee.interval)}` : "No plan saved yet"],
    ["Discount on the plan fee", bp > 0 && fee && Number.isSafeInteger(fee.discount_minor) ? `${bpText(bp)}, ${money(fee.discount_minor)} off` : bpText(bp)],
    ["Plan fee after the discount", fee ? `${money(fee.amount_minor)}${per(fee.interval)}` : "No plan saved yet"],
    ["Setup fee", p?.setup_fee ? `${moneyText(p.setup_fee.amount_minor, p.setup_fee.currency || cur)}, not discounted` : "No plan saved yet"],
  ];
  const by = p?.discount?.entered_by;
  if (p?.discount && by) rows.push(["Entered by", [by.email || "A Zella Voice admin", day(p.discount.entered_at)].filter(Boolean).join(", ")]);
  return rows;
}

// plan_discount_save's result in words: only "saved" says saved (UX-2)
export function discountSaveText(answer) {
  return { saved: "Discount saved.", duplicate: "That discount was already saved.", unchanged: "That discount was already set." }[answer?.result] ?? "";
}

// The idempotency key: made once per form, and again only when the percent changes (the server refuses a key reused
// with another percent). `held` is { key, bp } or null; `make` returns a new key.
export function discountKey(held, bp, make) {
  if (held && held.bp === bp) return held;
  return { key: make(), bp };
}
