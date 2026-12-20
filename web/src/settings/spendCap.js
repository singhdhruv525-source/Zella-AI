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

// the typed amount: dollars, $0 or more, at most 2 decimals; commas only between groups of three ("1,500", never "1,2",
// which would save a different cap than the one typed); no maximum: any amount whose cents are exact here (up to
// $90,071,992,547,409.91), read digit by digit so nothing is rounded. raising: above the cap now (or any amount above
// $0 when there is no cap yet), so the warning and a confirmation come first
export function spendCapCheck(text, max) {
  const m = /^(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?$/.exec(String(text ?? "").trim());
  const big = m ? BigInt(m[1].replace(/,/g, "")) * 100n + BigInt((m[2] ?? "").padEnd(2, "0")) : null;
  const cents = big != null && big <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(big) : null;
  if (cents == null) return { cents: null, problem: "Enter an amount in dollars, $0 or more.", raising: false };
  const now = capCents(max);
  return { cents, problem: "", raising: now == null ? cents > 0 : cents > now };
}

// cents as the amount typed in the box, exactly ("1500", "1500.5" never "1500.4999..."); no cap: empty
export function spendCapInput(cents) {
  if (!Number.isSafeInteger(cents) || cents < 0) return "";
  const b = BigInt(cents), f = b % 100n;
  return f ? `${b / 100n}.${String(f).padStart(2, "0")}` : `${b / 100n}`;
}

// the database has the owner's setter (sql/zella_spend_cap_owner.sql): its read names the plan's default. The earlier
// read (D-106) answers without it, and there the setter doesn't exist, so the form isn't offered
export const spendCapSettable = (max) => max != null && typeof max === "object" && Object.hasOwn(max, "plan_default_cents");

// whether saving needs the warning and a confirmation, decided on the cap read again just before saving (another tab
// may have changed it); when that read failed, it asks
export const spendCapNeedsConfirm = (text, fresh, readFailed) => Boolean(readFailed) || spendCapCheck(text, fresh).raising;

const RES = { minutes: "minutes", texts: "texts", emails: "emails" };
const andList = (items) => (items.length > 1 ? `${items.slice(0, -1).join(", ")} and ${items[items.length - 1]}` : items.join(""));

// what the save bar says after zella_owner_spend_cap_set answered
export function spendCapSaved(r) {
  const amount = dollars(capCents(r) ?? 0);
  if (r?.result === "unchanged") return `No change: your monthly spend cap is already ${amount}.`;
  const rows = (Array.isArray(r?.auto_reload_lowered) ? r.auto_reload_lowered : []).filter((x) => RES[x?.resource]);
  const names = (list) => list.map((x) => RES[x.resource]);
  if (capCents(r) === 0) return `Saved. Your monthly spend cap is ${amount}.${rows.length ? ` Auto reload for ${andList(names(rows))} is now off.` : ""}`;
  // a cap below the price of the pack auto reload buys switches that auto reload off (enabled false)
  const lowered = names(rows.filter((x) => x.enabled !== false)), off = names(rows.filter((x) => x.enabled === false));
  const down = !lowered.length ? "" : lowered.length > 1 ? ` Your auto reload limits for ${andList(lowered)} were lowered to it.` : ` Your auto reload limit for ${lowered[0]} was lowered to it.`;
  const stopped = !off.length ? "" : ` Auto reload for ${andList(off)} is now off: the cap is below the price of ${off.length > 1 ? "their packs" : "its pack"}.`;
  return `Saved. Your monthly spend cap is ${amount}.${down}${stopped}`;
}
