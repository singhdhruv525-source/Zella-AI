// The Plans area's "Price list" tab: the owner's plans, add-ons and automations, read only (BIL-1: only the owner sets
// prices, and changing them comes later). Layout and words: the UX and content brief and the dashboard review of
// 2 Dec 2026 (plan chips, a rail of sections, one plan as a label and value list, All plans as one table per section).
// Every amount comes from the server's integer minor units through lib/money.js (BIL-7); nothing here works out a
// price. Internal costs are never read or shown. It reads the edge action pricing_catalog
// (docs/admin/PRICING_BUILD.md section 7). Pure: web/tests/priceList.test.mjs.

import { amountText, moneyText, rateText } from "../lib/money.js";
import { TIERS, tierLabel } from "../lib/tiers.js";

export const NOT_BUILT = "Not built yet";
export const ALL = "all";
const count = (n) => n.toLocaleString("en-US");
const words = (s) => String(s ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());
const isAmount = (m) => m && typeof m === "object" && Number.isSafeInteger(m.amount_minor);
const whole = (m) => amountText(m, { whole: true });
// what a plan doesn't offer: its own words, so it is never read as a price that couldn't be loaded ("Not available")
const NOT_IN_PLAN = "Not in this plan";
const GREY = new Set(["Not stated", "Set in the contract", NOT_IN_PLAN, "Priced in the contract", "Not set"]);

// One answer, checked: null when this server has no price list yet, the catalog, or an error (never an empty list).
export function readPriceList(answer) {
  if (answer && answer.available === false) return null;
  const ok = answer && typeof answer === "object" && Array.isArray(answer.plans) && answer.plans.length > 0
    && answer.plans.every((p) => p && typeof p.tier === "string" && typeof p.limits === "object" && p.limits !== null)
    && Array.isArray(answer.addons) && answer.automations && typeof answer.automations === "object" && Array.isArray(answer.automations.packs);
  if (!ok) throw new Error("Price list didn't load. Try again.");
  return { ...answer, currency: answer.currency || "USD" };
}

// The plans in the price list's order: Core, Nova, Apex, then Custom; any other plan after them.
const ORDER = TIERS.map(([k]) => k);
const plansOf = (c) => [...c.plans].sort((a, b) => (ORDER.indexOf(a.tier) + 1 || 99) - (ORDER.indexOf(b.tier) + 1 || 99));
const planOf = (c, tier) => c.plans.find((p) => p.tier === tier) ?? null;
const nameOf = (p) => p.name || tierLabel(p.tier);
const custom = (p) => Boolean(p?.priced_per_business);
const missing = (p) => (custom(p) ? "Set in the contract" : "Not stated");

// ---- the plan chips and the rail

export function planChips(c) {
  return [
    ...plansOf(c).map((p) => {
      // Custom has no price (D-318): the catalogue's stored figure is never shown, each business's price is agreed
      const price = !custom(p) && isAmount(p.monthly) ? whole(p.monthly) : "";
      return { key: p.tier, name: nameOf(p), price, aria: price ? `${nameOf(p)}, ${price} a month` : nameOf(p) };
    }),
    { key: ALL, name: "All plans", price: "", aria: "All plans" },
  ];
}

export const PRICE_RAIL = Object.freeze([
  { key: "plan", label: "Plan", sections: [["summary", "Summary"], ["limits", "Limits"]] },
  { key: "addons", label: "Add ons", sections: [["automation_addons", "Automation add ons"], ["service_addons", "Service add ons"]] },
  { key: "usage", label: "Usage", sections: [["packs", "Usage packs"], ["overage", "Overage"]] },
  { key: "automations", label: "Automations", sections: [["automation_packs", "Automation packs"]] },
]);
export const SECTION_KEYS = PRICE_RAIL.flatMap((g) => g.sections.map(([k]) => k));
const SECTION_LABEL = Object.fromEntries(PRICE_RAIL.flatMap((g) => g.sections));
// a link straight to a section (#limits); anything else opens the summary
export const sectionFromHash = (hash) => { const k = String(hash ?? "").replace(/^#/, ""); return SECTION_KEYS.includes(k) ? k : "summary"; };

export function railHints(c, tier) {
  const t = tier === ALL ? plansOf(c)[0]?.tier : tier;
  const built = planFacts(c, t, "limits").filter((r) => r.notBuilt).length;
  const n = (s) => String(planFacts(c, t, s).length);
  return { limits: built ? `${built} not built yet` : "", automation_addons: n("automation_addons"), service_addons: n("service_addons"),
    packs: n("packs"), overage: n("overage"), automation_packs: String(c.automations.packs.length) };
}

// ---- the identity card at the top of the rail

function activation(l, p) {
  const a = l.activation_business_days_min, b = l.activation_business_days_max;
  if (!Number.isSafeInteger(a)) return missing(p);
  return Number.isSafeInteger(b) && b !== a ? `${a} to ${b} business days` : `${a} business ${a === 1 ? "day" : "days"}`;
}
function eligibility(l) {
  const n = (k) => (Number.isSafeInteger(l[k]) ? count(l[k]) : null);
  if (!n("eligibility_min_users")) return "";
  const either = [n("eligibility_min_locations") && `${n("eligibility_min_locations")} or more locations`, n("eligibility_min_minutes") && `${n("eligibility_min_minutes")} or more minutes a month`].filter(Boolean);
  return `For businesses with ${n("eligibility_min_users")} or more users${either.length ? ` and ${either.join(" or ")}` : ""}`;
}
const monthly = (p) => (custom(p) ? "Agreed per business" : isAmount(p.monthly) ? `${whole(p.monthly)} a month` : "Price not set");
const yearly = (p) => (custom(p) ? "Agreed per business" : isAmount(p.yearly) ? `${whole(p.yearly)} a year` : "Not set");
const setup = (p) => (custom(p) ? "Agreed per business" : isAmount(p.setup_fee) ? `${whole(p.setup_fee)}, once` : "Not set");

export function planIdentity(c, tier) {
  if (tier === ALL) return { name: "All plans", lines: [`${plansOf(c).map(nameOf).join(", ").replace(/, ([^,]*)$/, " and $1")} side by side.`] };
  const p = planOf(c, tier);
  if (!p) return { name: "", lines: [] };
  const l = p.limits ?? {};
  if (custom(p)) {
    return { name: nameOf(p), lines: ["Price agreed per business", "Setup fee agreed per business", eligibility(l)].filter(Boolean) };
  }
  const act = activation(l, p);
  return { name: nameOf(p), lines: [monthly(p), yearly(p), isAmount(p.setup_fee) ? `Setup fee ${whole(p.setup_fee)}, once` : "Setup fee not set",
    ...(GREY.has(act) ? [] : [`Activation in ${act}`])] };
}

// ---- section titles and notes (the copy deck)

export function sectionHead(c, tier, section) {
  const all = tier === ALL;
  const name = all ? "" : nameOf(planOf(c, tier) ?? { tier });
  const days = c.addons.find((a) => a.pack?.valid_days)?.pack.valid_days;
  const packs = c.automations.packs.length;
  const total = Number.isSafeInteger(c.automations.total) ? c.automations.total : c.automations.packs.reduce((n, k) => n + (k.automations?.length ?? 0), 0);
  const notes = {
    summary: all ? "Each plan's price and what it includes." : `${name} at a glance.`,
    limits: all ? "Every plan's limits side by side. A limit marked Not built yet isn't enforced yet."
      : `What ${name} includes. A limit marked Not built yet is on the price list, but Zella Voice doesn't enforce it yet.`,
    automation_addons: all ? "Automation add ons for every plan. Add ons have no setup fee." : `Automation packs and single automations ${name} can add. Add ons have no setup fee.`,
    service_addons: all ? "Extra features for every plan. Add ons have no setup fee." : `Extra features ${name} can add. Add ons have no setup fee.`,
    packs: `Packs last ${days ?? 90} days. They're used after the plan's own minutes, texts and emails run out.`,
    overage: "Charged only after the plan and its packs run out, up to the business's spend cap.",
    automation_packs: `${total} automations in ${packs} packs.${all ? " \"Own industry\" means the pack is included only when it's for the business's own industry." : ""}`,
  };
  return { title: SECTION_LABEL[section] ?? words(section), note: notes[section] ?? "" };
}

// ---- limits: [key, label, unit]; minutes, texts and emails are in the summary, eligibility on Custom's card

const LIMITS = [
  ["users", "Users"], ["locations_included", "Locations included"], ["phone_numbers_included", "Phone numbers included"],
  ["concurrent_calls", "Calls at the same time"], ["max_call_minutes", "Longest call", "minutes"], ["ai_voices", "AI voices"],
  ["crm_contacts", "CRM contacts"], ["custom_fields", "Custom fields"], ["knowledge_words", "Knowledge size", "words"],
  ["automation_runs", "Automation runs a month"], ["texts_per_day", "Texts a day"], ["default_spend_cap_cents", "Default spend cap", "money"],
  ["recording_retention_days", "Recordings kept", "days"], ["rollover_percent", "Rollover", "rollover"],
  ["rollover_max_minutes", "Most minutes carried over"], ["rollover_max_texts", "Most texts carried over"], ["rollover_max_emails", "Most emails carried over"],
  ["minute_packs_per_month_max", "Minute packs a month", "up to"], ["pack_minutes_per_month_max", "Most extra minutes from packs a month", "up to"],
  ["automation_packs_max", "Automation packs it can add", "up to"], ["single_automations_max", "Single automations it can add", "up to"],
];
const IN_SUMMARY = new Set(["minutes", "texts", "emails", "activation_business_days_min", "activation_business_days_max"]);
// What the database doesn't enforce from the plan yet (docs/admin/PRICING_BUILD.md section 5)
const NOT_ENFORCED = new Set(["concurrent_calls", "max_call_minutes", "texts_per_day", "automation_runs", "crm_contacts", "custom_fields",
  "knowledge_words", "rollover_percent", "rollover_max_minutes",
  "minute_packs_per_month_max", "pack_minutes_per_month_max"]);
const RECORDING_NOTE = "Recording stays off until counsel reviews consent and disclosures.";

// the plan gets recordings by the Call recordings add on (owner decision P4) when the add on is priced for it
const recordingsByAddOn = (c, tier) => c.addons.some((a) => a.code === "call_recordings" && a.plans?.[tier]?.availability === "price");
// texts and emails don't roll over (owner, 2 Dec 2026), whatever the catalog's rows say
const NO_ROLLOVER = new Set(["rollover_max_texts", "rollover_max_emails"]);
function limitValue(c, p, key, unit) {
  if (NO_ROLLOVER.has(key)) return "Doesn't roll over";
  const v = p.limits?.[key];
  if (v === "unlimited") return "Unlimited";
  if (!Number.isSafeInteger(v)) return key === "recording_retention_days" && recordingsByAddOn(c, p.tier) ? "With the Call recordings add on" : missing(p);
  if (unit === "money") return `${moneyText(v, "USD").replace(/\.00$/, "")} a month`;
  if (unit === "percent") return `${v}%`;
  // owner decision P7, as corrected: rollover is minutes only, on monthly and yearly plans (the catalog's
  // rollover_applies_to is "monthly_and_yearly", tests/pricing_v11/run.sh)
  if (unit === "rollover") return `Up to ${v}% of unused minutes carries into the next month`;
  if (unit === "up to") return `Up to ${count(v)}`;
  if (unit === "days") return v === 365 ? "1 year" : v === 0 ? "None" : `${count(v)} ${v === 1 ? "day" : "days"}`;
  if (v === 0) return "None";
  return `${count(v)}${unit ? ` ${unit}` : ""}`;
}
function limitKeys(c) {
  const present = new Set(c.plans.flatMap((p) => Object.keys(p.limits ?? {})));
  const known = new Map(LIMITS.map(([k, label, unit]) => [k, [label, unit]]));
  const keys = [...LIMITS.map(([k]) => k).filter((k) => present.has(k)),
    ...[...present].filter((k) => !known.has(k) && !IN_SUMMARY.has(k) && !k.startsWith("eligibility_"))];
  return { keys, known, activation: present.has("activation_business_days_min") };
}
function limitNote(c, key) {
  if (key === "recording_retention_days") return RECORDING_NOTE;
  // owner decision P8
  if (key === "default_spend_cap_cents") return "Each business can change its own.";
  return "";
}
function limitRowsFor(c, plans) {
  const { keys, known, activation: act } = limitKeys(c);
  const rows = keys.map((key) => {
    const [label, unit] = known.get(key) ?? [words(key)];
    return { key, label, note: limitNote(c, key), notBuilt: NOT_ENFORCED.has(key),
      cells: plans.map((p) => { const text = limitValue(c, p, key, unit); return { plan: p.tier, text, muted: GREY.has(text), money: unit === "money" && !GREY.has(text) }; }) };
  });
  if (act) rows.push({ key: "activation", label: "Activation", note: "", notBuilt: false,
    cells: plans.map((p) => { const text = activation(p.limits ?? {}, p); return { plan: p.tier, text, muted: GREY.has(text), money: false }; }) });
  return rows;
}

// ---- add ons and packs: one cell per plan, the one place each price is written (ARC-7)

const BILLING = { monthly: "a month", per_pack: "a pack" };
function addonCell(x, billing) {
  if (!x || typeof x !== "object") return { text: "Not set", muted: true, money: false, included: false };
  const priced = () => {
    if (!isAmount(x.price)) return null;
    if (x.price.amount_minor === 0) return "Free";
    return `${whole(x.price)}${BILLING[billing] ? ` ${BILLING[billing]}` : ""}`;
  };
  const cell = (text, o = {}) => ({ text, muted: GREY.has(text), money: false, included: false, ...o });
  if (x.availability === "included") return cell("Included", { included: true });
  if (x.availability === "not_available") return cell(NOT_IN_PLAN);
  if (x.availability === "contract") return cell("Priced in the contract");
  if (x.availability === "if_own_industry") { const p = priced(); return cell(p ? `Included for its own industry, otherwise ${p}` : "Included for its own industry"); }
  if (x.availability === "price") {
    const p = priced();
    if (!p) return cell("Not set");
    return cell(Number.isSafeInteger(x.max_quantity) ? `${p}, up to ${count(x.max_quantity)}` : p, { money: p !== "Free" });
  }
  return cell("Not set");
}
// the name without a unit in brackets, and the unit as a note ("Extra CRM contacts", "10,000 contacts a unit")
function addonName(a) {
  const m = /^(.*?)\s*\((.*)\)\s*$/.exec(a.name ?? "");
  const name = m ? m[1] : a.name;
  if (Number.isSafeInteger(a.unit_quantity)) return { name, note: `${count(a.unit_quantity)} ${name.split(" ").at(-1).toLowerCase()} a unit` };
  if (a.pack) return { name, note: "" };
  return { name, note: m ? m[2].replace(/^./, (ch) => ch.toUpperCase()) : "" };
}
const KIND = { automation_addons: "automation", service_addons: "service", packs: "pack" };
const addonsOf = (c, section) => c.addons.filter((a) => a.kind === KIND[section]);
const OVERAGE = [["minutes", "Extra minute", "a minute"], ["texts", "Extra text", "a text"], ["emails", "Extra email", "an email"]];
function overageCell(p, r, per) {
  const t = rateText(p.overage?.[r]);
  if (t !== "Not set") return { text: `${t} ${per}`, muted: false, money: true, included: false };
  const text = p.overage?.[r] ? "Not set" : custom(p) ? "Priced in the contract" : "Not stated";
  return { text, muted: true, money: false, included: false };
}

// ---- automation packs: a pack Core can add reads the add on's own cell, in the same words

const PACK_NOTE = { ai_call_back: "Stays off until counsel approves the consent wording." };
function packCell(c, k, tier) {
  const v = k.plans?.[tier];
  const cell = (text, o = {}) => ({ text, muted: GREY.has(text), money: false, included: false, ...o });
  if (v === "included") return cell("Included", { included: true });
  if (v === "if_own_industry") return cell("Included for the business's own industry");
  if (v === "not_available") return cell(NOT_IN_PLAN);
  if (v === "add_on") {
    const a = c.addons.find((x) => x.code === k.addon_code);
    return a ? addonCell(a.plans?.[tier], a.billing) : cell("Can be added");
  }
  return cell("Not set");
}

// ---- one plan: label and value rows for a section

const included = (c, tier) => c.automations.packs.filter((k) => k.plans?.[tier] === "included").reduce((n, k) => n + (k.automations?.length ?? 0), 0);
// included first, then priced, then not available; the catalog's order inside each
const rank = (r) => (r.included ? 0 : r.muted && r.value !== "Priced in the contract" ? 2 : 1);

export function planFacts(c, tier, section) {
  const p = planOf(c, tier);
  if (!p) return [];
  const row = (key, label, cell, o = {}) => ({ key, label, value: cell.text, muted: cell.muted, money: cell.money, included: cell.included, note: "", notBuilt: false, popular: false, ...o });
  if (section === "summary") {
    const l = p.limits ?? {};
    const per = (k) => (Number.isSafeInteger(l[k]) ? `${count(l[k])} a month` : l[k] === "unlimited" ? "Unlimited" : missing(p));
    const t = (text, money = false) => ({ text, muted: GREY.has(text), money, included: false });
    const over = OVERAGE.map(([r, label]) => { const cell = overageCell(p, r, ""); return row(`overage_${r}`, label, { ...cell, text: cell.text.trim() }); });
    const toAdd = c.automations.packs.filter((k) => k.plans?.[tier] === "add_on").length;
    return [
      row("monthly", "Monthly", t(monthly(p), true)), row("yearly", "Yearly", t(yearly(p), isAmount(p.yearly))), row("setup", "Setup fee", t(setup(p), isAmount(p.setup_fee))),
      row("minutes", "Minutes", t(per("minutes"))), row("texts", "Texts", t(per("texts"))), row("emails", "Emails", t(per("emails"))),
      ...over, row("activation", "Activation", t(activation(l, p))),
      row("automations", "Automations", t(`${included(c, tier)} included${toAdd ? `, ${toAdd} ${toAdd === 1 ? "pack" : "packs"} to add` : ""}`)),
    ];
  }
  if (section === "limits") return limitRowsFor(c, [p]).map((r) => row(r.key, r.label, r.cells[0], { note: r.note, notBuilt: r.notBuilt }));
  if (KIND[section]) {
    const rows = addonsOf(c, section).map((a) => { const { name, note } = addonName(a); return row(a.code, name, addonCell(a.plans?.[tier], a.billing), { note, popular: Boolean(a.popular) }); });
    return section === "packs" ? rows : rows.map((r, i) => [r, i]).sort((x, y) => rank(x[0]) - rank(y[0]) || x[1] - y[1]).map(([r]) => r);
  }
  if (section === "overage") return OVERAGE.filter(([r]) => c.plans.some((q) => q.overage?.[r])).map(([r, label, per]) => row(`overage_${r}`, label, overageCell(p, r, per)));
  if (section === "automation_packs") {
    return c.automations.packs.map((k) => {
      const a = c.addons.find((x) => x.code === k.addon_code);
      return row(k.code, k.name || words(k.code), packCell(c, k, tier), { count: (k.automations ?? []).length, automations: (k.automations ?? []).map((x) => x.name),
        note: PACK_NOTE[k.code] ?? "", addOn: a ? addonName(a).name : "" });
    });
  }
  return [];
}

// ---- All plans: one table per section. When Core, Nova and Apex agree on every row, they share one column.

const FIRST = { limits: "Limit", automation_addons: "Add on", service_addons: "Add on", packs: "Pack", overage: "Overage", automation_packs: "Pack" };
function merge(columns, rows) {
  const priced = columns.map((col, i) => [col, i]).filter(([col]) => !col.custom);
  if (priced.length < 2 || !rows.length) return { columns, rows };
  const same = rows.every((r) => priced.every(([, i]) => r.cells[i].text === r.cells[priced[0][1]].text));
  if (!same) return { columns, rows };
  const keep = new Set([priced[0][1], ...columns.map((col, i) => (col.custom ? i : -1)).filter((i) => i >= 0)]);
  const names = priced.map(([col]) => col.name);
  const label = names.length === columns.length ? "Every plan" : names.join(", ").replace(/, ([^,]*)$/, " and $1");
  return {
    columns: columns.map((col, i) => (i === priced[0][1] ? { ...col, key: "priced", name: label } : col)).filter((_, i) => keep.has(i)),
    rows: rows.map((r) => ({ ...r, cells: r.cells.filter((_, i) => keep.has(i)) })),
  };
}
export function allPlans(c, section) {
  const plans = plansOf(c);
  const columns = plans.map((p) => ({ key: p.tier, name: nameOf(p), custom: custom(p) }));
  if (section === "summary") {
    return { cards: plans.map((p) => ({ key: p.tier, name: nameOf(p), tag: custom(p) ? "Priced per business" : "",
      rows: planFacts(c, p.tier, "summary").filter((r) => ["monthly", "yearly", "setup", "minutes", "texts", "emails"].includes(r.key)) })) };
  }
  let rows;
  if (section === "limits") rows = limitRowsFor(c, plans);
  else if (KIND[section]) rows = addonsOf(c, section).map((a) => { const { name, note } = addonName(a); return { key: a.code, label: name, note, notBuilt: false, popular: Boolean(a.popular), cells: plans.map((p) => ({ plan: p.tier, ...addonCell(a.plans?.[p.tier], a.billing) })) }; });
  else if (section === "overage") rows = OVERAGE.filter(([r]) => plans.some((q) => q.overage?.[r])).map(([r, label, per]) => ({ key: `overage_${r}`, label, note: "", notBuilt: false, cells: plans.map((p) => ({ plan: p.tier, ...overageCell(p, r, per) })) }));
  else if (section === "automation_packs") rows = c.automations.packs.map((k) => ({ key: k.code, label: k.name || words(k.code), note: PACK_NOTE[k.code] ?? "", notBuilt: false,
    count: (k.automations ?? []).length, automations: (k.automations ?? []).map((x) => x.name), cells: plans.map((p) => ({ plan: p.tier, ...packCell(c, k, p.tier) })) }));
  else rows = [];
  const merged = section === "packs" || section === "overage" ? merge(columns, rows) : { columns, rows };
  return { first: FIRST[section] ?? "Item", ...merged };
}
