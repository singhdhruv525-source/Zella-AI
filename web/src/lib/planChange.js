// Changing a business's plan (owner decisions, 13 Dec 2026; sql/zella_plan_change_on_effect.sql and
// sql/zella_owner_plan_change.sql; docs/PAYMENTS_ARCHITECTURE.md §6.6b). Words only: every plan, price, amount, date,
// state and "who may act" comes from the server's answer (NN-6, BIZ-7). Never a typed price, never Custom offered, and
// success is said only after the server confirms (UX-2). Tested in web/tests/planChange.test.mjs.
import { usdCents, zonedText } from "./extraLines.js";
import { viewerZone } from "./time.js";

const TIER_NAME = { core: "Core", nova: "Nova", apex: "Apex", custom: "Custom" };
export const tierName = (t) => TIER_NAME[t] ?? "Unknown plan";

export const ONLY_OWNER = "Only the owner can change the plan.";
// the server's change_available is false (no active subscription while payments are on): nothing to start yet
export const NO_SUBSCRIPTION = "Plan changes are available once your subscription is active.";
export const PAYMENTS_OFF_WORDS = "Payments aren't switched on yet, so nothing was changed or charged. This was recorded as a test.";
export const PAYING_WORDS = "The payment is being taken from your saved card. Your plan changes as soon as it goes through.";
export const CARD_WORDS = "Charged to your saved card. Your plan changes as soon as the payment goes through.";

// The server's refusal codes, in words: what happened, whether anything changed, what to do next (UX-10).
const REFUSED = {
  NOT_ALLOWED: "Only the owner can change the plan. Nothing changed.",
  MFA_REQUIRED: "Confirm it's you with your sign in code first. Nothing changed.",
  CUSTOM_IS_QUOTED: "Custom is quoted for each business. Talk to Zella Voice. Nothing changed.",
  SAME_PLAN: "That's already your plan. Nothing changed.",
  SAME_PRICE: "That plan costs the same as yours. Talk to Zella Voice. Nothing changed.",
  TIER_NOT_OFFERED: "That plan isn't offered any more. Nothing changed.",
  NO_ACTIVE_SUBSCRIPTION: "Your plan can be changed once your subscription is active. Nothing changed.",
  CHANGE_OPEN: "Another plan change is already open. Finish or cancel it first. Nothing changed.",
  PLAN_CANCELLING: "Your plan is set to end. Keep your plan first, then switch. Nothing changed.",
  DOWNGRADE_SCHEDULED: "A switch to a smaller plan is already scheduled. Cancel it first. Nothing changed.",
  LINE_CHANGE_OPEN: "A change to an extra location or number is still open. Finish it first. Nothing changed.",
  LOCATION_COUNT_OVER_PLAN: "That plan allows fewer locations than you have open. Close locations first. Nothing changed.",
  AMOUNT_CHANGED: "The amount changed. Check the new amount, then pay. Nothing was charged.",
  PREVIEW_EXPIRED: "The amount is more than 15 minutes old. Get the new amount, then pay. Nothing was charged.",
  AUTO_DEBIT_OFF: "Turn on automatic payment in Invoices and payments first. Nothing was charged.",
  PAYMENT_IN_PROGRESS: "The payment is already being taken, so this can't be cancelled now.",
  CHANGE_IN_PROGRESS: "This switch is being set up with the payment provider. Cancel it once it shows as scheduled.",
  PAYMENTS_NOT_LIVE: "Payments aren't switched on yet. Nothing changed.",
  RELEASE_REFUSED: "The payment provider refused to cancel the switch. Zella Voice has been told. Nothing changed yet.",
  BUSINESS_NOT_AVAILABLE: "This business is paused or closed, so its plan can't change. Nothing changed.",
  NOT_FOUND: "That plan change wasn't found. Nothing changed.",
  // the phone path (admin)
  NAME_NOT_CONFIRMED: "Confirm the caller said the owner's exact full name first.",
  TEXT_NOT_ALLOWED: "This owner doesn't allow texts from Zella Voice. Send the code by email.",
  NO_EMAIL: "This owner has no email address on file.",
  TOO_SOON: "Wait a minute before sending again.",
  TOO_MANY_CODES: "Too many codes were sent for this business in the last hour. Try again later.",
  VERIFICATION_REQUIRED: "Verify the owner again before choosing a plan.",
  LINK_NOT_AVAILABLE: "The link can only be sent while the change waits for the owner.",
  TOO_MANY_LINKS: "The link has been sent 5 times. Cancel the change and start again if the owner still needs it.",
  APP_URL_MISSING: "The app's address isn't set, so no link can be sent. Tell the Zella Voice owner.",
  REASON_REQUIRED: "Write a short reason (at least 5 characters).",
  INVALID_INPUT: "Something in the request isn't valid. Nothing changed.",
};
export function refusedWords(err) {
  const m = String(err?.message ?? err ?? "");
  const k = Object.keys(REFUSED).find((c) => m.includes(c));
  return k ? REFUSED[k] : "That didn't work. Nothing changed. Try again.";
}

// The plan cards on Settings, Plan: one action each, from the server's options (zella_owner_plan_options).
export function planCards(o) {
  if (!o || !Array.isArray(o.plans)) return [];
  const cur = o.current ?? null;
  const per = o.interval === "yearly" ? "a year" : "a month";
  const open = o.open ?? null;
  const cards = o.plans.map((p) => {
    const isCurrent = cur?.tier === p.tier;
    const priced = p.price_cents !== null && p.price_cents !== undefined;
    const up = priced && cur?.price_cents != null && p.price_cents > cur.price_cents;
    let action = null;
    if (isCurrent) action = { kind: "current", label: "Current plan", disabled: true };
    else if (!o.can_change) action = null;
    else if (o.change_available === false) action = { kind: up ? "upgrade" : "switch", label: up ? `Upgrade to ${tierName(p.tier)}` : `Switch to ${tierName(p.tier)}`, disabled: true, why: NO_SUBSCRIPTION };
    else if (open) action = { kind: up ? "upgrade" : "switch", label: up ? `Upgrade to ${tierName(p.tier)}` : `Switch to ${tierName(p.tier)}`, disabled: true, why: "Another plan change is open." };
    else action = { kind: up ? "upgrade" : "switch", label: up ? `Upgrade to ${tierName(p.tier)}` : `Switch to ${tierName(p.tier)}`, disabled: false };
    return { tier: p.tier, name: tierName(p.tier), current: isCurrent, price: priced ? `${usdCents(p.price_cents)} ${per}` : null,
      facts: [p.minutes != null ? `${Number(p.minutes).toLocaleString("en-US")} AI minutes` : null, p.locations != null ? `${p.locations} ${p.locations === 1 ? "location" : "locations"}` : null].filter(Boolean).join(", "),
      action };
  });
  cards.push({ tier: "custom", name: "Custom", current: cur?.tier === "custom", price: null,   // Custom has no price (D-318): only Talk to Zella Voice
    facts: "Quoted for larger businesses", action: { kind: "talk", label: "Talk to Zella Voice", disabled: false } });
  return cards;
}

// The open change, as the owner sees it (zella_owner_plan_change), with the business's own time zone for dates.
export function openChangeView(c, zone) {
  if (!c) return null;
  const to = tierName(c.plan?.tier), from = tierName(c.from?.tier);
  const amount = c.amount_today_minor != null ? usdCents(c.amount_today_minor) : null;
  const starts = c.starts_at ? zonedText(c.starts_at, zone) : "";
  if (c.direction === "down") {
    if (c.status === "scheduled") return { tone: "info", title: `Switching to ${to} on ${starts || "your next renewal"}`, text: `You keep ${from} until then. Nothing is due now and nothing is refunded.`, canCancel: true, cancelLabel: "Keep my plan" };
    return { tone: "info", title: `Switching to ${to}`, text: "It's being set up with the payment provider. Nothing is due now.", canCancel: c.status === "preparing", cancelLabel: "Cancel the switch" };
  }
  if (c.status === "confirmed") {
    return { tone: "info", title: `Upgrading to ${to}`, text: PAYING_WORDS, canCancel: false, payInvoiceId: c.pay_invoice_id ?? null,
      bankText: c.pay_invoice_id ? "Your bank asked to confirm the payment, or the card was declined. Pay the bill in Invoices and payments to finish the upgrade." : "" };
  }
  if (c.status === "preparing") return { tone: "info", title: `Upgrading to ${to}`, text: "Working out the amount due now with the payment provider.", canCancel: true, cancelLabel: "Cancel the change", waiting: true };
  if (c.status === "expired") return { tone: "warn", title: `Upgrading to ${to}`, text: "The amount is more than 15 minutes old.", canCancel: true, cancelLabel: "Cancel the change", refresh: true };
  return { tone: "info", title: `Upgrade to ${to}?`, text: "You pay the difference for the rest of this billing period now.", canCancel: true, cancelLabel: "Cancel the change",
    payLabel: amount ? `Pay ${amount} and upgrade` : null, amountMinor: c.amount_today_minor ?? null, amount,
    rows: [["Due now, for the rest of this billing period", amount ?? "Not available"], [`Then ${to}`, c.plan?.price_cents != null ? `${usdCents(c.plan.price_cents)} ${c.plan?.billing_interval === "yearly" ? "a year" : "a month"}` : "Not available"]],
    note: `${CARD_WORDS} Plus applicable sales tax.` };   // every total shown says so (REQ-BIL-36)
}

// A downgrade's confirm, before it starts: nothing is due, it starts at the period end.
export function switchConfirmView(card, o, zone) {
  const date = o?.period_end ? zonedText(o.period_end, zone) : "";
  return { title: `Switch to ${card.name}?`, sub: "Smaller plans start at the end of your billing period.",
    rows: [["Due now", "Nothing"], [`You keep ${tierName(o?.current?.tier)} until`, date || "Your next renewal"], [`Then ${card.name}`, card.price ?? "Not available"]],
    note: `You can cancel this switch any time before ${date || "then"}.`, confirmLabel: date ? `Switch on ${date}` : "Switch at my next renewal" };
}

// ---- the admin's phone dialog ------------------------------------------------------------------------------------
export const CODE_RESULT = {
  verified: "Verified.",
  wrong: (left) => `That code is wrong. ${left} ${left === 1 ? "try" : "tries"} left.`,
  locked: "Wrong 3 times. The change is stopped and the owner has been told.",
  expired: "The code has expired. Send a new one.",
  used: "This verification was already used.",
  cancelled: "A newer code replaced this one.",
};
export function codeResultWords(r) {
  if (!r) return "";
  const v = CODE_RESULT[r.result];
  return typeof v === "function" ? v(r.tries_left ?? 0) : v ?? "";
}
export function deliveryWords(d, channel) {
  const how = channel === "text" ? "text" : "email";
  return d === "dry_run" ? `No ${how} was sent: ${how === "text" ? "texts are" : "email is"} switched off (recorded as a test).` : `The code is on its way by ${how}. It works for 10 minutes.`;   // queued: handed over, not yet confirmed sent
}
export const validCode = (s) => /^\d{6}$/.test(String(s ?? "").trim());

// Billing's "Plan change waiting for payment" card (zella_admin_plan_change_waiting).
export function waitingView(w, zoneIn) {
  if (!w) return null;
  // the business's zone when the caller has it; else the viewer's own, so the time is never dropped
  const zone = zoneIn ?? viewerZone();
  const from = tierName(w.from_tier), to = tierName(w.to_tier);
  const amount = w.amount_today_minor != null ? usdCents(w.amount_today_minor) : null;
  if (w.direction === "down") return { tone: "info", title: `Switch scheduled: ${from} to ${to}`, text: w.starts_at ? `Starts ${zonedText(w.starts_at, zone)}. Nothing is due now.` : "Nothing is due now.", canSend: false, canCancel: false };
  if (w.payment_taking) return { tone: "info", title: `Plan change being paid: ${from} to ${to}`, text: "The owner confirmed. The payment is being taken from the saved card.", canSend: false, canCancel: false };
  const sent = w.link_sent_at ? `Link sent to the owner ${zonedText(w.link_sent_at, zone, { time: true })}${w.link_sent_by ? ` by ${w.link_sent_by}` : ""}.` : "The link hasn't been sent yet.";
  return { tone: "warn", title: `Plan change waiting for payment: ${from} to ${to}`, text: `${sent}${amount ? ` ${amount} due now.` : ""}`,
    canSend: Boolean(w.can_send_again), canCancel: Boolean(w.can_cancel), sendLabel: w.link_sent_at ? "Send link again" : "Send payment link" };
}

// The phone link's answer (zella_admin_plan_change_send_link): only channels queued for sending are "on its way"; a
// channel switched off is said as not sent (NN-11, CodeAnt on #811).
export function linkSentWords(r) {
  const by = r?.by ?? [], not = r?.not_sent ?? [];
  const list = (a) => a.join(" and ");
  if (!by.length && !not.length) return "No link was sent: the owner has no email or phone on file.";
  if (!by.length) return `Link not sent: ${list(not)} ${not.length > 1 ? "are" : "is"} switched off, so it was recorded as a test.`;
  return `Link on its way by ${list(by)}.${not.length ? ` Not sent by ${list(not)}: switched off.` : ""}`;
}
