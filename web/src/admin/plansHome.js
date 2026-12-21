// The Plans home (admin redesign, the owner-approved Plans and offers mock-up of 2 Dec 2026): "Waiting for you" from
// the approvers' queue (approvals_page, owner decision R1, docs/admin/PLANS_OFFERS_BACKEND.md), the four big numbers,
// the plan cards in their identity tints, the plan detail's rail and its businesses, and the owner's Approvers list.
// The database decides who may approve (NN-6); these only put its answers in words. Every amount is the server's
// integer minor units through lib/money.js (BIL-7). No cost or margin is ever read here (O3). Pure:
// web/tests/plansHome.test.mjs.

import { amountText, moneyText } from "../lib/money.js";
import { TIERS, tierLabel } from "../lib/tiers.js";
import { bpText } from "./planDiscount.js";
import { planFacts } from "./priceList.js";
import { viewerZone } from "../lib/time.js";

const count = (n) => n.toLocaleString("en-US");
const day = (iso) => {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", year: "numeric" });
};
const isAmount = (m) => m && typeof m === "object" && Number.isSafeInteger(m.amount_minor);

export const APPROVERS_MISSING = "Waiting for an approver. Add one in Approvers.";

// ---- the approvers' queue

// null: this server hasn't got approvals_page; otherwise the page, or an error (never "nothing waiting")
export function readApprovalsPage(answer) {
  if (answer && answer.available === false) return null;
  if (!answer || typeof answer !== "object" || !Array.isArray(answer.rows)) throw new Error("The approvals didn't load. Try again.");
  return { ...answer, can_approve: answer.can_approve === true };
}

function discountBig(d) {
  if (Number.isSafeInteger(d?.percent_bp) && d.percent_bp > 0) return `${bpText(d.percent_bp)} off`;
  if (Number.isSafeInteger(d?.amount_off_minor)) return `${moneyText(d.amount_off_minor, d.currency || "USD")} off`;
  return "Discount";
}

// the first card not passed (skipped with Next, or just decided), found by request id, never by an index into rows
// that a refresh may have changed
export function nextWaiting(items, passed = []) {
  const index = (items ?? []).findIndex((i) => !passed.includes(i.id));
  return { item: index < 0 ? null : items[index], index };
}

// One card per waiting request. `ctx.isOwner` and `ctx.approvers` (other approvers known) let the owner's own request
// say what it needs; Approve and Decline only where the server said can_decide, never on "mine".
export function waitingCards(page, ctx = {}) {
  const canApprove = page?.can_approve === true;
  return (page?.rows ?? []).map((r) => {
    const d = r.detail ?? {};
    const custom = r.kind === "custom_plan";
    const cur = d.currency || "USD";
    const per = d.billing_interval === "yearly" ? " a year" : " a month";
    const big = custom ? (Number.isSafeInteger(d.price_cents) ? `${moneyText(d.price_cents, cur)}${per}` : "Custom price") : discountBig(d);
    const line = custom
      ? `Custom plan${Number.isSafeInteger(d.setup_fee_cents) ? `, setup fee ${moneyText(d.setup_fee_cents, cur)}` : ""}. Nothing is saved until it's approved.`
      : "On the plan fee only. The fee stays at list price until it's approved.";
    const by = [r.requested_by?.email ? `Asked by ${r.requested_by.email}` : "Asked by a Zella Voice admin", day(r.requested_at)].filter(Boolean).join(" on ");
    const canDecide = r.can_decide === true && r.mine !== true;
    let note = "";
    if (r.mine === true) note = ctx.isOwner && ctx.approvers === 0 ? APPROVERS_MISSING : "You asked for this, so another approver decides it.";
    else if (!canDecide) note = canApprove ? "You can't decide this one." : "Only an approver can decide this.";
    return {
      id: r.id, type: custom ? "custom_plan" : "discount", businessId: r.business_id, business: r.business_name || "A business",
      kind: custom ? "Custom price" : d.source === "offer" ? "Offer claim above 10%" : "Setup discount above 10%",
      big, line, by: `${by}.`, canDecide, note, percent: custom ? "" : big.replace(/ off$/, ""),
    };
  });
}

// the server's answer to a decision, in the past tense; nothing when it didn't say
export function decideText(answer, card) {
  const s = answer?.status;
  if (card?.type === "custom_plan") {
    if (s === "approved") return `Approved. ${card.business}'s Custom price is saved${Number.isSafeInteger(answer.version) ? ` as plan version ${answer.version}` : ""}.`;
    if (s === "declined") return `Declined. ${card.business} has no new Custom price.`;
    return "";
  }
  // approved is recorded, not charged: neither a setup discount nor an offer reaches a Stripe charge yet
  // (docs/admin/OFFERS_BACKEND_MAP.md section 5), so one message for both says so (NN-11)
  if (s === "approved") return `Approved. The ${card.percent} discount on ${card.business}'s plan fee is recorded but is not currently taken off Stripe charges.`;
  if (s === "declined") return `Declined. ${card.business}'s plan fee stays at list price.`;
  return "";
}

const REFUSED = {
  SECOND_PERSON_REQUIRED: "Someone else has to decide this: nobody approves their own request.",
  APPROVER_ONLY: "Only an approver can decide this.",
  NOT_PENDING: "This was already decided or has expired.",
  APPROVAL_EXPIRED: "This request passed its deadline, so it can't be approved. It can still be declined.",
  NOT_INSTALLED: "Approvals aren't on this server yet.",
  OWNER_ONLY: "Only a Zella Voice owner can do this.",
  MFA_REQUIRED: "Sign in again with your second step first.",
  NOT_FOUND: "This request no longer exists.",
  // zella_admin_custom_plan_decide (sql/zella_plan_step_guard.sql)
  CHECKOUT_IN_PROGRESS: "A Stripe payment for this business is still in progress, so its plan can't change yet. Try again once it finishes or expires.",
  CUSTOM_REASON_REQUIRED: "These terms are now below the Custom minimum, so approving them needs a written reason. Write it below, then approve again.",
  STRIPE_PLAN_MANAGED: "This business now pays through Stripe, so its plan changes only through Stripe.",
};
// a refusal changed nothing; a lost answer may or may not have saved
export function decideRefusal(e) {
  const raw = `${e?.code ?? ""} ${e?.message ?? ""}`.trim();
  const key = Object.keys(REFUSED).find((k) => raw.includes(k));
  if (key) return `${REFUSED[key]} Nothing was changed.`;
  if (e?.status === 401 || e?.status === 403 || /NOT_ALLOWED|not allowed/i.test(raw)) return "Your role can't decide this. Nothing was changed.";
  if (typeof e?.status === "number" && e.status < 500) return `${raw.trim().replace(/\.$/, "") || "That didn't go through"}. Nothing was changed.`;
  return "We couldn't confirm it. It may or may not have been saved. Refresh and check before trying again.";
}

// the approver's written reason (owner, 4 Dec 2026, option A): the field shows only once the server refused an approval
// for want of one (CUSTOM_REASON_REQUIRED); 5 to 500 characters once trimmed, as the database checks
export function reasonNeeded(e) {
  return `${e?.code ?? ""} ${e?.message ?? ""}`.includes("CUSTOM_REASON_REQUIRED");
}
// the approver's reason field after a refusal that needs a reason: kept for the same request, empty for another one
// (the queue moved on meanwhile), so a reason is never recorded under a request it wasn't written for (CodeRabbit on #227)
export function reasonPromptFor(state, id) {
  if (state?.reasonFor === id) return state;
  return { reasonFor: id, reason: "", reasonError: "" };
}

export function approvalReasonError(text) {
  const t = String(text ?? "").trim();
  // counted in characters, as the database's length() counts them, never UTF-16 units (CodeAnt on #227)
  const n = [...t].length;
  if (n < 5) return "Write a reason of at least 5 characters.";
  if (n > 500) return "Keep the reason to 500 characters.";
  return "";
}

// ---- the four big numbers

export function bigNumbers(pricingPage, approvals, report) {
  const t = pricingPage?.totals ?? {};
  const n = (v) => (Number.isSafeInteger(v) ? count(v) : "Not shown");
  const v = report?.monthly_value_at_list;
  return [
    { label: "Businesses on a plan", value: n(t.with_plan), note: Number.isSafeInteger(t.no_plan) ? `${count(t.no_plan)} have no plan yet` : "" },
    { label: "Discounts a month", value: isAmount(v) ? amountText(v, { whole: true }) : "Not shown", note: report?.label || "" },
    { label: "Waiting for you", value: n(approvals?.total), note: "Discounts above 10% and Custom prices", need: Number(approvals?.total) > 0 },
    { label: "Differ from the price list", value: n(t.differs), note: "Saved before prices were locked" },
  ];
}

// ---- plan cards

const ORDER = TIERS.map(([k]) => k);
export function planCards(catalog, totals, ctx = {}) {
  const plans = [...(catalog?.plans ?? [])].sort((a, b) => (ORDER.indexOf(a.tier) + 1 || 99) - (ORDER.indexOf(b.tier) + 1 || 99));
  const waiting = (ctx.approvals?.rows ?? []);
  return plans.map((p) => {
    const from = Boolean(p.priced_per_business);
    // Custom has no price (D-318): each business's is agreed; the catalogue's stored figure is never shown
    const price = from ? "Agreed per business" : isAmount(p.monthly) ? amountText(p.monthly, { whole: true }) : "Not set";
    const n = totals?.by_tier?.[p.tier];
    const countText = Number.isSafeInteger(n) ? `${count(n)} ${n === 1 ? "business" : "businesses"}` : "Count not shown";
    const flags = [];
    const customWaiting = p.tier === "custom" ? waiting.filter((r) => r.kind === "custom_plan").length : 0;
    if (customWaiting) flags.push({ text: `${customWaiting} ${customWaiting === 1 ? "price" : "prices"} waiting`, need: true });
    const name = p.name || tierLabel(p.tier);
    return {
      tier: p.tier, name, from, price, count: countText,
      yearly: !from && isAmount(p.yearly) ? `${amountText(p.yearly, { whole: true })} a year` : "",
      setup: !from && isAmount(p.setup_fee) ? amountText(p.setup_fee, { whole: true }) : "",
      flags, aria: from ? `${name}, price agreed per business, ${countText}` : `${name}, ${price} a month, ${countText}`,
    };
  });
}

export function planDetailNav(catalog, tier) {
  const notBuilt = planFacts(catalog, tier, "limits").filter((r) => r.notBuilt).length;
  return [
    { key: "overview", label: "Overview", hint: "" },
    { key: "included", label: "What's included", hint: "" },
    { key: "limits", label: "Limits", hint: notBuilt ? `${notBuilt} not built yet` : "" },
    { key: "businesses", label: "Businesses", hint: "" },
  ];
}

const initialsOf = (s) => String(s ?? "").split(/\s+/).filter((w) => /^[A-Z]/.test(w)).map((w) => w[0]).slice(0, 2).join("") || "?";

// plans_page (business view) for one plan: an answer without a rows list is an error, never "no business" (UX-1)
export function readPlanBusinesses(answer) {
  if (!answer || typeof answer !== "object" || !Array.isArray(answer.rows)) throw new Error("The businesses didn't load. Try again.");
  return answer;
}

// plans_page rows (business view) with their `pricing`: the fee after the discount in force; a waiting discount shows
// the list price (NN-11), never the discounted fee
export function planBusinessRows(rows) {
  return (rows ?? []).map((r) => {
    const p = r.pricing;
    const name = r.business_name || "A business";
    const base = { id: r.business_id, name, initials: initialsOf(name) };
    if (!p) return { ...base, fee: "Price not shown", discount: "Discount not shown", tag: "" };
    const cur = p.currency || p.list_price?.currency || "USD";
    const fee = Number.isSafeInteger(p.amount_minor) ? `${moneyText(p.amount_minor, cur)} ${p.billing_interval === "yearly" ? "a year" : "a month"}` : "Price not shown";
    const parts = [];
    if (p.setup_discount?.percent_bp > 0) parts.push(bpText(p.setup_discount.percent_bp));
    if (p.pending_setup_discount?.percent_bp > 0) parts.push(`${bpText(p.pending_setup_discount.percent_bp)} waiting, list price until approved`);
    if (p.offer?.offer_name) parts.push(`offer ${p.offer.offer_name}${p.offer.applied ? "" : ", not applied"}`);
    const tag = p.pending_setup_discount ? "Waiting for approval" : p.differs_from_price_list ? "Differs from the price list" : "";
    return { ...base, fee, discount: `Discount: ${parts.length ? parts.join(", ") : "None"}`, tag };
  });
}

// ---- Approvers (owner only): who can approve, from admins_list; an admin without an approver field says so

const NOT_SHOWN = "Not shown by this server";
const STALE = "Not known: the list didn't refresh";

const CHECKING = "Checking…";

// the list as it was before a change whose refresh failed: approver status may have changed, so it is not shown
export function staleApprovers(list) {
  return list && typeof list === "object" ? { ...list, stale: true, checking: false } : list;
}

// Refreshes the admins list after a grant or revoke: from the moment it starts, the list shows "Checking…" with no
// action and no count; only a successful answer replaces it, a failure leaves it stale, and an earlier refresh that
// answers after a newer one started changes nothing (UX-1). Resolves true only when its answer was shown.
export function approversRefresher() {
  let latest = 0;
  return async (fetchList, setList) => {
    const mine = ++latest;
    setList((a) => (a && typeof a === "object" ? { ...a, checking: true } : a));
    try {
      const fresh = await fetchList();
      if (mine !== latest) return false;
      setList(fresh);
      return true;
    } catch {
      if (mine === latest) setList((a) => staleApprovers(a));
      return false;
    }
  };
}

export function approverRows(list) {
  const stale = list?.stale === true, checking = list?.checking === true;
  return (list?.admins ?? []).filter((a) => a.is_active !== false).map((a) => {
    const owner = a.platform_owner === true;   // either Zella Voice owner, the server's flag (D-80)
    const known = typeof a.approver === "boolean";
    return {
      id: a.user_id, email: a.email || "An admin", you: a.isYou === true, owner,
      state: owner ? "Approves as an owner" : checking ? CHECKING : stale ? STALE : !known ? NOT_SHOWN : a.approver ? "Approver" : "Not an approver",
      // unknown, checking or stale is never offered as grant or revoke: admin permissions fail closed
      action: owner || checking || stale || !known ? null : a.approver ? "revoke" : "grant",
    };
  });
}

// how many people besides you can approve your request: other active owners (zella_can_approve: an owner approves as
// an owner) and granted admins; null when any admin's status is unknown or stale (never counted as zero)
// A valid list always holds the signed-in owner, so an empty one means the answer was unusable: null (fail closed).
export function approverCount(rows) {
  if (!Array.isArray(rows) || rows.length === 0 || rows.some((r) => r.state === NOT_SHOWN || r.state === STALE || r.state === CHECKING)) return null;
  return rows.filter((r) => !r.you && (r.owner || r.state === "Approver")).length;
}

export function grantText(answer, email) {
  if (answer?.result === "unchanged") return `Nothing changed: ${email} ${answer.approver ? "could already approve" : "already couldn't approve"}.`;
  if (answer?.result === "saved") return answer.approver ? `${email} can now approve.` : `${email} can no longer approve.`;
  return "";
}
