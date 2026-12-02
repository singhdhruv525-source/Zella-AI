// The Plans area's "Price list" view: the owner's plans, add-ons and automations, read only (BIL-1: only the owner
// sets prices, and changing them comes later). Every amount comes from the server's integer minor units through
// lib/money.js (BIL-7); nothing here works out a price. Internal costs are never read or shown.
// It reads the edge action pricing_catalog (docs/admin/PRICING_BUILD.md section 7). Pure: web/tests/priceList.test.mjs.

import { amountText, moneyText, rateText } from "../lib/money.js";
import { TIERS, tierLabel } from "../lib/tiers.js";

export const NOT_BUILT = "Not built yet";
const count = (n) => n.toLocaleString("en-US");
const words = (s) => String(s ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());
const isAmount = (m) => m && typeof m === "object" && Number.isSafeInteger(m.amount_minor);

// One answer, checked: null when this server has no price list yet, the catalog, or an error (never an empty list).
export function readPriceList(answer) {
  if (answer && answer.available === false) return null;
  const ok = answer && typeof answer === "object" && Array.isArray(answer.plans) && answer.plans.length > 0
    && answer.plans.every((p) => p && typeof p.tier === "string" && typeof p.limits === "object" && p.limits !== null)
    && Array.isArray(answer.addons) && answer.automations && typeof answer.automations === "object" && Array.isArray(answer.automations.packs);
  if (!ok) throw new Error("Price list didn't load. Try again.");
  return { ...answer, currency: answer.currency || "USD" };
}

// The plan columns in the price list's order: Core, Nova, Apex, then Custom; any other plan after them.
const ORDER = TIERS.map(([k]) => k);
const columns = (c) => [...c.plans].sort((a, b) => (ORDER.indexOf(a.tier) + 1 || 99) - (ORDER.indexOf(b.tier) + 1 || 99));
export const planColumns = (c) => columns(c).map((p) => ({ key: p.tier, name: p.name || tierLabel(p.tier), custom: Boolean(p.priced_per_business) }));

// Who Custom is for (owner decision L4), from its own limits
function eligibility(l) {
  const n = (k) => (Number.isSafeInteger(l[k]) ? count(l[k]) : null);
  if (!n("eligibility_min_users")) return "";
  const either = [n("eligibility_min_locations") && `${n("eligibility_min_locations")} or more locations`, n("eligibility_min_minutes") && `${n("eligibility_min_minutes")} or more minutes a month`].filter(Boolean);
  return `For ${n("eligibility_min_users")} or more users${either.length ? ` and ${either.join(" or ")}` : ""}.`;
}

// One card per plan. Custom shows "From" before its monthly and setup prices (priced_per_business).
export function planCards(c) {
  return columns(c).map((p) => {
    const custom = Boolean(p.priced_per_business);
    const from = custom ? "From " : "";
    const l = p.limits ?? {};
    const per = (k) => (Number.isSafeInteger(l[k]) ? `${count(l[k])} a month` : l[k] === "unlimited" ? "Unlimited" : custom ? "Set in the contract" : "Not stated");
    return {
      key: p.tier, name: p.name || tierLabel(p.tier), custom, note: custom ? "Priced per business" : "",
      price: isAmount(p.monthly) ? `${from}${amountText(p.monthly)}` : "Not set", per: "a month",
      yearly: isAmount(p.yearly) ? `${amountText(p.yearly)} a year` : custom ? "Quoted per business" : "Not set",
      setup: isAmount(p.setup_fee) ? `${from}${amountText(p.setup_fee)} setup fee, once` : "Setup fee not set",
      included: [["Minutes", per("minutes")], ["Texts", per("texts")], ["Emails", per("emails")]],
      eligibility: custom ? eligibility(l) : "",
    };
  });
}

// Limits, per plan: [key, label, unit], in the table's order. minutes, texts and emails are on the cards and the
// eligibility keys under Custom; activation's two keys make one row. A key this page doesn't know yet still shows.
const LIMITS = [
  ["users", "Users"], ["locations_included", "Locations included"], ["phone_numbers_included", "Phone numbers included"],
  ["concurrent_calls", "Calls at the same time"], ["max_call_minutes", "Longest call", "minutes"], ["ai_voices", "AI voices"],
  ["crm_contacts", "CRM contacts"], ["custom_fields", "Custom fields"], ["knowledge_words", "Knowledge size", "words"],
  ["automation_runs", "Automation runs", "a month"], ["texts_per_day", "Texts sent a day"], ["default_spend_cap_cents", "Default spend cap", "money"],
  ["recording_retention_days", "Recordings kept", "days"], ["rollover_percent", "Rollover", "percent"],
  ["rollover_max_minutes", "Rollover, most minutes"], ["rollover_max_texts", "Rollover, most texts"], ["rollover_max_emails", "Rollover, most emails"],
  ["minute_packs_per_month_max", "Minute packs a month", "up to"], ["pack_minutes_per_month_max", "Pack minutes a month", "up to"],
  ["automation_packs_max", "Automation packs to add", "up to"], ["single_automations_max", "Single automations to add", "up to"],
];
const ON_CARDS = new Set(["minutes", "texts", "emails", "activation_business_days_min", "activation_business_days_max"]);
// What the database doesn't enforce from the plan yet (docs/admin/PRICING_BUILD.md section 5)
const NOT_ENFORCED = new Set(["concurrent_calls", "max_call_minutes", "texts_per_day", "automation_runs", "crm_contacts", "custom_fields",
  "knowledge_words", "rollover_percent", "rollover_max_minutes", "rollover_max_texts", "rollover_max_emails",
  "minute_packs_per_month_max", "pack_minutes_per_month_max"]);
const NOTES = { recording_retention_days: "What the plan promises. Recording stays off until counsel reviews consent and disclosures." };

function limitText(v, unit, custom) {
  if (v === "unlimited") return { text: "Unlimited", muted: false };
  if (!Number.isSafeInteger(v)) return { text: custom ? "Set in the contract" : "Not stated", muted: true };
  if (unit === "money") return { text: `${moneyText(v, "USD")} a month`, muted: false };
  if (unit === "percent") return { text: `${v}%`, muted: false };
  if (unit === "up to") return { text: `Up to ${count(v)}`, muted: false };
  if (v === 0) return { text: "None", muted: false };
  return { text: `${count(v)}${unit ? ` ${unit}` : ""}`, muted: false };
}
function activationText(l, custom) {
  const a = l.activation_business_days_min, b = l.activation_business_days_max;
  if (!Number.isSafeInteger(a)) return { text: custom ? "Set in the contract" : "Not stated", muted: true };
  return { text: Number.isSafeInteger(b) && b !== a ? `${a} to ${b} business days` : `${a} business ${a === 1 ? "day" : "days"}`, muted: false };
}
export function limitRows(c) {
  const plans = columns(c);
  const present = new Set(plans.flatMap((p) => Object.keys(p.limits ?? {})));
  const known = new Map(LIMITS.map(([k, label, unit]) => [k, [label, unit]]));
  const keys = [...LIMITS.map(([k]) => k).filter((k) => present.has(k)),
    ...[...present].filter((k) => !known.has(k) && !ON_CARDS.has(k) && !k.startsWith("eligibility_"))];
  const rows = keys.map((key) => {
    const [label, unit] = known.get(key) ?? [words(key)];
    const notBuilt = NOT_ENFORCED.has(key);
    return { key, label, notBuilt, status: notBuilt ? NOT_BUILT : "", note: NOTES[key] ?? "",
      cells: plans.map((p) => ({ plan: p.tier, ...limitText(p.limits?.[key], unit, Boolean(p.priced_per_business)) })) };
  });
  if (present.has("activation_business_days_min")) {
    rows.push({ key: "activation", label: "Activation", notBuilt: false, status: "", note: "",
      cells: plans.map((p) => ({ plan: p.tier, ...activationText(p.limits ?? {}, Boolean(p.priced_per_business)) })) });
  }
  return rows;
}

// Add-ons, grouped. Each cell is a price, Included, Not available or Priced in the contract; never a blank.
const GROUPS = [["automation", "Automation add ons"], ["service", "Service add ons"], ["pack", "Usage packs"], ["overage", "Overage"]];
const GROUP_NOTE = {
  pack: "Packs last 90 days and are used after the plan's own allowance.",
  overage: "Charged only past the plan and its packs, up to the business's spend cap.",
};
const BILLING = { monthly: "a month", per_pack: "a pack" };
function addonCell(x, billing) {
  if (!x || typeof x !== "object") return { text: "Not set", muted: true };
  const priced = () => {
    if (!isAmount(x.price)) return null;
    if (x.price.amount_minor === 0) return "Free";
    return `${amountText(x.price)}${BILLING[billing] ? ` ${BILLING[billing]}` : ""}`;
  };
  if (x.availability === "included") return { text: "Included", muted: false, included: true };
  if (x.availability === "not_available") return { text: "Not available", muted: true };
  if (x.availability === "contract") return { text: "Priced in the contract", muted: true };
  if (x.availability === "if_own_industry") {
    const p = priced();
    return { text: p ? `Included for its own industry, else ${p}` : "Included for its own industry", muted: false };
  }
  if (x.availability === "price") {
    const p = priced();
    if (!p) return { text: "Not set", muted: true };
    return { text: Number.isSafeInteger(x.max_quantity) ? `${p}, up to ${count(x.max_quantity)}` : p, muted: false };
  }
  return { text: "Not set", muted: true };
}
const addonName = (a) => (a.pack?.valid_days ? `${a.name}, lasts ${a.pack.valid_days} days`
  : Number.isSafeInteger(a.unit_quantity) ? `${a.name.replace(/\s*\(.*\)$/, "")} (${count(a.unit_quantity)} a unit)` : a.name);
const OVERAGE = [["minutes", "Extra minute", "a minute"], ["texts", "Extra text", "a text"], ["emails", "Extra email", "an email"]];
export function addonGroups(c) {
  const cols = columns(c);
  const known = new Set(GROUPS.map(([k]) => k));
  const keys = [...GROUPS, ...[...new Set(c.addons.map((a) => a.kind))].filter((g) => !known.has(g)).map((g) => [g, words(g)])];
  const overage = OVERAGE.filter(([r]) => cols.some((p) => p.overage?.[r])).map(([r, name, per]) => ({
    key: `overage_${r}`, name,
    cells: cols.map((p) => {
      const t = rateText(p.overage?.[r]);
      if (t !== "Not set") return { plan: p.tier, text: `${t} ${per}`, muted: false };
      return { plan: p.tier, text: !p.overage?.[r] ? (p.priced_per_business ? "Priced in the contract" : "Not stated") : t, muted: true };
    }),
  }));
  return keys.map(([key, title]) => ({
    key, title, note: GROUP_NOTE[key] ?? "",
    rows: key === "overage" ? overage : c.addons.filter((a) => a.kind === key).map((a) => ({
      key: a.code, name: addonName(a), cells: cols.map((p) => ({ plan: p.tier, ...addonCell(a.plans?.[p.tier], a.billing) })),
    })),
  })).filter((g) => g.rows.length);
}

// The automations, by pack, in the catalog's order, with each pack's inclusion per plan.
const INCLUSION = {
  included: ["Included", false], add_on: ["With the pack", false], if_own_industry: ["Own industry only", false], not_available: ["Not available", true],
};
const inclusion = (v) => { const [text, muted] = INCLUSION[v] ?? ["Not set", true]; return { text, muted }; };
// AI call back stays off until counsel approves the consent wording (owner's lead call L1)
const PACK_NOTE = { ai_call_back: "Stays off until counsel approves the consent wording." };
export function automationPacks(c) {
  const cols = planColumns(c);
  const packs = c.automations.packs.map((k) => ({
    key: k.code, name: k.name || words(k.code), note: PACK_NOTE[k.code] ?? "",
    automations: (k.automations ?? []).map((a) => a.name), cells: cols.map((p) => ({ plan: p.key, ...inclusion(k.plans?.[p.key]) })),
  }));
  const total = Number.isSafeInteger(c.automations.total) ? c.automations.total : packs.reduce((n, p) => n + p.automations.length, 0);
  return { total, packs };
}
