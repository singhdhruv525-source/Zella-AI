// The words of the plan change (web/src/lib/planChange.js): every price and amount is the server's, Custom is never
// a plan to pick, only the owner gets actions, and nothing is said as done before the server confirms.
import { test } from "node:test";
import assert from "node:assert/strict";
import { planCards, openChangeView, switchConfirmView, refusedWords, codeResultWords, deliveryWords, validCode, waitingView, tierName, PAYING_WORDS, NO_SUBSCRIPTION, linkSentWords } from "../src/lib/planChange.js";

const Z = "America/New_York";
const opts = (o = {}) => ({ can_change: true, interval: "monthly", custom_from_cents: 249900, period_end: "2027-01-01T05:00:00Z",
  current: { tier: "nova", price_cents: 49900, minutes: 600 },
  plans: [{ tier: "core", price_cents: 23900, minutes: 200, locations: 1 }, { tier: "nova", price_cents: 49900, minutes: 600, locations: 1 }, { tier: "apex", price_cents: 109900, minutes: 1750, locations: 3 }], ...o });

test("the owner's cards: upgrade, switch, current and Custom to talk about, with the server's prices", () => {
  const c = planCards(opts());
  assert.deepEqual(c.map((x) => [x.name, x.price, x.action?.label ?? null]), [
    ["Core", "$239.00 a month", "Switch to Core"], ["Nova", "$499.00 a month", "Current plan"], ["Apex", "$1,099.00 a month", "Upgrade to Apex"],
    ["Custom", "From $2,499.00 a month", "Talk to Zella Voice"]]);
  assert.equal(c[2].facts, "1,750 AI minutes, 3 locations");
  assert.equal(c[1].action.disabled, true);
  assert.equal(c[3].action.kind, "talk");
});

test("not the owner: no change actions, and no amounts when the server sends none", () => {
  const c = planCards(opts({ can_change: false, plans: [{ tier: "core", price_cents: null, minutes: 200 }], current: { tier: "nova", price_cents: null }, custom_from_cents: null }));
  assert.equal(c[0].action, null);
  assert.equal(c[0].price, null);
  assert.equal(c[1].price, null);
});

test("an open change disables the other cards, with the reason", () => {
  const c = planCards(opts({ open: { status: "previewed" } }));
  assert.equal(c[2].action.disabled, true);
  assert.equal(c[2].action.why, "Another plan change is open.");
});

test("an upgrade waiting to be paid: Pay the exact amount, charged to the saved card", () => {
  const v = openChangeView({ direction: "up", status: "previewed", amount_today_minor: 36774, plan: { tier: "apex", price_cents: 109900, billing_interval: "monthly" }, from: { tier: "nova" } }, Z);
  assert.equal(v.payLabel, "Pay $367.74 and upgrade");
  assert.equal(v.amountMinor, 36774);
  assert.match(v.note, /saved card/);
  assert.deepEqual(v.rows[1], ["Then Apex", "$1,099.00 a month"]);
  assert.equal(v.canCancel, true);
});

test("after paying, cancel is gone and the screen says the payment is being taken; Pay now when the bank asks", () => {
  const v = openChangeView({ direction: "up", status: "confirmed", plan: { tier: "apex" }, from: { tier: "nova" } }, Z);
  assert.equal(v.canCancel, false);
  assert.equal(v.text, PAYING_WORDS);
  assert.equal(v.bankText, "");
  assert.match(openChangeView({ direction: "up", status: "confirmed", pay_invoice_id: "i1", plan: { tier: "apex" }, from: { tier: "nova" } }, Z).bankText, /Invoices and payments/);
});

test("a stale amount offers a refresh, never a Pay", () => {
  const v = openChangeView({ direction: "up", status: "expired", plan: { tier: "apex" }, from: { tier: "nova" } }, Z);
  assert.equal(v.refresh, true);
  assert.equal(v.payLabel, undefined);
});

test("a scheduled switch shows its date and can be cancelled before then", () => {
  const v = openChangeView({ direction: "down", status: "scheduled", starts_at: "2027-01-01T05:00:00Z", plan: { tier: "core" }, from: { tier: "nova" } }, Z);
  assert.equal(v.title, "Switching to Core on Jan 1, 2027");
  assert.equal(v.canCancel, true);
  const s = switchConfirmView(planCards(opts())[0], opts(), Z);
  assert.equal(s.confirmLabel, "Switch on Jan 1, 2027");
  assert.deepEqual(s.rows[0], ["Due now", "Nothing"]);
});

test("refusals say what happened and that nothing changed", () => {
  assert.equal(refusedWords(new Error("NOT_ALLOWED")), "Only the owner can change the plan. Nothing changed.");
  assert.match(refusedWords(new Error("AMOUNT_CHANGED")), /Nothing was charged/);
  assert.match(refusedWords(new Error("CUSTOM_IS_QUOTED")), /Talk to Zella Voice/);
  assert.equal(refusedWords(new Error("whatever")), "That didn't work. Nothing changed. Try again.");
});

test("the phone dialog's code words", () => {
  assert.equal(codeResultWords({ result: "wrong", tries_left: 1 }), "That code is wrong. 1 try left.");
  assert.equal(codeResultWords({ result: "wrong", tries_left: 2 }), "That code is wrong. 2 tries left.");
  assert.match(codeResultWords({ result: "locked" }), /owner has been told/);
  assert.match(deliveryWords("dry_run", "text"), /texts are switched off/);
  // queued is handed to the outbox, not yet confirmed sent (CodeAnt on #811)
  assert.equal(deliveryWords("queued", "email"), "The code is on its way by email. It works for 10 minutes.");
  assert.equal(validCode("012345"), true);
  assert.equal(validCode("12345"), false);
  assert.equal(validCode("12a456"), false);
});

test("the waiting card: send again and cancel only while waiting for the owner", () => {
  const w = waitingView({ direction: "up", from_tier: "nova", to_tier: "apex", amount_today_minor: 36774, link_sent_at: "2026-12-13T23:44:00Z", link_sent_by: "Sam Lee", can_send_again: true, can_cancel: true }, Z);
  assert.equal(w.title, "Plan change waiting for payment: Nova to Apex");
  assert.match(w.text, /by Sam Lee\. \$367\.74 due now\./);
  assert.equal(w.sendLabel, "Send link again");
  const t = waitingView({ direction: "up", from_tier: "nova", to_tier: "apex", payment_taking: true }, Z);
  assert.deepEqual([t.canSend, t.canCancel], [false, false]);
  assert.equal(tierName("zzz"), "Unknown plan");
  // no zone given (the Billing tab's minimal wiring): the viewer's own zone, never a dropped time
  assert.match(waitingView({ direction: "up", from_tier: "nova", to_tier: "apex", link_sent_at: "2026-12-13T23:44:00Z", can_send_again: true }, null).text, /^Link sent to the owner Dec 1[34], 2026/);
});

test("CodeAnt on #811: the Billing tab's time zone reaches the plan change, a failed plan list says so with Try again, and closing after a code was sent never says nothing was sent", async () => {
  const { readFileSync } = await import("node:fs");
  const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  const billing = read("business/BillingTab.jsx");
  assert.match(billing, /function PlanAction\(\{ businessId, edit, hasPlan, zone, choose = null \}\)/);
  assert.match(billing, /<PlanChangeAction businessId=\{businessId\} zone=\{zone\} \/>/);
  assert.match(billing, /<PlanAction key=\{businessId\} businessId=\{businessId\} edit=\{edit\} hasPlan=\{hasPlan\} zone=\{zone\} choose=\{choosePlan\} \/>/);
  const dialog = read("business/PlanChangeDialog.jsx");
  assert.match(dialog, /const \[plansError, setPlansError\] = useState\(false\);/);
  assert.match(dialog, /plansError \? <Alert tone="d" title="The plans didn't load">/);
  assert.match(dialog, /guard=\{sent \? SENT_GUARD : null\}/);
  assert.match(dialog, /text: "A code was already sent to the owner\. Closing doesn't take it back, and nothing else changes\."/);
});

test("CodeAnt on #811: the plan options show the subscription's own interval, and dates fall back to the viewer's chosen zone", async () => {
  const { readFileSync } = await import("node:fs");
  const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  const dialog = read("business/PlanChangeDialog.jsx");
  assert.match(dialog, /setBilling\(data\?\.plan\?\.billing_interval === "yearly" \? "yearly" : "monthly"\)/);
  assert.match(dialog, /\{usdCents\(p\[billing\]\?\.price_cents\)\} \{billing === "yearly" \? "a year" : "a month"\}/);
  const lib = read("lib/planChange.js");
  assert.match(lib, /const zone = zoneIn \?\? viewerZone\(\);/);
  assert.doesNotMatch(lib, /Intl\.DateTimeFormat\(\)\.resolvedOptions\(\)/);
});

test("CodeAnt on #811: reopening with a pending code shows the owner that code was sent to, not always the first owner", async () => {
  const { readFileSync } = await import("node:fs");
  const dialog = readFileSync(new URL("../src/business/PlanChangeDialog.jsx", import.meta.url), "utf8");
  assert.match(dialog, /setOwner\(c\?\.owners\?\.find\(\(o\) => o\.user_id === c\?\.verification\?\.owner_user_id\) \?\? c\?\.owners\?\.\[0\] \?\? null\)/);
});

test("CodeAnt on #811: the upgrade's amounts say Plus applicable sales tax (REQ-BIL-36)", () => {
  const v = openChangeView({ status: "previewed", direction: "up", to_tier: "nova", amount_today_minor: 2500, plan: { price_cents: 49900, billing_interval: "monthly" } });
  assert.match(v.note, /Plus applicable sales tax\.$/);
});

test("no active subscription yet: every choice is off, with the reason, never a start that only fails (CodeAnt on #811)", () => {
  const c = planCards(opts({ change_available: false, subscription_active: false }));
  const up = c.find((x) => x.tier === "apex").action;
  assert.equal(up.disabled, true);
  assert.equal(up.why, "Plan changes are available once your subscription is active.");
  assert.equal(c.find((x) => x.tier === "core").action.disabled, true);
  assert.equal(c.find((x) => x.tier === "nova").action.label, "Current plan");
  assert.equal(c.find((x) => x.tier === "custom").action.kind, "talk");
  // an older answer without the field changes nothing
  assert.equal(planCards(opts()).find((x) => x.tier === "apex").action.disabled, false);
  assert.equal(NO_SUBSCRIPTION, "Plan changes are available once your subscription is active.");
});

test("the link's answer is said honestly: queued channels, and those not sent because they are switched off (CodeAnt on #811, NN-11)", () => {
  assert.equal(linkSentWords({ by: ["email", "text"], not_sent: [] }), "Link on its way by email and text.");
  assert.equal(linkSentWords({ by: [], not_sent: ["email", "text"] }), "Link not sent: email and text are switched off, so it was recorded as a test.");
  assert.equal(linkSentWords({ by: ["email"], not_sent: ["text"] }), "Link on its way by email. Not sent by text: switched off.");
  assert.equal(linkSentWords({ by: [], not_sent: [] }), "No link was sent: the owner has no email or phone on file.");
});

test("the phone audit's label says the change was started, not done (NN-11, CodeAnt on #811)", async () => {
  const { readFileSync } = await import("node:fs");
  const cat = JSON.parse(readFileSync(new URL("../supabase/functions/_shared/catalog.json", import.meta.url), "utf8"));
  assert.equal(cat.audit_actions["billing.plan_change_by_phone"], "Started a plan change for the owner by phone");
});
