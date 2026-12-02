// The Plans area's "Price list" view: the owner's plans, add-ons and automations, read only (BIL-1: only the owner
// sets prices, and changing them comes later). Every amount comes from integer minor units through lib/money.js
// (BIL-7); nothing here works out a price. Internal costs are never read or shown. Pure: web/tests/priceList.test.mjs.
//
// It reads the edge action price_catalog. Its shape here is provisional, until the backend's contract
// (docs/admin/PRICING_BUILD.md on claude/pricing-catalog) lands; web/tests/fixtures/priceCatalog.mjs is an example.

import { moneyText, rateText } from "../lib/money.js";
import { TIERS, tierLabel } from "../lib/tiers.js";

export const NOT_BUILT = "Not built yet";
const count = (n) => n.toLocaleString("en-US");
const words = (s) => String(s ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());

// One answer, checked: null when this server has no price list yet, the catalog, or an error (never an empty list).
export function readPriceList(answer) {
  if (answer && answer.available === false) return null;
  const ok = answer && typeof answer === "object" && Array.isArray(answer.plans) && answer.plans.length > 0
    && ["limits", "addons", "automations"].every((k) => answer[k] === undefined || Array.isArray(answer[k]));
  if (!ok) throw new Error("Price list didn't load. Try again.");
  return { ...answer, currency: answer.currency || "USD", limits: answer.limits ?? [], addons: answer.addons ?? [], automations: answer.automations ?? [] };
}

// The plan columns in the price list's order: Core, Nova, Apex, then Custom; any other plan after them.
const ORDER = TIERS.map(([k]) => k);
function columns(c) {
  return [...c.plans].sort((a, b) => (ORDER.indexOf(a.key) + 1 || 99) - (ORDER.indexOf(b.key) + 1 || 99));
}
export const planColumns = (c) => columns(c).map((p) => ({ key: p.key, name: p.name || tierLabel(p.key), custom: Boolean(p.custom) }));

// One card per plan. Custom shows its starting values, each marked "From".
export function planCards(c) {
  const cur = c.currency;
  return columns(c).map((p) => {
    const from = p.custom ? "From " : "";
    const amount = (m) => (Number.isSafeInteger(m) ? `${from}${moneyText(m, cur)}` : "Not set");
    const inc = p.included ?? {};
    const per = (n) => (Number.isSafeInteger(n) ? `${from}${count(n)} a month` : "Not set");
    return {
      key: p.key, name: p.name || tierLabel(p.key), custom: Boolean(p.custom), note: p.custom ? "Priced per business" : "",
      price: amount(p.monthly_minor), per: "a month",
      yearly: Number.isSafeInteger(p.yearly_minor) ? `${from}${moneyText(p.yearly_minor, cur)} a year` : p.custom ? "Quoted per business" : "Not set",
      setup: Number.isSafeInteger(p.setup_fee_minor) ? `${amount(p.setup_fee_minor)} setup fee, once` : "Setup fee not set",
      included: [["Minutes", per(inc.minutes)], ["Texts", per(inc.texts)], ["Emails", per(inc.emails)]],
    };
  });
}

// Limits, per plan: [label, unit, fixed]. Custom's values are where a deal starts ("From"), except a fixed one.
// Labels in one place; a key this page doesn't know yet still shows, in words.
const LIMITS = {
  team_seats: ["Users"], locations: ["Locations"], phone_numbers: ["Phone numbers"], concurrent_calls: ["Calls at the same time"],
  longest_call_minutes: ["Longest call", "minutes", true], ai_voices: ["AI voices"], crm_contacts: ["CRM contacts"], custom_fields: ["Custom fields"],
  knowledge_words: ["Knowledge size", "words"], automation_runs: ["Automation runs", "a month"], texts_per_day: ["Texts sent", "a day"],
  recording_days: ["Recordings kept", "days", true], spend_cap_minor: ["Default spend cap", "money"],
};
function limitText(v, unit, custom, cur) {
  if (v === "unlimited") return { text: "Unlimited", muted: false };
  if (!Number.isSafeInteger(v)) return { text: "Not set", muted: true };
  if (unit === "money") return { text: `${custom ? "From " : ""}${moneyText(v, cur)} a month`, muted: false };
  if (v === 0) return { text: unit === "days" ? "Not included" : "None", muted: false };
  return { text: `${custom ? "From " : ""}${count(v)}${unit && unit !== "money" ? ` ${unit}` : ""}`, muted: false };
}
export function limitRows(c) {
  const cols = planColumns(c);
  return c.limits.map((l) => {
    const [label, unit, fixed] = LIMITS[l.key] ?? [words(l.key)];
    const notBuilt = l.enforced === false;
    return { key: l.key, label, notBuilt, status: notBuilt ? NOT_BUILT : "", cells: cols.map((p) => ({ plan: p.key, ...limitText(l.values?.[p.key], unit, p.custom && !fixed, c.currency) })) };
  });
}

// Add-ons, grouped. Each cell is a price, Included, Not available or Quoted per business; never a blank.
const GROUPS = [["automation", "Automation add ons"], ["service", "Service add ons"], ["usage_pack", "Usage packs"], ["overage", "Overage"]];
const GROUP_NOTE = {
  usage_pack: "One price on every plan. Packs last 90 days and are used after the plan's own allowance.",
  overage: "Charged only past the plan and its packs, up to the business's spend cap.",
};
const PER = { month: "a month", pack: "a pack", once: "once", minute: "a minute", text: "a text", email: "an email" };
function addonCell(x, cur) {
  if (!x || typeof x !== "object") return { text: "Not set", muted: true };
  if (x.state === "included") return { text: x.note ? `Included, ${x.note}` : "Included", muted: false, included: true };
  if (x.state === "not_available") return { text: "Not available", muted: true };
  if (x.state === "quoted") return { text: "Quoted per business", muted: true };
  const per = PER[x.per] ? ` ${PER[x.per]}` : "";
  if (x.state === "rate") {
    const r = rateText(x.amount_milli_minor, cur);
    return r === "Not set" ? { text: r, muted: true } : { text: `${r}${per}`, muted: false };
  }
  if (x.state === "price") {
    if (x.amount_minor === 0) return { text: "Free", muted: false };
    const m = moneyText(x.amount_minor, cur);
    return m === "Not set" ? { text: m, muted: true } : { text: `${m}${per}`, muted: false };
  }
  return { text: "Not set", muted: true };
}
export function addonGroups(c) {
  const cols = planColumns(c);
  const known = new Set(GROUPS.map(([k]) => k));
  const keys = [...GROUPS, ...[...new Set(c.addons.map((a) => a.group))].filter((g) => !known.has(g)).map((g) => [g, words(g)])];
  return keys.map(([key, title]) => ({
    key, title, note: GROUP_NOTE[key] ?? "",
    rows: c.addons.filter((a) => a.group === key).map((a) => ({ key: a.key, name: a.name, cells: cols.map((p) => ({ plan: p.key, ...addonCell(a.prices?.[p.key], c.currency) })) })),
  })).filter((g) => g.rows.length);
}

// The automations, by pack, in the catalog's order. A pack's inclusion per plan is the same for every automation in it.
const INCLUSION = {
  included: ["Included", false], add_on: ["With the pack", false], own_industry: ["Own industry only", false], not_available: ["Not available", true],
};
const inclusion = (v) => { const [text, muted] = INCLUSION[v] ?? ["Not set", true]; return { text, muted }; };
export function automationPacks(c) {
  const cols = planColumns(c);
  const packs = new Map();
  for (const a of c.automations) {
    if (!packs.has(a.pack)) packs.set(a.pack, { key: a.pack, name: a.pack_name || words(a.pack), automations: [], cells: cols.map((p) => ({ plan: p.key, ...inclusion(a.plans?.[p.key]) })) });
    packs.get(a.pack).automations.push(a.name);
  }
  return { total: c.automations.length, packs: [...packs.values()] };
}
