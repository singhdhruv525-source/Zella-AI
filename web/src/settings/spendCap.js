// Settings > Billing and subscription > Spend cap: the words and checks of the owner's monthly spend cap (owner decision
// D-277, 9 Dec 2026: the business owner raises their own cap, with no maximum; the plan's default, $100 Core, $300 Nova,
// $600 Apex, is where it starts). Pure, so it is tested without a browser (tests/spendCap.test.mjs). The database
// decides who may change it and stores it (zella_owner_spend_cap_set, sql/zella_spend_cap_owner.sql).

// the owner's own words, shown whenever the cap goes up (D-277)
export const SPEND_CAP_WARNING = "Charges above your plan are billed up to this amount each month.";

const dollars = (cents) => `$${(cents / 100).toLocaleString("en-US", { minimumFractionDigits: cents % 100 ? 2 : 0, maximumFractionDigits: 2 })}`;
const capCents = (max) => (Number.isSafeInteger(max?.max_cents) && max.max_cents >= 0 ? max.max_cents : null);
// platform: the answer before sql/zella_spend_cap_owner.sql, the one limit Zella Voice set for every business
const SET_BY = { owner: "You", override: "Zella Voice", plan: "Your plan's default", none: "Your plan has no default cap", platform: "Zella Voice, for every business" };

// zella_auto_reload_cap_max's answer in words; a broken answer never reads as a cap
export function spendCapView(max) {
  const cents = capCents(max);
  const def = Number.isSafeInteger(max?.plan_default_cents) && max.plan_default_cents >= 0 ? max.plan_default_cents : null;
  return { amount: cents == null ? "No cap set" : `${dollars(cents)} a month`, setBy: SET_BY[max?.source] ?? "Unknown",
    planDefault: def == null ? "None" : `${dollars(def)} a month`, cents };
}

// the typed amount: dollars, $0 or more, at most 2 decimals, commas allowed; no maximum. raising: above the cap now
// (or any amount above $0 when there is no cap yet), so the warning and a confirmation come first
export function spendCapCheck(text, max) {
  const t = String(text ?? "").trim().replace(/,/g, "");
  const cents = /^\d{1,13}(\.\d{1,2})?$/.test(t) ? Math.round(Number(t) * 100) : null;
  if (cents == null || !Number.isSafeInteger(cents)) return { cents: null, problem: "Enter an amount in dollars, $0 or more.", raising: false };
  const now = capCents(max);
  return { cents, problem: "", raising: now == null ? cents > 0 : cents > now };
}

const RES = { minutes: "minutes", texts: "texts", emails: "emails" };
const andList = (items) => (items.length > 1 ? `${items.slice(0, -1).join(", ")} and ${items[items.length - 1]}` : items.join(""));

// what the save bar says after zella_owner_spend_cap_set answered
export function spendCapSaved(r) {
  const amount = dollars(capCents(r) ?? 0);
  if (r?.result === "unchanged") return `No change: your monthly spend cap is already ${amount}.`;
  const lowered = (Array.isArray(r?.auto_reload_lowered) ? r.auto_reload_lowered : []).map((x) => RES[x?.resource]).filter(Boolean);
  const after = !lowered.length ? "" : capCents(r) === 0 ? ` Auto reload for ${andList(lowered)} is now off.`
    : lowered.length > 1 ? ` Your auto reload limits for ${andList(lowered)} were lowered to it.` : ` Your auto reload limit for ${lowered[0]} was lowered to it.`;
  return `Saved. Your monthly spend cap is ${amount}.${after}`;
}
