// The discount at creation (owner decision P3, docs/admin/OWNER_DECISIONS.md "Pricing"): a percent on the plan fee
// only, never the setup fee, usage, packs or add-ons, entered by the admin creating the business. It is saved in basis
// points with plan_discount_save and read back with business_plan_pricing (docs/admin/PRICING_BUILD.md section 7).
// The database works out every amount and records who entered it (NN-6); these only read the percent typed and show
// the server's answer. Pure: web/tests/planDiscount.test.mjs.

import { moneyText } from "../lib/money.js";
import { viewerZone } from "../lib/time.js";

// owner decision, 4 Dec 2026: every discount needs an approver (zella_can_approve)
export const DISCOUNT_NOTE = "Plan fee only, never the setup fee, usage, packs or add ons. Every discount needs approval from an approver (a Zella Voice owner or an admin the owners chose).";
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
  // every field must be in the answer: null is a real "none" (no plan saved, no discount), a missing one is an error
  const obj = (v) => v === null || (typeof v === "object" && !Array.isArray(v));
  const FIELDS = ["plan", "plan_fee", "setup_fee", "discount"];
  if (!answer || typeof answer !== "object" || Array.isArray(answer) || !FIELDS.every((k) => k in answer && obj(answer[k]))) {
    throw new Error("The plan's pricing didn't load. Try again.");
  }
  return answer;
}

const per = (interval) => (interval === "yearly" ? "/year" : "/month");
const day = (iso) => {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", year: "numeric" });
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

// plan_discount_save's answer in words: every discount above 0% waits for an approver (zella_can_approve), and
// is never called saved while it waits (UX-2). A retry (duplicate) or an unchanged answer names the approval of the
// discount it refers to (sql/zella_plan_step_guard.sql): waiting stays waiting; declined, withdrawn or expired is said
// so; saved words only when the answer's prices show that very percent in force (CodeRabbit on #227).
const NOT_APPROVED = { declined: "That discount was declined. The discount in force is shown below.",
  withdrawn: "That discount request was withdrawn. The discount in force is shown below.",
  expired: "That discount request expired. The discount in force is shown below." };
export function discountSaveWords(answer) {
  const status = answer?.approval?.status;
  if (status === "pending") return { waiting: true, text: "Waiting for approval. The discount applies once an approver (a Zella Voice owner or an admin the owners chose) approves it." };
  if (Object.hasOwn(NOT_APPROVED, String(status))) return { waiting: false, text: NOT_APPROVED[status] };
  // an answer that names its percent and the prices in force: saved only when they agree
  if (Number.isSafeInteger(answer?.percent_bp) && answer?.prices && typeof answer.prices === "object"
      && (answer.prices.discount?.percent_bp ?? 0) !== answer.percent_bp) {
    return { waiting: false, text: "That discount isn't in force yet. Reload to see whether it is waiting for approval." };
  }
  const text = { saved: "Discount saved.", duplicate: "That discount was already saved.", unchanged: "That discount was already set." }[answer?.result] ?? "";
  return { waiting: false, text };
}

// the same words as text only (older callers); one mapper, discountSaveWords
export const discountSaveText = (answer) => discountSaveWords(answer).text;

// The idempotency key: made once per form, and again only when the percent changes (the server refuses a key reused
// with another percent). `held` is { key, bp } or null; `make` returns a new key.
export function discountKey(held, bp, make) {
  if (held && held.bp === bp) return held;
  return { key: make(), bp };
}

// zella_admin_plan_save's answer in words. `saved` is true only when a plan version is in force: a Custom price is a
// request (pending_approval, no version) until an approver approves it, and an unknown answer is never called saved.
// A Custom price waiting for approval (zella_admin_plan_get pending_request), in words; "" when none
export function pendingRequestText(info) {
  const r = info?.pending_request;
  if (!r || typeof r !== "object" || !r.id) return "";
  const v = r.values ?? {};
  const price = Number.isSafeInteger(v.price_cents) ? `${moneyText(v.price_cents, "USD")} ${v.billing_interval === "yearly" ? "a year" : "a month"}` : "an amount not shown";
  const d = new Date(r.requested_at);
  const when = Number.isNaN(d.getTime()) ? "" : ` on ${d.toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", year: "numeric" })}`;
  return `A Custom price of ${price}, asked for by ${r.requested_by?.email || "an admin"}${when}, is waiting for approval.`;
}
// a new Custom price replaces the one waiting only once the admin confirmed it (owner decision, 4 Dec 2026)
export const replaceNeeded = (info, values) => values?.tier === "custom" && Boolean(info?.pending_request?.id);
// the acknowledgements sent: the warnings' reasons, plus the confirmed request's id when the admin confirmed replacing it
export function planAcknowledgements(reasons, info, confirmed) {
  const out = { ...(reasons ?? {}) };
  if (confirmed && info?.pending_request?.id) out.replace_pending_request = info.pending_request.id;
  return out;
}

export function planSaveResult(data) {
  const v = Number.isSafeInteger(data?.version) ? data.version : null;
  const waiting = { saved: false, text: "Sent for approval. This Custom price isn't in force until an approver approves it, so the owner can't be invited yet." };
  if (data?.result === "pending_approval") {
    return data.withdrawn_request_id ? { saved: false, text: `${waiting.text} It replaces the Custom price that was waiting.` } : waiting;
  }
  if (data?.result === "duplicate" && data.request_id) {
    if (data.status === "approved") return { saved: true, text: "This Custom price was already approved." };
    if (data.status === "pending") return waiting;
    return { saved: false, text: "This Custom price request was already sent. Reload to see where it stands." };
  }
  if (data?.result === "duplicate" && v !== null) return { saved: true, text: `Version ${v} was already saved.` };
  if (v !== null) return { saved: true, text: `Saved as version ${v}. The owner can now be invited.${data.withdrawn_request_id ? " The Custom price that was waiting was withdrawn." : ""}` };
  return { saved: false, text: "We couldn't confirm the save. Reload and check before trying again." };
}
