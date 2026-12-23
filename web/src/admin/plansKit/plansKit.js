// Plans and offers, one page in the UI Kit (owner, 20 Dec 2026: "One combined page"; the mock-up approved the same
// day). The tabs, the address of each, the offer rules in words and the small rules the page shows. The database decides
// everything (NN-6): every discount and every offer waits for an approver (sql/zella_offer_approval_always.sql), and
// these only put its answers in words. Pure: web/tests/plansKit.test.mjs.

import { SECTION_KEYS } from "../priceList.js";

export const TABS = Object.freeze([
  ["overview", "Overview"], ["businesses", "Businesses"], ["price", "Price list"], ["approvals", "Approvals"],
  ["offers", "Offers"], ["automation", "Automation"], ["reports", "Reports"],
]);
const KEYS = TABS.map(([k]) => k);

// The tab from the address: /plans#price, /offers (opens Offers), /offers#reports, and a price list section's own link
// (#limits) opens the Price list. Anything else opens the overview.
export function tabFrom(path, hash) {
  const h = String(hash ?? "").replace(/^#/, "");
  if (KEYS.includes(h)) return h;
  if (SECTION_KEYS.includes(h)) return "price";
  return String(path ?? "").startsWith("/offers") ? "offers" : "overview";
}
export const tabHash = (tab) => (tab === "overview" ? "" : `#${tab}`);

// The approvals tab's count: a number only when the server gave one (never 0 for "didn't load", UX-1).
export function waitingBadge(total) {
  return Number.isSafeInteger(total) && total > 0 ? String(total) : "";
}

// The head's one line: the price list version and the payments switch, as the server said them.
export function headLine({ version, payments } = {}) {
  const parts = [];
  if (version) parts.push(`Price list ${version}.`);
  parts.push(payments === "on" ? "Payments are on." : payments === "off" ? "Payments are off." : "Payments status isn't shown.");
  return parts.join(" ");
}

// How discounts work: the rules as the database holds them (billing_discount_policy and the offer rules)
export function discountRules(policy = {}) {
  const days = Number.isSafeInteger(policy.approval_expire_days) ? policy.approval_expire_days : 14;
  const daily = Number.isSafeInteger(policy.admin_daily_discount_limit) ? policy.admin_daily_discount_limit : 10;
  return [
    "Every discount and every offer waits for an approver. Nobody approves their own request.",
    `A request not decided in ${days} days runs out.`,
    "One plan discount per business at a time. No discount lasts forever.",
    "Off the plan fee only. Never the setup fee, usage, packs or add ons.",
    "Custom is priced per business, never below its starting price.",
    `Each admin can ask for up to ${daily} discounts a day.`,
  ];
}

// The offer rules (offer_rules keys) in words, with the settings an owner may change. approval_thresholds is no longer
// a setting (owner, 20 Dec 2026): shown as the fixed rule, never with a switch.
export const RULE_WORDS = Object.freeze({
  auto_activate: ["Start offers on time", "Scheduled offers go live at their start time, after a last check that they're valid.", []],
  auto_expire: ["End offers on time", "Offers stop taking claims at their end time. Claims already made keep their terms.", []],
  approval_thresholds: ["Every offer needs approval", "Every offer waits for an approver before it can go live, whatever its size. This rule is fixed.", []],
  claim_hold: ["Release unpaid claims", "A claim that isn't paid within this many days is released, so it stops counting toward limits.", [["days", "Days to hold a claim"]]],
  expiry_warning: ["Ending soon alert", "Alerts Zella Voice admins before an offer ends.", [["days_before", "Days before the end"]]],
  limit_warning: ["Limit nearly reached", "Alerts Zella Voice admins when this share of the claims has been used.", [["percent", "Percent used"]]],
  unusual_activity: ["Unusual claims", "Alerts Zella Voice admins when an offer gets this many claims in one hour.", [["claims_per_hour", "Claims in one hour"]]],
  completion_report: ["Offer ended summary", "When an offer ends, admins get its claims, payments and what's still waiting.", []],
  abandoned_checkout: ["Abandoned checkout reminder", "Remind a business that started checkout but didn't finish.", [["delay_hours", "Wait (hours)"], ["max_reminders", "Most reminders"]]],
  intro_renewal: ["Introductory price renewal", "Move a business from its introductory price to the agreed renewal price.", []],
  referral: ["Referral rewards", "Reward a business when someone they referred pays for the first time.", []],
  win_back: ["Win back offers", "Offer former customers a way back, within consent and contact limits.", [["inactive_days", "Days since they left"], ["max_contacts", "Most contacts"]]],
  promo_email: ["Promotional emails", "Email eligible business owners about an offer.", []],
});
export const FIXED_RULES = Object.freeze(["approval_thresholds"]);

export function ruleRow(r, { isOwner = false } = {}) {
  const [title, text, fields] = RULE_WORDS[r?.key] ?? [String(r?.key ?? "Rule").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase()), "", []];
  const fixed = FIXED_RULES.includes(r?.key);
  const unavailable = Array.isArray(r?.missing) && r.missing.length > 0;
  const state = fixed ? ["Always on", "success"] : unavailable ? ["Not available yet", "neutral"] : r?.enabled ? ["On", "success"] : ["Off", "neutral"];
  return {
    key: r?.key, title, text, fixed, unavailable, state,
    fields: fixed ? [] : fields.map(([k, label]) => ({ key: k, label, value: r?.config?.[k] ?? "" })),
    canChange: isOwner && !fixed && !unavailable,
  };
}

// A rule setting typed by the owner: a whole number, or a refusal in words
export function ruleValueError(text) {
  const t = String(text ?? "").trim();
  if (!/^\d{1,9}$/.test(t)) return "Use a whole number.";
  return "";
}

// A reason typed for a decision: 5 to 500 characters as the database counts them
export function reasonError(text, min = 5) {
  const n = [...String(text ?? "").trim()].length;
  if (n < min) return `Write a reason of at least ${min} characters.`;
  if (n > 500) return "Keep the reason to 500 characters.";
  return "";
}

// Approvals, waiting list: the page to go back to when a later page came back empty (its last item was decided), or
// null to stay. The last page that still has items, or the first page when nothing is waiting (CodeAnt on #865).
export function approvalsPageBack(approvals, page) {
  if (!(page > 0) || (approvals?.rows ?? []).length) return null;
  const total = Number.isSafeInteger(approvals?.total) && approvals.total > 0 ? approvals.total : 0;
  const size = Number.isSafeInteger(approvals?.size) && approvals.size > 0 ? approvals.size : 25;
  const last = Math.max(0, Math.ceil(total / size) - 1);
  return last < page ? last : null;
}
