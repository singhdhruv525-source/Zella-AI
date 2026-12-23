// The discount at creation (owner decision P3): a percent on the plan fee only, entered by the admin creating the
// business. It is saved in basis points with plan_discount_save and read back with business_plan_pricing
// (docs/admin/PRICING_BUILD.md section 7); every amount shown is the server's (NN-6). Pure rules in
// src/admin/planDiscount.js.
//   cd web && node --test tests/planDiscount.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DISCOUNT_NOTE, bpText, discountKey, discountLines, discountSaveText, percentToBp, readPlanPricing } from "../src/admin/planDiscount.js";
import { discountSaveWords } from "../src/plan/planModel.js";

// the dates below are days in one zone: the check must not depend on the machine's time zone (UTC+14 or UTC-11)
import { setViewerZone } from "../src/lib/time.js";
const inNewYork = (fn) => () => { setViewerZone("America/New_York"); try { fn(); } finally { setViewerZone(null); } };

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const pricing = {
  available: true, business_id: "b1", currency: "USD", rounding: "half_up_cents",
  plan: { id: "p1", version: 1, tier: "nova", billing_interval: "monthly" },
  plan_fee: { list_minor: 49900, discount_minor: 4990, amount_minor: 44910, currency: "USD", interval: "monthly" },
  setup_fee: { amount_minor: 34900, currency: "USD" },
  discount: { percent_bp: 1000, applies_to: "plan_fee", entered_at: "2026-12-02T15:00:00Z", entered_by: { id: "u1", email: "admin@example.com" } },
};

test("the percent typed becomes basis points by text, never floating point: 10% = 1000, 12.5% = 1250", () => {
  assert.deepEqual(percentToBp(""), { bp: 0, error: "" });
  assert.deepEqual(percentToBp(" 10 "), { bp: 1000, error: "" });
  assert.deepEqual(percentToBp("12.5"), { bp: 1250, error: "" });
  assert.deepEqual(percentToBp("0.01"), { bp: 1, error: "" });
  assert.deepEqual(percentToBp("33.33"), { bp: 3333, error: "" });
  assert.deepEqual(percentToBp("100"), { bp: 10000, error: "" });
  for (const bad of ["101", "-5", "abc", "10.125", "1e2", "100.01"]) assert.deepEqual(percentToBp(bad), { bp: null, error: "Enter a percent from 0 to 100." }, bad);
  assert.equal(bpText(1000), "10%");
  assert.equal(bpText(1250), "12.5%");
  assert.equal(bpText(1), "0.01%");
  assert.equal(bpText(0), "None");
  assert.equal(bpText(null), "Not set");
});

test("business_plan_pricing: unavailable is null; a malformed answer is an error, never no discount", () => {
  assert.equal(readPlanPricing({ available: false }), null);
  assert.throws(() => readPlanPricing(null), /didn't load/);
  assert.throws(() => readPlanPricing({ available: true, plan_fee: "x" }), /didn't load/);
  assert.equal(readPlanPricing(pricing).discount.percent_bp, 1000);
  assert.equal(readPlanPricing({ ...pricing, plan: null, plan_fee: null, setup_fee: null, discount: null }).discount, null);
  // a missing field is an error, never "None" or "No plan saved yet"; only an explicit null means none
  assert.throws(() => readPlanPricing({ available: true }), /didn't load/);
  for (const k of ["plan", "plan_fee", "setup_fee", "discount"]) {
    const { [k]: _gone, ...rest } = pricing;
    assert.throws(() => readPlanPricing(rest), /didn't load/, k);
  }
});

test("the lines are the server's numbers: list, discount, fee after it, setup fee unchanged, who entered it", inNewYork(() => {
  const rows = Object.fromEntries(discountLines(readPlanPricing(pricing)));
  assert.equal(rows["Plan fee before the discount"], "$499.00/month");
  assert.equal(rows["Discount on the plan fee"], "10%, $49.90 off");
  assert.equal(rows["Plan fee after the discount"], "$449.10/month");
  assert.equal(rows["Setup fee"], "$349.00, not discounted");
  assert.match(rows["Entered by"], /^admin@example\.com, Dec 2, 2026$/);
  // owner decision, 4 Dec 2026: every discount needs an approver (zella_can_approve), and the card says so
  assert.equal(DISCOUNT_NOTE, "Plan fee only, never the setup fee, usage, packs or add ons. Every discount needs approval from an approver (a Zella Voice owner or an admin the owners chose).");
}));

test("no plan saved, no discount entered: each says so in words", () => {
  const none = Object.fromEntries(discountLines(readPlanPricing({ ...pricing, plan: null, plan_fee: null, setup_fee: null, discount: null })));
  assert.equal(none["Plan fee before the discount"], "No plan saved yet");
  assert.equal(none["Plan fee after the discount"], "No plan saved yet");
  assert.equal(none["Discount on the plan fee"], "None");
  assert.equal(none["Entered by"], undefined);
  const yearly = Object.fromEntries(discountLines(readPlanPricing({ ...pricing, plan_fee: { ...pricing.plan_fee, interval: "yearly" } })));
  assert.equal(yearly["Plan fee after the discount"], "$449.10/year");
});

test("the save's answer in words: only saved says saved", () => {
  assert.equal(discountSaveText({ result: "saved" }), "Discount saved.");
  assert.equal(discountSaveText({ result: "duplicate" }), "That discount was already saved.");
  assert.equal(discountSaveText({ result: "unchanged" }), "That discount was already set.");
  assert.equal(discountSaveText({}), "");
  // above 0% it waits for approval: never "Discount saved."
  assert.equal(discountSaveText({ result: "saved", approval: { id: "a1", status: "pending" } }), "Waiting for approval. The discount applies once an approver (a Zella Voice owner or an admin the owners chose) approves it.");

  // CodeRabbit on #227: one mapper. The card uses discountSaveWords (plan/planModel.js); discountSaveText is its text
  const waiting = discountSaveWords({ result: "saved", percent_bp: 500, approval: { id: "a1", status: "pending" }, prices: { discount: null } });
  assert.deepEqual(waiting, { waiting: true, text: "Waiting for approval. The discount applies once an approver (a Zella Voice owner or an admin the owners chose) approves it." });
  // removing a discount is in force at once
  assert.deepEqual(discountSaveWords({ result: "saved", percent_bp: 0, approval: null, prices: { discount: null } }), { waiting: false, text: "Discount saved." });
  for (const a of [{ result: "saved", approval: { status: "pending" } }, { result: "unchanged" }, { result: "duplicate", approval: { status: "declined" } }]) {
    assert.equal(discountSaveText(a), discountSaveWords(a).text);
  }
  assert.match(src("plan/PlanOptions.jsx"), /import \{[^}]*discountSaveWords[^}]*\} from "\.\/planModel\.js"/);
  assert.match(src("plan/planModel.js"), /export \{ discountSaveWords \} from "\.\.\/admin\/planDiscount\.js"/);
});

test("the idempotency key is made once per form and percent: a new percent gets a new key", () => {
  const made = [];
  const next = () => { made.push(`k${made.length}abcdefgh`); return made.at(-1); };
  let held = discountKey(null, 1000, next);
  assert.match(held.key, /^[A-Za-z0-9._:-]{8,100}$/);
  assert.equal(discountKey(held, 1000, next), held);
  held = discountKey(held, 1500, next);
  assert.equal(held.bp, 1500);
  assert.equal(made.length, 2);
});

test("the plan step saves with plan_discount_save in basis points and reads business_plan_pricing; no guessed field", () => {
  const s = src("plan/PlanOptions.jsx");
  assert.match(s, /"plan_discount_save"/);
  assert.match(s, /discountBp/);
  assert.match(s, /idempotencyKey/);
  assert.match(s, /"business_plan_pricing"/);
  assert.match(s, /DISCOUNT_NOTE/);
  assert.doesNotMatch(s, /discount_percent/);
  // the discount's own button is secondary: the step's one primary action is in the summary
  assert.doesNotMatch(s, /owner-primary-button/);
  // the kit's outline button (owner approved mock-up create-plan, 15 Dec 2026)
  assert.match(s, /<Button type="button" variant="outline"[^>]*onClick=\{save\}/);
  // a discount waiting for approval is never called saved
  assert.match(s, /discountSaveWords\(answer\)/);
});

test("the plan review: warning reasons wait while the plan saves, so the audit gets the text shown (review of PR 182)", () => {
  const d = src("plan/PlanDialogs.jsx");
  const dialog = d.slice(d.indexOf("function WarningDialog"));
  const boxes = dialog.match(/<textarea [^>]*>/g) ?? [];
  assert.equal(boxes.length, 1, "one reason box per warning");
  for (const box of boxes) assert.match(box, /disabled=\{busy\}/, "the reason can't change after it was sent");
  // busy comes back off after any answer, a refusal or a lost one included, so the reason is editable again for a retry
  const s = src("PlanStep.jsx");
  const send = s.slice(s.indexOf("async function send("), s.indexOf("function refused("));
  // CodeRabbit on #227: the unlock is a finally, so no early return in the catch can leave the reason locked
  assert.match(send, /setBusy\(true\);[\s\S]*try \{[\s\S]*\} catch \(e\) \{[\s\S]*\} finally \{\s*setBusy\(false\);\s*\}/);
  assert.doesNotMatch(send.slice(send.indexOf("catch (e)"), send.indexOf("finally")), /return/);
});
