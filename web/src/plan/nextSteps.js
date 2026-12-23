// What a plan sets for the later Create Business steps (the Plan and pricing step is step 2; owner, 15 Dec 2026: "phone
// number locsation everything is according to the plan"). Every number and price is the price list's, from the
// database's read (zella_plan_step_next_steps); nothing here is typed in. Pure, so it is tested without a browser.
import { moneyText } from "../lib/money.js";

const count = (v) => Number(v).toLocaleString("en-US");
const isNum = (v) => Number.isFinite(Number(v)) && v !== null && v !== "";
const price = (c) => moneyText(c, "USD").replace(/\.0+$/, "");
const plural = (n, one, many) => `${count(n)} ${Number(n) === 1 ? one : many}`;
// an extra one's terms: its price beside it (the owner's billing words, 4 Dec 2026: "/month" beside a price), and the
// most a business may add when the price list states one (CodeAnt on #848: Core adds up to 2 more numbers)
function extra(x, noun) {
  if (!x) return "";
  const most = isNum(x.max_quantity) && Number(x.max_quantity) > 0 ? `, up to ${count(x.max_quantity)} more` : "";
  if (x.availability === "price" && isNum(x.price_cents)) return Number(x.price_cents) === 0 ? ` More ${noun}: no charge${most}.` : ` More ${noun}: ${price(x.price_cents)}/month each${most}.`;
  if (x.availability === "not_available") return ` No more ${noun} on this plan.`;
  return "";
}

// the rows for one plan: [icon, the later step, what this plan gives there]
export function nextStepRows(plan) {
  if (!plan || typeof plan !== "object") return [];
  const rows = [];
  if (isNum(plan.phone_numbers)) rows.push(["call", "Phone number", `${plural(plan.phone_numbers, "number", "numbers")} included.${extra(plan.extra_phone_number, "numbers")}`]);
  if (isNum(plan.locations)) rows.push(["store", "Locations", `${plural(plan.locations, "location", "locations")} included.${extra(plan.extra_location, "locations")}`]);
  const voice = [isNum(plan.ai_voices) ? `${plural(plan.ai_voices, "AI voice", "AI voices")}` : "", isNum(plan.concurrent_calls) ? `up to ${plural(plan.concurrent_calls, "call", "calls")} at the same time` : ""].filter(Boolean).join(", ");
  if (voice) rows.push(["support_agent", "AI receptionist", `${voice[0].toUpperCase()}${voice.slice(1)}.`]);
  const r = plan.recordings;
  if (r?.availability === "included") rows.push(["graphic_eq", "Call recordings and transcripts", isNum(r.retention_days) ? `Included, kept ${count(r.retention_days)} days.` : "Included."]);
  else if (r?.availability === "price" && isNum(r.price_cents)) rows.push(["graphic_eq", "Call recordings and transcripts", `An add-on, ${price(r.price_cents)}/month.`]);
  else if (r?.availability === "not_available") rows.push(["graphic_eq", "Call recordings and transcripts", "Not on this plan."]);
  // unlimited only when the database says so; no users limit in the price list leaves the row out (CodeAnt on #848)
  if (plan.users_unlimited === true) rows.push(["group", "Team", "Unlimited users."]);
  else if (isNum(plan.users)) rows.push(["group", "Team", `${plural(plan.users, "user", "users")}.${extra(plan.extra_user, "users")}`]);
  const packs = Array.isArray(plan.packs) ? plan.packs : [];
  const industryPack = (p) => /^industry_/.test(p.code);
  // "Every industry pack" only when every industry pack is included; when only some are, those are named (CodeAnt on #848)
  const industries = packs.filter(industryPack);
  const everyIndustry = industries.length > 0 && industries.every((p) => p.inclusion === "included");
  const has = packs.filter((p) => p.inclusion === "included" && !(everyIndustry && industryPack(p))).map((p) => p.name);
  const add = packs.filter((p) => p.inclusion === "add_on" && isNum(p.price_cents)).map((p) => `${p.name} ${price(p.price_cents)}/month`);
  // a pack this plan doesn't offer is said, never left out (AI call-back on Core and Nova; CodeAnt on #848)
  const none = packs.filter((p) => p.inclusion === "not_available").map((p) => p.name);
  // the business's own industry pack; another industry's at the price list's price when it sets one (CodeAnt on #848)
  const other = packs.find((p) => industryPack(p) && p.inclusion === "if_own_industry" && isNum(p.price_cents));
  const industry = everyIndustry ? "Every industry pack."
    : packs.some((p) => p.inclusion === "if_own_industry") ? `The business's own industry pack${other ? `, another industry's pack ${price(other.price_cents)}/month` : ""}.` : "";
  const runs = plan.automation_runs_unlimited === true ? "Unlimited runs." : isNum(plan.automation_runs) ? `Up to ${count(plan.automation_runs)} runs per month.` : "";
  const auto = [runs,
    has.length ? `Included: ${has.join(", ")}.` : "", industry, add.length ? `Add-ons: ${add.join(", ")}.` : "",
    none.length ? `Not on this plan: ${none.join(", ")}.` : ""].filter(Boolean).join(" ");
  if (auto) rows.push(["bolt", "Automations", auto]);
  return rows;
}

// the read, checked: { status: "ready", plans } or { status: "none" } (no current price list)
export function readNextSteps(data) {
  if (!data || typeof data !== "object" || typeof data.plans !== "object" || data.plans === null) return { status: "error" };
  if (!data.catalog_version) return { status: "none" };
  return { status: "ready", version: data.catalog_version, plans: data.plans };
}

// the rows for the chosen plan, only from a read of the same price list as the plans shown beside them (version: the
// options' catalogVersion), and never for Custom, whose terms are set for the business on the form, not the price list's
// own row (CodeAnt on #848)
export function nextRowsFor(next, tier, version) {
  if (next?.status !== "ready" || tier === "custom") return [];
  // both sides must name the same price list: a missing version shows nothing rather than another list's rows (CodeAnt on #848)
  if (!version || !next.version || next.version !== version) return [];
  return nextStepRows(next.plans?.[tier]);
}
