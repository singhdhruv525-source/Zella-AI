// The Offers desk (owner-approved mock-up, 2 Dec 2026; owner decisions O1, O6, A5 to A8): Running now, Coming up and
// Ended; cards with the value in big type, reach and a claims bar; one action per state; New offer with every amount
// blank and a coupon code typed or generated; turning one code off; who used it; the honest payments-off line. Pure
// rules in src/admin/offersDesk.js.
//   cd web && node --test tests/offersDesk.test.mjs
// The dates below are written for UTC; pin it so the test reads the same on every machine.
process.env.TZ = "UTC";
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

test("offer dates are the offer's own calendar dates, in its time zone, wherever the viewer is", () => {
  // 11:59 pm on Dec 31 in New York is already Jan 1 in UTC (this test's clock)
  assert.equal(whenText(o({ status: "expired", ends_at: "2027-01-01T04:59:00Z", timezone: "America/New_York" }), NOW), "Ended Dec 31, 2026");
  assert.equal(whenText(o({ status: "scheduled", starts_at: "2026-12-05T08:00:00Z", timezone: "America/Los_Angeles" }), NOW), "Starts Dec 5, 2026");
  assert.equal(whenText(o({ status: "scheduled", starts_at: "2026-12-05T02:00:00Z", timezone: "America/Los_Angeles" }), NOW), "Starts Dec 4, 2026");
  // an unknown zone falls back to the viewer's clock rather than failing
  assert.equal(whenText(o({ status: "scheduled", starts_at: "2027-01-05T05:00:00Z", timezone: "Not/AZone" }), NOW), "Starts Jan 5, 2027");
});

test("an offer read by id without its claims list shows the claims as unavailable, never zero (UX-1)", () => {
  assert.equal(offerFromDetail({ offer: { id: "o1" } }).claims, null);
  assert.equal(offerFromDetail({ offer: { id: "o1" }, redemptions: "x" }).claims, null);
  assert.equal(offerFromDetail({ offer: { id: "o1" }, redemptions: [] }).claims, 0);
  assert.equal(offerFromDetail({ offer: { id: "o1" }, redemptions: [{ status: "pending" }, { status: "cancelled" }] }).claims, 1);
  assert.deepEqual(claimsBar(o({ claims: null, max_redemptions: 500 })), { text: "Claims count unavailable", percent: 0 });
  assert.match(src("admin/OffersDesk.jsx"), /row\.claims == null \? "Not available"/);
});

test("the claims bar: a share of the total limit, or no total limit, with thousands separators", () => {
  assert.deepEqual(claimsBar(o({ claims: 1284, max_redemptions: 1500 })), { text: "1,284 of 1,500 claimed", percent: 85 });
  assert.deepEqual(claimsBar(o({ claims: 7, max_redemptions: null })), { text: "7 claimed, no total limit", percent: 0 });
  assert.deepEqual(claimsBar(o({ claims: 900, max_redemptions: 500 })), { text: "900 of 500 claimed", percent: 100 });
});

test("one action per state, only to who may do it", () => {
  const owner = { isOwner: true, canManage: true };
  assert.deepEqual(stateAction(o({ status: "draft" }), owner), { action: "submit", label: "Submit", confirm: true });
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
  assert.equal(codeCheck("spring-26", ["THANKS20"]).ok, true);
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
    ["Glow Studio", "Given by Zella Voice", "Nov 18, 2026", "$49.90 taken off a charge"],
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
  const d = src("admin/OffersDesk.jsx"), o = src("admin/plansKit/OffersTabs.jsx");
  assert.match(d, /chargesNote\(payments\)/);
  // the Offers tab's line says on or off only when the server said so; otherwise it isn't shown
  assert.match(o, /payments === "on" \? "Payments are on\.[^"]*" : payments === "off" \? "Payments are off\.[^"]*" : "Whether payments are on isn't shown\./);
});

test("an offer opened by id that isn't loaded is read by id: loading or unavailable, never a placeholder's fields", () => {
  assert.equal(offerFromDetail(null), null);
  assert.equal(offerFromDetail({ offer: null }), null);
  const row = offerFromDetail({ offer: { id: "o1", name: "Spring", status: "active", problems: null },
    redemptions: [{ status: "pending" }, { status: "confirmed" }, { status: "cancelled" }, { status: "reversed" }] });
  assert.deepEqual([row.id, row.name, row.claims, row.problems], ["o1", "Spring", 2, []]);
  const o = src("admin/plansKit/OffersTabs.jsx");
  assert.match(o, /rpc\("zella_offer_detail", \{ p_id: id \}\)/);
  assert.match(o, /const o = offerFromDetail\(d\);/);
  assert.match(o, /This offer isn't available/);
  assert.match(o, /<StateView state="loading" \/>/);
});

test("offers past 1,000: Previous and Next under the cards", () => {
  const o = src("admin/plansKit/OffersTabs.jsx");
  assert.match(o, /\{views && \(\s*<span/);
  assert.match(o, /onClick=\{\(\) => onView\(views\.previous\)\}>Previous</);
});

// PR 177 review fixes
import { claimsPage, codeEnabled, confirmText, copyStart } from "../src/admin/offersDesk.js";

test("Submit asks first, with its own words; each confirmation says what its own action does", () => {
  assert.deepEqual(stateAction({ status: "draft" }, { isOwner: true }), { action: "submit", label: "Submit", confirm: true });
  assert.equal(confirmText("submit", { needs_approval_now: true }), "The terms are then locked and a Zella Voice owner has to approve it.");
  assert.equal(confirmText("submit", { needs_approval_now: false }), "The terms are then locked. It goes live at its start time.");
  assert.match(confirmText("submit", {}), /^The terms are then locked\. If it needs approval/);
  assert.doesNotMatch(confirmText("submit", {}), /approves the offer/);
  assert.match(confirmText("approve"), /approves the offer/);
  assert.match(confirmText("pause"), /New claims stop/);
  const d = src("admin/OffersDesk.jsx");
  // the confirmation runs the action captured when it opened, and closes if the offer's action changed since
  assert.match(d, /ask\?\.action === action\?\.action/);
  assert.match(d, /run\(open\)/);
  assert.match(d, /confirmText\(open\.action, row\)/);
});

test("a code check covers only the offers on this page; Create checks every offer", () => {
  assert.deepEqual(codeCheck("spring-26", ["THANKS20"]), { ok: true, code: "SPRING-26", msg: "No offer on this page uses SPRING-26. Create checks every offer." });
});

test("a claim's history keeps its charge evidence whatever payments are now", () => {
  const rows = usedRows({ payments: "off", rows: [
    { redemption_id: "r2", business_name: "Glow Studio", source: "admin", claimed_at: "2026-11-18T15:00:00Z", charged: true, discount_charged: { amount_minor: 4990, currency: "USD" } },
    { redemption_id: "r3", business_name: "Oak Dental", source: "code", claimed_at: "2026-11-18T15:00:00Z", charged: true, discount_charged: { amount_minor: "x", currency: "USD" } },
  ] });
  assert.equal(rows[0].state, "$49.90 taken off a charge");
  assert.equal(rows[1].state, "Recorded, not taken off any charge");
});

test("a coupon code's state is the server's: on, off, or unknown when it didn't say", () => {
  assert.equal(codeEnabled({ code_enabled: true }), true);
  assert.equal(codeEnabled({ code_enabled: false }), false);
  assert.equal(codeEnabled({}), null);
  assert.equal(codeEnabled({ code_disabled_at: null }), null);
  const d = src("admin/OffersDesk.jsx");
  assert.match(d, /useState\(codeEnabled\(row\)\)/);
  assert.match(d, /on === null/);
  assert.doesNotMatch(d, /row\.code_enabled !== false/);
});

test("who used it: a claims answer without a rows list or a total is an error, never zero", () => {
  assert.equal(claimsPage({}), null);
  assert.equal(claimsPage({ rows: [] }), null);
  assert.equal(claimsPage({ rows: "x", total: 0 }), null);
  assert.equal(claimsPage(null), null);
  assert.deepEqual(claimsPage({ rows: [], total: 0 }), { rows: [], total: 0 });
  assert.match(src("admin/OffersDesk.jsx"), /claimsPage\(a\)/);
});

test("Copy as new carries the terms, never the old code or dates", () => {
  const s = copyStart({ name: "Spring", code: "SPRING26", discount_kind: "fixed", amount_off_cents: 4990, duration: "repeating", duration_months: 3,
    eligibility: { match: "all", rules: [{ field: "business_size", values: ["small"] }] }, max_per_business: 1, max_redemptions: 500,
    starts_at: "2026-03-01T05:00:00Z", ends_at: "2026-04-01T05:00:00Z", timezone: "America/Chicago" });
  assert.deepEqual(s, { name: "Spring (copy)", coupon: true, kind: "fixed", amount: "49.90", months: "3", who: "small", per: "1", total: "500", timezone: "America/Chicago" });
  const p = copyStart({ name: "Ten", discount_kind: "percent", percent_off_bp: 1250, duration: "once", eligibility: { match: "all", rules: [] }, max_per_business: 2, max_redemptions: null });
  assert.deepEqual(p, { name: "Ten (copy)", coupon: false, kind: "percent", amount: "12.5", months: "1", who: "everyone", per: "2", total: "" });
  // what the form can't hold starts blank, so nothing is chosen for the owner
  const f = copyStart({ name: "Odd", discount_kind: "percent", percent_off_bp: 500, duration: "forever", eligibility: { match: "any", rules: [{ field: "x", values: ["y"] }] } });
  assert.deepEqual(f, { name: "Odd (copy)", coupon: false, kind: "percent", amount: "5", months: "", who: "", per: "", total: "" });
  assert.match(src("admin/plansKit/OffersTabs.jsx"), /setCopyFrom\(copyStart\(o\)\)/);
});

test("Offers page: a draft survives a tab change; the detail follows a hero action; focus moves on open and back", () => {
  const page = src("admin/plansKit/PlansOffersPage.jsx"), o = src("admin/plansKit/OffersTabs.jsx"), detail = src("OffersPage.jsx");
  // the Offers tab stays mounted (hidden) on other tabs while a new offer is written, so what was typed is still there
  assert.match(page, /\(tab === "offers" \|\| newOffer\) && \(\s*<div hidden=\{tab !== "offers"\}><OffersTab/);
  assert.doesNotMatch(page, /setNewOffer\(false\);\s*window\.history/);
  // a hero action refreshes the lower detail too, without remounting it
  assert.match(o, /refresh=\{detailTick\}/);
  assert.match(detail, /useEffect\(\(\) => \{ load\(\); \}, \[load, refresh\]\)/);
  assert.match(o, /onChanged=\{\(\) => \{ onChanged\(\); setDetailTick\(/);
  // focus: the offer's heading on open, the card it was opened from (or the first card) on Back
  assert.match(o, /useEffect\(\(\) => \{ head\.current\?\.focus\(\); \}, \[\]\);/);
  assert.match(o, /data-offer-open=\{o\.id\}/);
  assert.match(o, /backTo\.current = openId; onOpen\(null\)/);
  // an offer opened by id is read by id even when the list failed
  assert.match(o, /if \(isListed\) return undefined;/);
});

test("Offers page: an offer opened while a draft is open shows; the draft stays mounted and comes back", () => {
  const o = src("admin/plansKit/OffersTabs.jsx");
  assert.match(o, /<div hidden=\{Boolean\(openId\)\}>\s*<NewOfferForm/);
  assert.match(o, /if \(openId\) \{\s*return \(\s*<>\s*\{draft\}/);
  // Copy as new never replaces a draft that is still open
  assert.match(o, /onCopy=\{\(o\) => \(draft \? setSaid\(/);
});

test("Offers page: reads that were overtaken never overwrite newer ones; an action refreshes what it changed", () => {
  const o = src("OffersPage.jsx"), k = src("admin/plansKit/OffersTabs.jsx");
  // the detail keeps only the newest read (an older reply after an action's own refresh is dropped)
  assert.match(o, /const mine = \+\+reads\.current;/);
  assert.match(o, /if \(mine !== reads\.current\) return;/);
  // an offer opened by id (Automation) is read again after a change, newest read only, the last answer kept meanwhile
  assert.match(k, /const mine = \+\+reads\.current;/);
  assert.match(k, /\[id, isListed, tick\]/);
  assert.match(k, /setTick\(\(n\) => n \+ 1\)/);
  // a claim given, canceled or reversed below reloads the hero's claims card
  assert.match(k, /refresh=\{claimsTick\}/);
  const d = src("admin/OffersDesk.jsx");
  assert.match(d, /<WhoUsed offerId=\{row\.id\} refresh=\{refresh\} \/>/);
  assert.match(d, /\[offerId, page, refresh, key\]/);
  // the coupon switch follows a refreshed row, and a detail read older than a switch never undoes it
  assert.match(d, /if \(seenCode !== row\.code_enabled\) \{/);
  assert.match(d, /if \(!live \|\| !gate\.current\(seq\)\) return;/);
  // Back can't leave the review while the create is saving
  assert.match(d, /onClick=\{\(\) => setStep\("form"\)\} disabled=\{busy\}/);
});

import { readGate } from "../src/admin/offersDesk.js";

test("a coupon state from a detail read that started before a refresh or a switch is never applied", () => {
  const g = readGate();
  const early = g.start();          // the detail read starts
  g.bump();                         // Refresh brings a newer row (or the owner switches the code)
  assert.equal(g.current(early), false);   // the delayed answer arrives: ignored
  const late = g.start();
  assert.equal(g.current(late), true);
  const d = src("admin/OffersDesk.jsx");
  assert.match(d, /gate\.bump\(\)/);
  assert.match(d, /if \(!live \|\| !gate\.current\(seq\)\) return;/);
});

test("after a claim changes, the claims card reloads at once and never shows the old list as current", () => {
  const o = src("OffersPage.jsx"), d = src("admin/OffersDesk.jsx");
  // the claims card is told before the detail's own reads finish
  assert.match(o, /onChanged\(\);[^\n]*\n\s*await load\(\);/);
  // the card keys its answer to the offer, page and refresh it was read for: anything older reads as loading
  assert.match(d, /const data = got\.key === key \? got\.value : undefined;/);
});

// review 6176095590: Go back in the claim dialog closes the way Escape does, so a typed reason opens the guard first
test("the claim dialog's Go back goes through the unsaved guard and waits while saving", () => {
  const s = readFileSync(new URL("../src/OffersPage.jsx", import.meta.url), "utf8");
  const claim = s.slice(s.indexOf("function ClaimDialog"));
  assert.match(claim, /<CloseButton disabled=\{busy\}>Go back<\/CloseButton>/);
  assert.doesNotMatch(claim.slice(0, claim.indexOf("</Popup>")), /onClick=\{onClose\} disabled=\{busy\}>Go back/);
});
