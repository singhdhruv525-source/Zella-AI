// What a plan sets for the later Create Business steps (Plan and pricing is step 2; owner, 15 Dec 2026): every number
// and price comes from the database's read of the price list (zella_plan_step_next_steps), in the owner's billing words.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { nextRowsFor, nextStepRows, readNextSteps } from "../src/plan/nextSteps.js";

const CORE = { phone_numbers: 1, locations: 1, users: 2, ai_voices: 2, concurrent_calls: 2, automation_runs: 1000,
  extra_phone_number: { availability: "price", price_cents: 1500 }, extra_location: { availability: "not_available", price_cents: null },
  extra_user: { availability: "price", price_cents: 1500 }, recordings: { availability: "price", price_cents: 1900, retention_days: null },
  packs: [{ code: "essentials", name: "Essentials", inclusion: "included" }, { code: "follow_up_plus", name: "Follow-up Plus", inclusion: "add_on", price_cents: 1900 },
    { code: "industry_events", name: "Industry pack: Events", inclusion: "if_own_industry", price_cents: 1900 }, { code: "ai_call_back", name: "AI call-back", inclusion: "not_available" }] };
const APEX = { ...CORE, automation_runs: 6000, phone_numbers: 3, locations: 3, users: null, users_unlimited: true, ai_voices: 12, extra_user: { availability: "included" },
  extra_location: { availability: "price", price_cents: 3900 }, recordings: { availability: "included", retention_days: 90 },
  packs: [{ code: "essentials", name: "Essentials", inclusion: "included" }, { code: "industry_events", name: "Industry pack: Events", inclusion: "included" }, { code: "ai_call_back", name: "AI call-back", inclusion: "included" }] };
const rows = (p) => Object.fromEntries(nextStepRows(p).map(([, k, v]) => [k, v]));

test("Core: what each later step gets, with prices beside them", () => {
  const r = rows(CORE);
  assert.equal(r["Phone number"], "1 number included. More numbers: $15/month each.");
  assert.equal(r.Locations, "1 location included. No more locations on this plan.");
  assert.equal(r["AI receptionist"], "2 AI voices, up to 2 calls at the same time.");
  assert.equal(r["Call recordings and transcripts"], "An add-on, $19/month.");
  assert.equal(r.Team, "2 users. More users: $15/month each.");
  // CodeAnt on #848 (nextSteps.js:36): the price of another industry's pack is the price list's, shown beside it
  // CodeAnt on #848 (nextSteps.js:43): a pack this plan doesn't offer is said, never left out (AI call-back on Core)
  assert.equal(r.Automations, "Up to 1,000 runs per month. Included: Essentials. The business's own industry pack, another industry's pack $19/month. Add-ons: Follow-up Plus $19/month. Not on this plan: AI call-back.");
});

test("Apex: unlimited users, recordings kept 90 days, every industry pack, nothing priced that's included", () => {
  const r = rows(APEX);
  assert.equal(r.Team, "Unlimited users.");
  assert.equal(r["Call recordings and transcripts"], "Included, kept 90 days.");
  assert.equal(r.Locations, "3 locations included. More locations: $39/month each.");
  assert.equal(r.Automations, "Up to 6,000 runs per month. Included: Essentials, AI call-back. Every industry pack.");
});

test("a part the read doesn't give is left out, never guessed", () => {
  assert.deepEqual(nextStepRows(null), []);
  assert.deepEqual(Object.keys(rows({ locations: 2 })), ["Locations"]);
  assert.equal(rows({ phone_numbers: 1, extra_phone_number: { availability: "price", price_cents: 0 } })["Phone number"], "1 number included. More numbers: no charge.");
});

test("the read: a current price list, none, or a failed read", () => {
  assert.deepEqual(readNextSteps({ catalog_version: "v11", plans: { core: CORE } }), { status: "ready", version: "v11", plans: { core: CORE } });
  assert.equal(readNextSteps({ catalog_version: null, plans: {} }).status, "none");
  assert.equal(readNextSteps(null).status, "error");
  assert.equal(readNextSteps({ catalog_version: "v11" }).status, "error");
});

test("the plan choice reads it from the database and says when it couldn't", () => {
  const s = readFileSync(new URL("../src/plan/PlanCards.jsx", import.meta.url), "utf8");
  assert.match(s, /supabase\.rpc\("zella_plan_step_next_steps"\)/);
  assert.match(s, /couldn't be read\. The plan can still be chosen and saved\./);
  assert.doesNotMatch(readFileSync(new URL("../src/plan/nextSteps.js", import.meta.url), "utf8"), /\b(1900|2900|3900|1500)\b/);
});

// CodeAnt on #848 (PlanCards.jsx:46 and :52): the rows shown are the read of the same price list as the plans beside them,
// and never the price list's own row for Custom, whose terms are set for the business on the form
test("the rows shown: the same price list only, and never a catalog row for Custom", () => {
  const next = { status: "ready", version: "v11", plans: { core: CORE, custom: CORE } };
  assert.equal(nextRowsFor(next, "core", "v11").length, nextStepRows(CORE).length);
  assert.deepEqual(nextRowsFor(next, "core", "v12"), [], "a newer price list beside an older read: nothing from the older one");
  assert.deepEqual(nextRowsFor(next, "custom", "v11"), []);
  assert.deepEqual(nextRowsFor({ status: "error" }, "core", "v11"), []);
  const s = readFileSync(new URL("../src/plan/PlanCards.jsx", import.meta.url), "utf8");
  assert.match(s, /useNextSteps\(options\?\.catalogVersion\)/, "read again when the price list changes");
  assert.match(s, /\}, \[version\]\);/);
  assert.match(s, /A Custom plan's later steps follow the terms set below/);
});

// CodeAnt on #848 (CreateBusinessWizard.css:989, PlanOptions.jsx:49): the kit's switch and a link button keep their drawn
// size, with a touch area of at least 44px around them (UX-19), in the wizard and on the plan step
test("the kit's switch and link button have a 44px touch area", () => {
  const css = readFileSync(new URL("../src/styles/components.css", import.meta.url), "utf8");
  // (the same rule also covers the signup day picker, .zv-hours, CodeAnt on PR 940)
  assert.match(css, /:is\(\.wiz, \.ps(, \.zv-hours)?\) :is\(\[data-slot="switch"\], \[data-slot="button"\]\[data-variant="link"\]\)::after \{[^}]*min-width: var\(--zella-tap-min\); min-height: var\(--zella-tap-min\);/);
});

// CodeAnt on #848 (sql:74-76): the most a business may add is said beside an extra's price, so the row never promises
// more than the add-on rules take (Core: up to 2 more numbers)
test("an extra's most a business may add is said beside its price", () => {
  const r = rows({ ...CORE, extra_phone_number: { availability: "price", price_cents: 1500, max_quantity: 2 }, extra_user: { availability: "price", price_cents: 1500, max_quantity: 1 } });
  assert.equal(r["Phone number"], "1 number included. More numbers: $15/month each, up to 2 more.");
  assert.equal(r.Team, "2 users. More users: $15/month each, up to 1 more.");
  assert.equal(rows(CORE)["Phone number"], "1 number included. More numbers: $15/month each.", "no stated most: none said");
});

// CodeAnt on #848 (sql:70): a plan with unlimited automation runs says so
test("unlimited automation runs are said, never left out", () => {
  assert.equal(rows({ ...APEX, automation_runs: null, automation_runs_unlimited: true }).Automations,
    "Unlimited runs. Included: Essentials, AI call-back. Every industry pack.");
});

// CodeAnt on #848 (nextSteps.js:39): "Every industry pack" only when every industry pack is included; when only some
// are, those are named, and the rest are said as they are
test("industry packs: every one only when all are included, else the included ones by name", () => {
  const ind = (code, name, inclusion, extra = {}) => ({ code, name, inclusion, ...extra });
  const mixed = { packs: [ind("essentials", "Essentials", "included"), ind("industry_events", "Industry pack: Events", "included"),
    ind("industry_restaurants_walk_ins", "Industry pack: Restaurants", "not_available"), ind("industry_education_tours", "Industry pack: Education", "add_on", { price_cents: 1900 })] };
  assert.equal(rows(mixed).Automations, "Included: Essentials, Industry pack: Events. Add-ons: Industry pack: Education $19/month. Not on this plan: Industry pack: Restaurants.");
  const all = { packs: [ind("industry_events", "Industry pack: Events", "included"), ind("industry_restaurants_walk_ins", "Industry pack: Restaurants", "included")] };
  assert.equal(rows(all).Automations, "Every industry pack.");
  const own = { packs: [ind("industry_events", "Industry pack: Events", "included"), ind("industry_restaurants_walk_ins", "Industry pack: Restaurants", "if_own_industry")] };
  assert.equal(rows(own).Automations, "Included: Industry pack: Events. The business's own industry pack.");
});

// CodeAnt on #848 (nextSteps.js:32): users is null both when unlimited and when the price list has no users limit; only
// the database's users_unlimited says unlimited, and an unstated limit leaves the Team row out
test("users: unlimited only when the database says so; no limit stated leaves the Team row out", () => {
  const rows = (p) => Object.fromEntries(nextStepRows(p).map(([, k, v]) => [k, v]));
  assert.equal(rows({ ...CORE, users: null, users_unlimited: true }).Team, "Unlimited users.");
  assert.equal(rows({ ...CORE, users: null }).Team, undefined);
  assert.equal(rows({ ...CORE, users: null, users_unlimited: false }).Team, undefined);
});

// CodeAnt on #848 (4992280390): a pack the plan has no row for comes with no inclusion; it is never counted as included,
// so "Every industry pack" needs every industry pack to say included
test("an industry pack with no inclusion for the plan: never every industry pack", () => {
  const rows = (p) => Object.fromEntries(nextStepRows(p).map(([, k, v]) => [k, v]));
  const ind = (code, name, inclusion) => ({ code, name, inclusion });
  const gap = { packs: [ind("industry_events", "Industry pack: Events", "included"), ind("industry_restaurants_walk_ins", "Industry pack: Restaurants", null)] };
  assert.doesNotMatch(rows(gap).Automations ?? "", /Every industry pack/);
  assert.match(rows(gap).Automations, /Included: Industry pack: Events\./);
});

// CodeAnt on #848 (4992280398): the rows show only beside plans of the same price list; when either version is missing,
// nothing is shown rather than rows from a read that may be another price list's
test("next steps need the same price list version on both sides", () => {
  const next = { status: "ready", version: "v11", plans: { core: { phone_numbers: 1 } } };
  assert.equal(nextRowsFor(next, "core", "v11").length, 1);
  assert.deepEqual(nextRowsFor(next, "core", null), [], "the options name no version");
  assert.deepEqual(nextRowsFor(next, "core", undefined), []);
  assert.deepEqual(nextRowsFor({ ...next, version: null }, "core", "v11"), [], "the read names no version");
});
