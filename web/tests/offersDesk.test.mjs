// The Offers desk (owner-approved mock-up, 2 Dec 2026; owner decisions O1, O6, A5 to A8): Running now, Coming up and
// Ended; cards with the value in big type, reach and a claims bar; one action per state; New offer with every amount
// blank and a coupon code typed or generated; turning one code off; who used it; the honest payments-off line. Pure
// rules in src/admin/offersDesk.js.
//   cd web && node --test tests/offersDesk.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  CODE_ALPHABET, PAYMENTS_OFF_OFFERS, WHO, blankNewOffer, claimsBar, codeCheck, codeSwitchBody, generateCode, newOfferErrors, newOfferPayload,
  offerGroups, offerValue, stateAction, stateWord, usedRows, whenText,
} from "../src/admin/offersDesk.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const NOW = new Date("2026-12-02T15:00:00Z");
const o = (x) => ({ id: "o", name: "Offer", status: "active", discount: { kind: "percent", percent_off_bp: 2000, amount_off_minor: null, currency: "usd" },
  duration: "repeating", duration_months: 3, starts_at: "2026-11-01T05:00:00Z", ends_at: "2026-12-31T05:00:00Z", max_redemptions: 500, claims: 128, ...x });

test("offers fall into Running now, Coming up and Ended", () => {
  const g = offerGroups([o({ id: "a" }), o({ id: "p", status: "paused" }), o({ id: "s", status: "scheduled" }), o({ id: "d", status: "draft" }),
    o({ id: "w", status: "pending_approval" }), o({ id: "e", status: "expired" }), o({ id: "x", status: "archived" })]);
  assert.deepEqual(g.now.map((x) => x.id), ["a", "p"]);
  assert.deepEqual(g.next.map((x) => x.id), ["w", "s", "d"]);
  assert.deepEqual(g.ended.map((x) => x.id), ["e", "x"]);
});

test("the value in big type, from basis points or cents, on the plan fee only", () => {
  assert.deepEqual(offerValue(o({})), { big: "20% off", on: "the plan fee for 3 months" });
  assert.deepEqual(offerValue(o({ discount: { kind: "fixed", percent_off_bp: null, amount_off_minor: 10000, currency: "usd" }, duration: "once" })), { big: "$100.00 off", on: "the next plan fee" });
  assert.deepEqual(offerValue(o({ duration: "forever" })), { big: "20% off", on: "the plan fee while they stay" });
  assert.deepEqual(offerValue({ summary: "10% off once" }), { big: "10% off once", on: "" });
  assert.deepEqual(offerValue({}), { big: "No terms yet", on: "" });
});

test("each state has a word and a time line", () => {
  assert.equal(stateWord("active"), "Live");
  assert.equal(stateWord("pending_approval"), "Waiting for approval");
  assert.equal(stateWord("expired"), "Ended");
  assert.equal(whenText(o({}), NOW), "Ends Dec 31, in 29 days");
  assert.equal(whenText(o({ ends_at: null }), NOW), "No end date");
  assert.equal(whenText(o({ status: "scheduled", starts_at: "2027-01-05T05:00:00Z" }), NOW), "Starts Jan 5, 2027");
  assert.equal(whenText(o({ status: "draft", starts_at: null }), NOW), "No dates yet");
  assert.equal(whenText(o({ status: "expired", ends_at: "2026-03-01T05:00:00Z" }), NOW), "Ended Mar 1, 2026");
  assert.equal(whenText(o({ status: "paused" }), NOW), "Paused");
});

test("the claims bar: a share of the total limit, or no total limit, with thousands separators", () => {
  assert.deepEqual(claimsBar(o({ claims: 1284, max_redemptions: 1500 })), { text: "1,284 of 1,500 claimed", percent: 85 });
  assert.deepEqual(claimsBar(o({ claims: 7, max_redemptions: null })), { text: "7 claimed, no total limit", percent: 0 });
  assert.deepEqual(claimsBar(o({ claims: 900, max_redemptions: 500 })), { text: "900 of 500 claimed", percent: 100 });
});

test("one action per state, only to who may do it", () => {
  const owner = { isOwner: true, canManage: true };
  assert.deepEqual(stateAction(o({ status: "draft" }), owner), { action: "submit", label: "Submit" });
  assert.deepEqual(stateAction(o({ status: "active" }), owner), { action: "pause", label: "Pause offer", confirm: true });
  assert.deepEqual(stateAction(o({ status: "active" }), { isOwner: false, canManage: true }), { action: "pause", label: "Pause offer", confirm: true });
  assert.deepEqual(stateAction(o({ status: "scheduled" }), owner), { action: "pause", label: "Pause offer", confirm: true });
  assert.deepEqual(stateAction(o({ status: "paused" }), owner), { action: "resume", label: "Resume" });
  assert.equal(stateAction(o({ status: "paused" }), { isOwner: false, canManage: true }), null);
  assert.deepEqual(stateAction(o({ status: "pending_approval" }), { ...owner, ownSubmission: false }), { action: "approve", label: "Approve", confirm: true });
  assert.equal(stateAction(o({ status: "pending_approval" }), { ...owner, ownSubmission: true }), null);
  assert.deepEqual(stateAction(o({ status: "expired" }), owner), { action: "copy", label: "Copy as new" });
  assert.equal(stateAction(o({ status: "archived" }), owner), null);
  assert.equal(stateAction(o({ status: "draft" }), { isOwner: false, canManage: true }), null);
});

test("a new offer starts with every amount blank and nothing chosen (BIZ-7)", () => {
  const f = blankNewOffer();
  for (const k of ["name", "code", "amount", "months", "who", "start", "end", "per", "total"]) assert.equal(f[k], "", k);
  assert.equal(f.coupon, true);
  assert.deepEqual(newOfferErrors(f, []), ["a name", "a checked code", "a percent from 0.01 to 100", "how many months", "who can use it", "uses per business"]);
});

test("codes: 4 to 20 letters, numbers or hyphens, any case, checked against codes in use (A6)", () => {
  assert.deepEqual(codeCheck("ab", []), { ok: false, code: "AB", msg: "Use 4 to 20 letters, numbers or hyphens." });
  assert.deepEqual(codeCheck(" thanks20 ", ["THANKS20"]), { ok: false, code: "THANKS20", msg: "THANKS20 is already used by another offer. Try another." });
  assert.deepEqual(codeCheck("spring-26", ["THANKS20"]), { ok: true, code: "SPRING-26", msg: "SPRING-26 is free to use. Create checks it again." });
});

test("a generated code is 10 characters without 0, O, 1, I or L, and never one in use", () => {
  assert.equal(CODE_ALPHABET.includes("O") || CODE_ALPHABET.includes("0") || CODE_ALPHABET.includes("1") || CODE_ALPHABET.includes("I") || CODE_ALPHABET.includes("L"), false);
  let i = 0;
  const seq = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1];
  const rand = () => seq[i++] / CODE_ALPHABET.length;
  const first = CODE_ALPHABET[0].repeat(10);
  const c = generateCode(rand, [first]);
  assert.equal(c, CODE_ALPHABET[1].repeat(10));
  assert.match(generateCode(Math.random, []), /^[A-Z2-9]{10}$/);
});

test("the payload: plan fee terms, the who rule, dates in the chosen zone, the code, no type the owner didn't choose", () => {
  const f = { ...blankNewOffer(), name: " Spring thank you ", code: "thanks26", codeOk: "THANKS26", kind: "percent", amount: "12.5", months: "3",
    who: "small", start: "2026-12-05", end: "2026-12-30", per: "1", total: "" };
  assert.deepEqual(newOfferErrors(f, []), []);
  assert.deepEqual(newOfferPayload(f), {
    name: "Spring thank you", description: "", internal_note: "", offer_type: "promo_code", discount_kind: "percent", percent_off_bp: 1250,
    amount_off_cents: null, currency: "usd", duration: "repeating", duration_months: 3, timezone: "America/New_York",
    start_local: "2026-12-05T00:00", end_local: "2026-12-30T23:59", max_redemptions: "", max_per_business: "1", code: "THANKS26",
    code_case_sensitive: false, stackable: false, channels: ["dashboard"], eligibility: { match: "all", rules: [{ field: "business_size", values: ["small"] }] },
  });
  const once = newOfferPayload({ ...f, coupon: false, kind: "fixed", amount: "100", months: "1", who: "everyone", start: "", end: "", total: "500" });
  assert.equal(once.offer_type, "fixed_discount");
  assert.equal(once.amount_off_cents, 10000);
  assert.equal(once.duration, "once");
  assert.equal(once.duration_months, null);
  assert.equal(once.code, "");
  assert.deepEqual(once.eligibility, { match: "all", rules: [] });
  assert.deepEqual(WHO.map((w) => w[0]), ["everyone", "small", "medium", "large", "new", "yearly"]);
  assert.deepEqual(newOfferErrors({ ...f, codeOk: "OTHER" }, []), ["a checked code"]);
  assert.deepEqual(newOfferErrors({ ...f, end: "2026-12-01" }, []), ["an end date after the start"]);
  assert.deepEqual(newOfferErrors({ ...f, kind: "percent", amount: "101" }, []), ["a percent from 0.01 to 100"]);
});

test("turning one code off needs a reason of 5 to 500 characters; on is the owner's", () => {
  assert.equal(codeSwitchBody("o1", false, "abc"), null);
  assert.deepEqual(codeSwitchBody("o1", false, " Leaked on a forum "), { offerId: "o1", enabled: false, note: "Leaked on a forum" });
  assert.deepEqual(codeSwitchBody("o1", true, ""), { offerId: "o1", enabled: true });
});

test("who used it: business, how, when and an honest charge line while payments are off", () => {
  const rows = usedRows({ payments: "off", rows: [
    { redemption_id: "r1", business_name: "Blue Fern Salon", status: "pending", source: "code", claimed_at: "2026-11-20T15:00:00Z", charged: false },
    { redemption_id: "r2", business_name: "Glow Studio", status: "confirmed", source: "admin", claimed_at: "2026-11-18T15:00:00Z", charged: true, discount_charged: { amount_minor: 4990, currency: "USD" } },
  ] });
  assert.deepEqual(rows.map((r) => [r.name, r.how, r.when, r.state]), [
    ["Blue Fern Salon", "Entered the code", "Nov 20, 2026", "Recorded, not taken off any charge"],
    ["Glow Studio", "Given by Zella Voice", "Nov 18, 2026", "Recorded, not taken off any charge"],
  ]);
  const on = usedRows({ payments: "on", rows: [{ redemption_id: "r2", business_name: "Glow Studio", status: "confirmed", source: "dashboard", claimed_at: "2026-11-18T15:00:00Z", charged: true, discount_charged: { amount_minor: 4990, currency: "USD" } }] });
  assert.equal(on[0].state, "$49.90 taken off a charge");
});

test("the honest line, and the four places that claimed a discount was applied are gone", () => {
  assert.equal(PAYMENTS_OFF_OFFERS, "Payments are off. Claims are recorded, but no offer is taken off any charge yet.");
  const o2 = src("OffersPage.jsx"), b = src("BusinessOffers.jsx");
  assert.doesNotMatch(o2, /applied by the payment provider/);
  assert.doesNotMatch(o2, /It waits for the business's next payment/);
  assert.doesNotMatch(o2, /"Discount given"/);
  assert.doesNotMatch(b, /is applied when your next payment goes through/);
  assert.doesNotMatch(b, /`Applied \$\{/);
});

test("Copy uses a click only and falls back to selecting the text", () => {
  const s = src("admin/OffersDesk.jsx");
  assert.match(s, /navigator\.clipboard/);
  assert.match(s, /selectNodeContents/);
  assert.match(s, /Selected\. Press Ctrl\+C to copy\./);
  assert.match(s, /callOwnerFunction\("offer_claims_page"/);
  assert.match(s, /callOwnerFunction\("offer_code_switch"/);
});

// merge of PR #173 into PR #177 (3 Dec 2026): the review fixes of PR #172 in the card layout
import { PAYMENTS_ON_OFFERS, PAYMENTS_UNKNOWN_OFFERS, chargesNote, offerFromDetail, paymentsOffersLine } from "../src/admin/offersDesk.js";

test("payments on, off or unknown: unknown says it isn't available, never off", () => {
  assert.equal(paymentsOffersLine("on"), PAYMENTS_ON_OFFERS);
  assert.equal(paymentsOffersLine("off"), PAYMENTS_OFF_OFFERS);
  assert.equal(paymentsOffersLine("unknown"), PAYMENTS_UNKNOWN_OFFERS);
  assert.equal(paymentsOffersLine(undefined), PAYMENTS_UNKNOWN_OFFERS);
  assert.doesNotMatch(PAYMENTS_UNKNOWN_OFFERS, /are off|are on/);
  assert.equal(chargesNote("off"), "Payments are off");
  assert.equal(chargesNote("unknown"), "Payments status unavailable");
  const d = src("admin/OffersDesk.jsx"), o = src("OffersPage.jsx");
  assert.match(d, /export function PaymentsNote\(\{ state \}\)/);
  assert.match(d, /chargesNote\(payments\)/);
  assert.doesNotMatch(o, /PaymentsNote on=/);
  assert.match(o, /<PaymentsNote state=\{payments\} \/>/);
});

test("an offer opened by id that isn't loaded is read by id: loading or unavailable, never a placeholder's fields", () => {
  assert.equal(offerFromDetail(null), null);
  assert.equal(offerFromDetail({ offer: null }), null);
  const row = offerFromDetail({ offer: { id: "o1", name: "Spring", status: "active", problems: null },
    redemptions: [{ status: "pending" }, { status: "confirmed" }, { status: "cancelled" }, { status: "reversed" }] });
  assert.deepEqual([row.id, row.name, row.claims, row.problems], ["o1", "Spring", 2, []]);
  const o = src("OffersPage.jsx");
  assert.doesNotMatch(o, /\{ id: openId \}\)/);
  assert.match(o, /rpc\("zella_offer_detail", \{ p_id: openId \}\)/);
  assert.match(o, /This offer isn't available/);
  assert.match(o, /Loading the offer…/);
});

test("offers past 1,000: Previous and Next under the cards", () => {
  const o = src("OffersPage.jsx");
  assert.match(o, /<OfferCards offers=\{all\}[^\n]*\n\s*\{views && \(/);
  assert.match(o, /onClick=\{\(\) => setView\(views\.previous\)\}>Previous</);
});

// review 6176095590: Go back in the claim dialog closes the way Escape does, so a typed reason opens the guard first
test("the claim dialog's Go back goes through the unsaved guard and waits while saving", () => {
  const s = readFileSync(new URL("../src/OffersPage.jsx", import.meta.url), "utf8");
  const claim = s.slice(s.indexOf("function ClaimDialog"));
  assert.match(claim, /<CloseButton disabled=\{busy\}>Go back<\/CloseButton>/);
  assert.doesNotMatch(claim.slice(0, claim.indexOf("</Popup>")), /onClick=\{onClose\} disabled=\{busy\}>Go back/);
});
