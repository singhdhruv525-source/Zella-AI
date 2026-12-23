// The setup wizard's Add ons step and the business page's Add ons card (owner decision O7, the owner-approved mock-up
// of 2 Dec 2026; contract docs/admin/ADDONS_BACKEND.md section 4). The list and prices are the price list's
// (pricing_catalog); the quantity limits mirror the database's rules (zella_addons_check) only so a button can stop at
// the limit; the database checks them again on every quote and save (NN-6). The total is always the server's quote,
// shown through lib/money.js; the discount applies to the plan fee only. Pure: web/tests/addonsStep.test.mjs.

import { amountText, moneyText } from "../lib/money.js";
import { tierLabel } from "../lib/tiers.js";
import { bpText } from "../admin/planDiscount.js";
import { screenZone } from "../lib/time.js";

const whole = (m) => amountText(m, { whole: true });
const isAmount = (m) => m && typeof m === "object" && Number.isSafeInteger(m.amount_minor);
const date = (iso) => {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { timeZone: screenZone(), month: "short", day: "numeric", year: "numeric" });
};

// E8: multi-location isn't sold at launch
const NOT_OFFERED = new Set(["extra_location"]);
// AD3: packs the pack catalog can't grant yet (the database refuses them: PACK_NOT_AVAILABLE_YET)
const NOT_YET = new Set(["automation_runs_1000"]);

function itemOf(a, tier, ctx = {}) {
  const plan = tierLabel(tier);
  const ap = a.plans?.[tier] ?? {};
  const base = { code: a.code, name: a.name, kind: a.kind, popular: Boolean(a.popular), max: Number.isSafeInteger(ap.max_quantity) ? ap.max_quantity : null };
  if (NOT_OFFERED.has(a.code)) return { ...base, pickable: false, state: "Not offered yet", note: "Locations aren't built yet" };
  if (NOT_YET.has(a.code)) return { ...base, pickable: false, state: "Not available yet" };
  if (a.code === "extra_phone_number" && ctx.telephony === false && ap.availability !== "included") return { ...base, pickable: false, state: "Needs telephony access", note: "Asking for numbers needs telephony access" };
  if (ap.availability === "included") return { ...base, pickable: false, state: `Included in ${plan}` };
  if (ap.availability === "contract") return { ...base, pickable: false, state: "Priced in the contract" };
  if (!["price", "if_own_industry"].includes(ap.availability) || !isAmount(ap.price)) return { ...base, pickable: false, state: `Not available on ${plan}` };
  const one = a.kind === "pack";
  const price = ap.price.amount_minor === 0 ? "Free" : `${whole(ap.price)}${one ? " once" : ` a month${base.max !== null || a.code.startsWith("extra_") ? " each" : ""}`}`;
  return { ...base, pickable: true, state: "", price, stepper: one || base.max !== null || a.code.startsWith("extra_") || a.code === "single_automation" };
}

export function addonGroups(catalog, tier, ctx = {}) {
  const all = (catalog?.addons ?? []).map((a) => itemOf(a, tier, ctx));
  const packs = all.filter((i) => i.kind === "pack");
  const days = (catalog?.addons ?? []).find((a) => a.pack?.valid_days)?.pack.valid_days ?? 90;
  return [
    { key: "popular", title: "Popular", note: "", items: all.filter((i) => i.popular && i.pickable && i.kind !== "pack") },
    { key: "service", title: "Service add ons", note: "", items: all.filter((i) => i.kind === "service" && !(i.popular && i.pickable)) },
    { key: "automation", title: "Automation packs", note: "", items: all.filter((i) => i.kind === "automation" && !(i.popular && i.pickable)) },
    { key: "packs", title: "Usage packs", note: `Paid once, not monthly. Each pack lasts ${days} days and never carries over.`, items: packs, oneOff: true },
  ].filter((g) => g.items.length);
}

const lim = (l, k) => (Number.isSafeInteger(l?.[k]) ? l[k] : null);
// how many more of `code` the plan allows now (null: no limit the screen knows of)
export function stepLimit(catalog, tier, sel, code) {
  const a = (catalog?.addons ?? []).find((x) => x.code === code);
  if (!a) return 0;
  const l = (catalog.plans ?? []).find((p) => p.tier === tier)?.limits ?? {};
  const q = (c) => Number(sel?.[c]) || 0;
  const caps = [];
  const max = a.plans?.[tier]?.max_quantity;
  if (Number.isSafeInteger(max)) caps.push(max - q(code));
  const packCodes = (catalog.automations?.packs ?? []).map((k) => k.addon_code).filter(Boolean);
  if (packCodes.includes(code) || code === "single_automation") {
    const pmax = lim(l, "automation_packs_max"), smax = lim(l, "single_automations_max");
    const packs = packCodes.reduce((n, c) => n + q(c), 0), singles = q("single_automation");
    if (pmax !== null && smax !== null) {
      const room = pmax * smax - packs * smax - singles * pmax;
      caps.push(Math.floor(room / (code === "single_automation" ? pmax : smax)));
    } else if (pmax !== null && code !== "single_automation") caps.push(pmax - packs);
    else if (smax !== null && code === "single_automation") caps.push(smax - singles);
  }
  if (a.kind === "pack" && a.pack?.resource === "minutes") {
    const minutePacks = catalog.addons.filter((x) => x.kind === "pack" && x.pack?.resource === "minutes");
    const n = minutePacks.reduce((s, x) => s + q(x.code), 0), mins = minutePacks.reduce((s, x) => s + q(x.code) * x.pack.quantity, 0);
    const cn = lim(l, "minute_packs_per_month_max"), cm = lim(l, "pack_minutes_per_month_max");
    if (cn !== null) caps.push(cn - n);
    if (cm !== null) caps.push(Math.floor((cm - mins) / a.pack.quantity));
  }
  return caps.length ? Math.max(0, Math.min(...caps)) : null;
}

export const selectionList = (sel) => Object.entries(sel ?? {}).filter(([, q]) => Number(q) > 0).sort(([a], [b]) => a.localeCompare(b)).map(([code, q]) => ({ code, quantity: Number(q) }));

// the server's quote in lines; every amount the server's
export function quoteView(q, names = {}) {
  const cur = q?.totals?.currency || q?.currency || "USD";
  const m = (n) => moneyText(n, cur);
  const t = q?.totals ?? {};
  const mo = t.monthly ?? {}, fm = t.first_month ?? {};
  const complete = t.complete !== false;
  const d = q?.discount;
  const planName = q?.plan?.name || tierLabel(q?.plan?.tier) || "Plan";
  const lines = [[`${planName} plan fee`, m(mo.plan_fee_minor)]];
  // the discount the effective price takes off: the setup discount, or an offer (named)
  const dLabel = d?.source === "offer" ? `Offer ${d.offer_name || ""} on the plan fee`.replace("Offer  ", "Offer ") : "Discount on the plan fee";
  const dSize = Number.isSafeInteger(d?.percent_bp) ? `, ${bpText(d.percent_bp)}` : "";
  if (d && mo.discount_minor > 0) lines.push([`${dLabel}${dSize}`, `-${m(mo.discount_minor)}`]);
  for (const a of q?.monthly_addons ?? []) lines.push([`${a.name}${a.quantity > 1 ? ` x ${a.quantity}` : ""}`, isAmount(a.amount) ? m(a.amount.amount_minor) : "Not priced"]);
  lines.push(["Before the discount", m(mo.before_discount_minor)], ["After the discount", m(mo.after_discount_minor)]);
  // the first month's plan fee (a yearly plan's whole year), add ons and the discount on the plan fee; the setup fee and
  // one-off packs stay on their own lines
  const firstFees = [fm.plan_fee_minor, fm.addons_minor, fm.discount_minor].every(Number.isSafeInteger)
    ? fm.plan_fee_minor + fm.addons_minor - fm.discount_minor : mo.after_discount_minor;
  const first = [["First month's fees", m(firstFees)], ["Setup fee, once, never discounted", m(fm.setup_fee_minor)]];
  for (const p of q?.one_off_packs ?? []) first.push([`${p.name}${p.quantity > 1 ? ` x ${p.quantity}` : ""}, once`, isAmount(p.amount) ? m(p.amount.amount_minor) : "Not priced"]);
  return {
    monthly: complete ? m(mo.after_discount_minor) : "Not final", first: complete ? m(fm.after_discount_minor) : "Not final",
    monthlyLines: lines, firstLines: first,
    // a discount waiting for approval is never in the total (the effective price leaves it out): said beside it
    pending: d?.status === "waiting_for_approval" || q?.pending_discount?.status === "waiting_for_approval", before: m(mo.before_discount_minor),
    waiting: q?.pending_discount?.status === "waiting_for_approval"
      ? `A ${bpText(q.pending_discount.percent_bp)} discount waits for approval. It isn't in this total until it's approved.`
      : d?.status === "waiting_for_approval" && !(mo.discount_minor > 0) ? `A ${bpText(d.percent_bp)} discount waits for approval. It isn't in this total until it's approved.`
        : d?.status === "waiting_for_approval" ? `The ${bpText(d.percent_bp)} discount waits for approval. Until then the total is ${m(mo.before_discount_minor)} a month.` : "",
    // the total already holds the waiting discount only on a server without the approval rule (the older quote)
    waitingInTotal: !q?.pending_discount && d?.status === "waiting_for_approval" && mo.discount_minor > 0,
    incomplete: complete ? "" : "An add on isn't priced on this plan, so this total isn't final.",
    charging: "Not charged: payments are off.",
    notices: noticeLines(q, names),
  };
}

// The business page's changes: a quantity different from now, plus each line whose scheduled stop or decrease the
// admin asked to cancel (sending the quantity it has now cancels it, zella_business_addons_set). `keep`: codes.
export function cardChanges(lines, want, keep = []) {
  const now = Object.fromEntries((lines ?? []).map((l) => [l.code, l.quantity]));
  const out = Object.entries(want ?? {}).filter(([c, q]) => q !== (now[c] ?? 0)).map(([code, quantity]) => ({ code, quantity }));
  for (const l of lines ?? []) {
    if (keep.includes(l.code) && l.stop_at && !out.some((c) => c.code === l.code)) out.push({ code: l.code, quantity: l.quantity });
  }
  return out;
}

// number_search's answer: its rows, or null when it has no rows list (an error, never "no numbers found", UX-1)
export const searchRows = (r) => (Array.isArray(r?.rows) ? r.rows : null);

// AD2: one chosen number for each extra number added
export function numbersNeeded(before, after) {
  return Math.max(0, (Number(after?.extra_phone_number) || 0) - (Number(before?.extra_phone_number) || 0));
}
export function withNumbers(list, numbers) {
  return list.map((i) => (i.code === "extra_phone_number" && numbers?.length ? { ...i, numbers: [...numbers] } : i));
}

// the quote's notices (records only, nothing was sent), in words
export function noticeLines(q, names = {}) {
  return (q?.notices ?? []).map((n) => {
    const d = n.detail ?? {};
    const name = names?.[n.code] || String(n.code ?? "An add on").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());
    const when = n.effective_at ? date(n.effective_at) : "";
    switch (n.kind) {
      case "over_seat_limit": return `After ${when || "the end of the month"} this business will have ${d.used} people on ${d.limit_after} seats. Nobody is removed.`;
      case "over_number_limit": return `After ${when || "the end of the month"} this business will have ${d.used} numbers with ${d.limit_after} allowed. No number is released.`;
      case "downgrade_stop": return `${name} stops on ${when || "the end of the month"}, because the new plan doesn't include it.`;
      case "pack_waiting_for_period": return `${name} waits for the business's first billing period before it's given.`;
      default: return `${String(n.kind ?? "A notice").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase())}.`;
    }
  });
}

// A quote the screens can show: the plan, the add on list and both totals. Anything less is unavailable (null), never
// an empty list or a zero (UX-1); a valid quote with monthly_addons: [] is the real "no add ons yet".
const MONTHLY_KEYS = ["plan_fee_minor", "addons_minor", "before_discount_minor", "discount_minor", "after_discount_minor"];
const FIRST_KEYS = [...MONTHLY_KEYS, "packs_minor", "setup_fee_minor"];
export function readQuote(q) {
  const t = q?.totals;
  const obj = (x) => Boolean(x) && typeof x === "object" && !Array.isArray(x);
  const ints = (o, keys) => obj(o) && keys.every((k) => Number.isSafeInteger(o[k]));
  // every amount the screens show, both months (a yearly plan's fee is only in the first month), the plan, and lines
  // that name their add-on, so nothing can show as blank, zero or a monthly total standing in for the first month
  if (!obj(q) || !obj(q.plan) || typeof q.plan.tier !== "string" || !q.plan.tier || !obj(t) || !ints(t.monthly, MONTHLY_KEYS)
      || !ints(t.first_month, FIRST_KEYS) || !Array.isArray(q.monthly_addons) || !Array.isArray(q.one_off_packs)) return null;
  const lineOk = (l) => obj(l) && typeof l.code === "string" && l.code !== "" && Number.isSafeInteger(l.quantity) && l.quantity > 0;
  if (!q.monthly_addons.every(lineOk) || !q.one_off_packs.every(lineOk)) return null;
  return q;
}

// A save is reported only on a recognized result that carries a valid saved quote; null otherwise, so the screen keeps
// the draft and its idempotency key and says the save wasn't confirmed (UX-2, NN-11).
export function saveReceipt(a) {
  if (!["saved", "duplicate", "unchanged"].includes(a?.result)) return null;
  // the saved quote (never a draft one): it restores the selection the screen shows after the save
  const quote = readQuote(a.quote);
  return quote && quote.source === "saved" ? { text: saveText(a), quote } : null;
}

// The extra numbers' orders (quote number_orders, owner decisions 4 Dec 2026): each in words, and whether a failed one
// can be replaced now (a slot no live order holds). Replacing asks for a new purchase request; nothing is bought until
// another owner approves it.
const ORDER_WORDS = { requested: "asked for, waiting for an owner's approval", approved: "approved, not placed yet", placing: "being placed",
  completed: "in place", needs_check: "being checked with the provider", failed: "the order failed", rejected: "the order was refused",
  cancelled: "the order was canceled" };
export function numberOrderLines(q) {
  const n = q?.number_orders;
  if (!n || !Array.isArray(n.orders)) return [];
  const room = Number.isSafeInteger(n.open_slots) ? n.open_slots : 0;
  return n.orders.map((o) => ({ id: o.id, text: `${o.e164}: ${ORDER_WORDS[o.status] ?? "status not shown"}.`,
    retry: room > 0 && o.status === "failed" }));
}
// a save at the same quantity naming the replacement number (business_addons_set)
export const replacementChange = (quantity, number) => [{ code: "extra_phone_number", quantity, numbers: [number] }];

export const SAVE_UNCONFIRMED = "We couldn't confirm the save. It may or may not have been saved. Refresh and check before trying again.";

export function saveText(a) {
  return a?.result === "unchanged" ? "No changes to save." : ["saved", "duplicate"].includes(a?.result) ? "Add ons saved." : "";
}

const WORDS = {
  QUANTITY_LIMIT: "more than this plan allows", AUTOMATION_LIMIT: "more automations than this plan allows", PACK_LIMIT: "more minute packs than this plan allows",
  INCLUDED_IN_PLAN: "already included in this plan", NOT_AVAILABLE_ON_PLAN: "not available on this plan", CONTRACT_PRICED: "priced in the contract",
  LOCATIONS_NOT_SOLD: "not offered yet", NOT_SOLD_AS_ADDON: "part of a plan, not an add on", UNKNOWN_ADDON: "not on the price list",
  ADDON_STRIPE_BILLED: "paid for at sign up and billed by Stripe with the plan, so its quantity can't be changed. To stop it, set it to 0 on the business page",
  ADDON_STOP_SENT: "the plan is changing, so it can't be kept right now. Try again once the change is done",
  PACK_ONE_OFF: "a pack paid once: give it as a pack instead", PACK_NOT_AVAILABLE_YET: "not available yet",
};
const PLAIN = {
  PLAN_REQUIRED: "Save a plan first, in Plan and pricing.", PLAN_NOT_IN_CATALOG: "This business's plan isn't on the price list. Save a plan first.",
  NOT_IN_SETUP: "This business is live. Change its add ons on the business page.", BUSINESS_CLOSED: "This business is closed.",
  NOT_INSTALLED: "Add ons aren't on this server yet.", MFA_REQUIRED: "Sign in again with your second step first.",
  REASON_REQUIRED: "Add what the business asked for, 5 to 300 characters.", IDEMPOTENCY_CONFLICT: "This form changed after it was sent. Reload and try again.",
  NOT_FOUND: "This business no longer exists.", NUMBERS_REQUIRED: "Choose a number for each extra number added.",
  TELEPHONY_MANAGE_REQUIRED: "Asking for numbers needs telephony access.", INVALID_INPUT: "One of the add ons isn't valid.",
};
export function addonRefusal(e, names = {}) {
  const raw = String(e?.message ?? "");
  const code = e?.code && (WORDS[e.code] || PLAIN[e.code] || e.code === "NOT_ALLOWED") ? e.code : Object.keys({ ...WORDS, ...PLAIN }).find((k) => raw.includes(k));
  if (code && WORDS[code]) {
    const name = names[e?.addon] || String(e?.addon ?? "An add on").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());
    return `${name}: ${WORDS[code]}. Nothing was changed.`;
  }
  if (code && PLAIN[code]) return `${PLAIN[code]} Nothing was changed.`;
  if (e?.status === 401 || e?.status === 403 || code === "NOT_ALLOWED" || /not allowed/i.test(raw)) return "Your role can't change add ons. Nothing was changed.";
  if (typeof e?.status === "number" && e.status < 500) return `${raw.trim().replace(/\.$/, "") || "That didn't save"}. Nothing was changed.`;
  return "We couldn't confirm the save. It may or may not have been saved. Refresh and check before trying again.";
}

export function changeLines(answer, names = {}) {
  return (answer?.changes ?? []).map((c) => {
    const name = names[c.code] || c.code;
    const n = Array.isArray(c.number_orders_cancelled) ? c.number_orders_cancelled.length : 0;
    const gone = n ? ` ${n} number ${n === 1 ? "order" : "orders"} not placed yet ${n === 1 ? "was" : "were"} canceled, so ${n === 1 ? "it" : "they"} can't be bought.` : "";
    const asked = Array.isArray(c.number_orders) ? c.number_orders.map((o) => o.e164).filter(Boolean) : [];
    if (c.from === c.to && !c.cancelled_stop_at && asked.length) {
      return `${name}: replacement number requested (${asked.join(", ")}). Nothing is bought until another owner approves it.${gone}`;
    }
    if (c.cancelled_stop_at && c.from === c.to) return `${name}: the change set for ${date(c.cancelled_stop_at)} is cancelled. It stays at ${c.to}.${gone}`;
    const when = c.effective === "period_end" ? `Stops ${c.billed_by_stripe ? "when the paid period ends" : "at the end of the month"} (${date(c.at)}).` : "Starts now.";
    return `${name}: ${c.from} to ${c.to}. ${c.effective === "period_end" || c.to > c.from ? when : "Changed now."}${gone}`;
  });
}
