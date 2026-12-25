// Pure: the server's answers for an invoice or a pack, in the glass checkout's terms (unit tested in web/tests).

// The server's invoice as the checkout's payment state: paid only from our record (invoice.paid applied).
// Auto pay's words (owner, 27 Nov 2026): honest about email while billing emails are held (email_live off)
export function autopayWords(emailLive, card = "this card") {
  // the switch says only what will happen (owner, 27 Nov 2026)
  void emailLive;
  return { onText: `We'll charge ${card} on each renewal date.`, offText: "You'll pay each bill yourself." };
}

// Auto pay off (owner, 5 Dec 2026, D-137 and D-218; wording, owner, 8 Dec 2026): the next period can be paid from 7 days
// before the renewal date (the D-218 early checkout, "Pay for next month"; #702 ships only with or after it, so this never
// shows before paying early works), and the AI receptionist and automations pause on the renewal date while it is unpaid ("pause" everywhere, main,
// 5 Dec 2026, BRD-4). interval: the plan's billing_interval; a period is named only when it is known.
// While paused, calls are forwarded to the business's own phone, its fallback number (D-76, sql/zella_payment_stop_calls.sql;
// D-126 makes one mandatory), the same words as the CRM banner (paymentStop.js, BRD-4). The no fallback number words
// show only when the server says there's none; zella_payment_stop_state doesn't say that today, so they never show here
// (lead's review of #702). The rule lives in the database; these words state it.
const CALLS = "Calls go to your own phone.";
const KEEP_ON = "your AI receptionist and automations";
const NO_BILL = "Your bill will appear under Invoices shortly.";
const PERIOD = { monthly: "your next month", yearly: "your next year" };
const payEarly = (interval, when) => `You can pay for ${PERIOD[interval] ?? "your plan"} from 7 days before ${when}.`;
export function autopayOffRule(interval) {
  return `${payEarly(interval, "your renewal date")} If it isn't paid by your renewal date, ${KEEP_ON} pause until it is. While they're paused, calls go to your own phone.`;
}

// The paused alert in "How you pay" (lead's review of #702): for EVERY reason the server's payment stop gives
// (zella_payment_stop_state: renewal_unpaid with Auto pay off, D-137; past_due or older paused_nonpayment when a charge
// failed, D-142), whatever the Auto pay switch shows. "Paused" only from the server (NN-6, UX-1); "pay" only with a listed
// bill (UX-10). stop: the server's answer, or null when not known (then nothing is claimed).
// billListed (CodeAnt review chat on #702): a bill is listed under Invoices but can't be paid here (payments not live), so
// the sentence about the bill is left out: never "will appear" (it's there), never "pay" (no Pay now).
// billUncollectible (CodeAnt round 12): the listed bill is uncollectible, so it can't be paid on screen. The owner's own
// words (D-202): support works it through with the business, promising no outcome (never that support takes the payment
// or turns service back on; CodeAnt on #702). Pay to resume for such a bill (D-220) comes with its payments PR.
const UNCOLLECTIBLE = "This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you.";
export function stopAlert(stop, { hasOpenBill, billListed = false, billUncollectible = false }) {
  // a failed read ({ unknown: true } from #682's loadPaymentStop, or null) claims nothing
  if (stop?.unknown || stop?.paused !== true) return null;
  const tail = (pay) => (hasOpenBill ? ` ${pay}` : billUncollectible ? ` ${UNCOLLECTIBLE}` : billListed ? "" : ` ${NO_BILL}`);
  if (stop.reason === "renewal_unpaid") {
    return `Your bill wasn't paid by your renewal date, so ${KEEP_ON} are paused. ${CALLS}${tail("Pay the bill under Invoices to turn them back on.")}`;
  }
  if (stop.reason === "past_due" || stop.reason === "paused_nonpayment") {
    return `Your payment didn't go through, so ${KEEP_ON} are paused. ${CALLS}${tail("Pay the bill or update your card to turn them back on.")}`;
  }
  // an older backend without a reason: never say a payment failed when nothing may have been charged (NN-11)
  return `Your AI receptionist and automations are paused until your plan bill is paid. ${CALLS}${tail("Pay the bill under Invoices to turn them back on.")}`;
}

// The open plan bill as the Invoices list shows it: "payable" (Pay now is there), "listed" (open or failed with an amount
// due, but not payable here, e.g. payments not live), "uncollectible" (below) or "none" (CodeAnt review chat on #702).
// "uncollectible" (CodeAnt round 12): Stripe marked the bill uncollectible; it is listed ("Unpaid") with an amount due,
// but zella_owner_invoices never makes it payable.
export function openBillState(invoices) {
  const due = (invoices ?? []).filter((i) => Number(i?.amount_due_minor) > 0);
  const open = due.filter((i) => ["open", "payment_failed"].includes(i?.status));
  if (open.some((i) => i.payable === true)) return "payable";
  if (open.length) return "listed";
  return due.some((i) => i?.status === "uncollectible") ? "uncollectible" : "none";
}

// "How you pay" with Auto pay off (main's ruling on #702, 5 Dec 2026). kind: paused (the alert, any server reason),
// pastdue (the server's subscription status says past due: the text replaces the lead, whatever the browser's date),
// passed (text replaces the lead), ahead (text follows "Your plan renews on <date>."), none. The browser's date only says
// whether the renewal date is ahead or has passed; it never decides paused or past due (lead's review).
export function autopayOffView({ stop, status, periodEnd, now, hasOpenBill, billListed = false, interval }) {
  if (stop?.paused === true) return { kind: "paused", text: null, alert: stopAlert(stop, { hasOpenBill, billListed }) };
  // a listed bill that can't be paid here: what is true, without "will appear" or "pay" (CodeAnt review chat on #702)
  const listedOnly = !hasOpenBill && billListed;
  // past due with Auto pay off: nothing was charged, so no failed-card alert shows; this says what to do (UX-10)
  if (status === "past_due") return { kind: "pastdue", alert: null, text: listedOnly ? "Your bill is past due." : hasOpenBill ? `Your bill is past due. Pay it under Invoices to keep ${KEEP_ON} on.` : "Your bill is past due. It will appear under Invoices shortly." };
  const end = Date.parse(periodEnd ?? "");
  if (!Number.isFinite(end)) return { kind: "none", alert: null, text: null };
  if (end <= now) {
    return { kind: "passed", alert: null, text: listedOnly ? "Your renewal date has passed and your bill isn't paid yet." : hasOpenBill
      ? `Your renewal date has passed and your bill isn't paid yet. Pay it under Invoices to keep ${KEEP_ON} on.`
      : `Your renewal date has passed. ${NO_BILL.replace("Your bill", "Your new bill")}${stop?.paused === false ? " Nothing is paused." : ""}` };
  }
  return { kind: "ahead", alert: null, text: listedOnly ? null : hasOpenBill ? `Pay your bill by then to keep ${KEEP_ON} on.` : payEarly(interval, "then") };
}

// The plan's renewal date shows for every paid plan status (CodeAnt review chat on #702): active, past_due, renewal_due
// (the business clock's 3 days before the renewal), older paused_nonpayment rows and grace_period (the old daily policy
// job's step after 7 days past due, still unpaid, which the server stops as past_due; CodeAnt on #702). Trial or pending
// plans have no confirmed payment yet, so the page says the date appears once one is (UX-1, NN-11).
const RENEWAL_STATUSES = ["active", "past_due", "renewal_due", "paused_nonpayment", "grace_period"];
export function hasRenewalDate(sub) {
  return Boolean(sub?.current_period_end) && RENEWAL_STATUSES.includes(sub?.status);
}

// Past due (the server's status) and not paused, with Auto pay on or not known: "was" once the renewal date has gone by,
// "renews" for a bill past due inside the period, never "We'll charge" the card that failed (CodeAnt review chat on #702).
// The browser's date only says ahead or passed; it never decides past due.
export function pastDueLead({ periodEnd, now }) {
  const end = Date.parse(periodEnd ?? "");
  if (!Number.isFinite(end)) return "none";
  return end <= now ? "was" : "renews";
}

// One more read of the server's payment stop while the panel is open (CodeAnt round 5 on #702): an answer replaces the
// last one; a failed read (null, or { unknown: true }) keeps the last answer and marks it stale, never "not paused" (UX-1, NN-6). Never known
// stays not known (null), but a failed read is always said (stale), so the panel offers Try again.
// #682's loadPaymentStop answers a failed read with { unknown: true }: a failed read here too (reviewer, 9 Dec 2026).
export function refreshedStop(prev, next) {
  if (next && typeof next === "object" && !next.unknown) return { stop: next, stale: false };
  // a failed first read: still nothing claimed, but the panel says it couldn't check (Impeccable Design Review on #702)
  return { stop: prev ?? null, stale: true };
}

// One read of the server's stop at a time, never a request dropped (CodeAnt on #702, 6 Dec): a read asked for while one
// is in flight is queued, and the requests made meanwhile become exactly one more read. The answer of a read that a
// newer request overtook is never handed on, so an answer from before an Auto pay change can't be shown after it. A
// failed read hands on null (refreshedStop then keeps the last answer, marked stale). Returns refresh(load?, onResult?),
// which resolves once the queue is empty; what is passed in is used from the next read on (the page's latest).
export function stopReader(load, { onResult, onBusy } = {}) {
  let running = null, again = false, latest = load, show = onResult;
  async function run() {
    onBusy?.(true);
    try {
      do {
        again = false;
        const next = await (async () => latest())().catch(() => null);   // started at once; a throw is a failed read
        if (!again) show?.(next);
      } while (again);
    } finally { running = null; onBusy?.(false); }
  }
  return function refresh(nextLoad, nextShow) {
    if (nextLoad) latest = nextLoad;
    if (nextShow) show = nextShow;
    if (running) { again = true; return running; }
    running = run();
    return running;
  };
}

// The Billing overview's "Next payment" line (review round 3): with Auto pay unknown (its lookup failed) only the amount
// and the date, never "off" or a deadline. With Auto pay off the deadline is the renewal date, already said in the lead
// (the date once, UX writer, 5 Dec 2026). pastDue (the server's subscription status, never the browser's date): the
// renewal date has gone by, so no line at all, never a deadline or a passed date; the lead or the alert says what to do
// (CodeAnt on #702, UX-1).
export function nextPaymentLine({ amount, date, apKnown, apOn, pastDue = false }) {
  if (pastDue) return null;
  if (apKnown && !apOn) return `Next payment: ${amount}. Auto pay is off, so pay it by your renewal date.`;
  const head = `Next payment: ${amount} on ${date}.`;
  return apKnown ? `${head} Auto pay is on.` : head;
}

// billing-api's card_summary answer (review round 4): { card: null } is "no card"; a missing answer, or one without
// card, is an error the page shows (never read as "no card" or "your saved card"). The card is its brand, last four
// digits and, when the server gives both, the month and year it ends (D-379): an older server gives no end date, so
// exp_month and exp_year are then undefined, never an error. Nothing else of the answer is passed on.
export function cardSummaryFrom(r) {
  if (!r || typeof r !== "object" || !("card" in r)) throw Object.assign(new Error("We couldn't load your saved card."), { code: "BAD_RESPONSE" });
  const c = r.card;
  if (!c || typeof c !== "object") return null;
  const m = c.exp_month, y = c.exp_year;
  const dated = Number.isInteger(m) && m >= 1 && m <= 12 && Number.isInteger(y) && y >= 2000 && y <= 2199;
  return dated ? { brand: c.brand, last4: c.last4, exp_month: m, exp_year: y } : { brand: c.brand, last4: c.last4 };
}

// The address of Stripe's card page from card_update_start (review round 4): an https address (Stripe's page) or a
// path on this site (the local stand in); anything else is an error, so the button comes back with a message.
export function portalUrlFrom(r) {
  if (typeof r?.url !== "string" || !/^(https:\/\/|\/(?!\/))[^\s"'<>]+$/.test(r.url)) throw Object.assign(new Error("We couldn't open Stripe's card page. Please try again."), { code: "BAD_RESPONSE" });
  return r.url;
}

export function invoiceAsPayment(inv) {
  if (inv?.status === "paid") return { status: "confirmed" };
  // Stripe already has a payment for it (a reload, another tab, Auto pay at the same moment): confirming, never Pay again
  if (inv?.processing === true) return { status: "waiting", reason: "processing" };
  if (inv?.payable === true) return { status: "waiting", reason: "checkout_not_started", checkout_available: true };
  return { status: "waiting", reason: "payments_not_connected", checkout_available: false };
}

import { savedCardDecline } from "./declines.js";

// A pack purchase as the checkout's answer: granted is the only "confirmed"; a failure the owner can finish in Stripe's
// form stops the wait with its kind.
export function packAnswer(purchase) {
  if (purchase?.status === "granted") return { payment: { status: "confirmed" } };
  if (purchase?.status === "failed") {
    if (purchase.can_act && purchase.failure_reason === "authentication_required") return { payment: { status: "waiting" }, stopped: "needs_action" };
    // the saved card declined: why, in Stripe's decline code's words (insufficient funds, a code that is wrong; a lost or
    // stolen card reads as a generic decline)
    if (purchase.can_act) { const d = savedCardDecline(purchase.failure_reason); return { payment: { status: "waiting" }, stopped: "card_declined", stoppedWords: `${d.title}. ${d.body}` }; }
    return { payment: { status: "waiting" }, stopped: "no_card" };
  }
  // cancelled: a final answer, never "processing" (review round 3); Try again buys it again as a new purchase
  if (purchase?.status === "cancelled") return { payment: { status: "waiting" }, stopped: "pack_cancelled" };
  // only a pending purchase is still being paid; a missing or unknown answer is an error for the page to show (review
  // round 4), never "processing"
  if (purchase?.status === "pending") return { payment: { status: "waiting", reason: "processing" } };
  throw Object.assign(new Error("The server's answer about this purchase was missing."), { code: "BAD_RESPONSE" });
}
