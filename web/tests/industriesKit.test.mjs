// The Industries pages' rules (web/src/admin/industries/industries.js), UI Kit build of the owner approved mock-up of
// 20 Dec 2026 (/dev/mockups/industries-v2 and its pages). Every status and count comes from the server's answer.
import test from "node:test";
import assert from "node:assert/strict";
import {
  BOOKING_WORDS, FILTERS, INDUSTRY_TABS, filterIndustries, filterCounts, launchWords, industryPath, readIndustryRoute,
  toDraft, draftChanged, startsWith, safetyCount, launchChoices, safetyWords, statusWords,
} from "../src/admin/industries/industries.js";

const ind = (o) => ({ id: o.slug, name: o.name, slug: o.slug, is_active: true, launchState: "launched", regulated: false, sensitive: false,
  bookingModel: "field_job", businessCount: 0, modules: [], terminology: {}, automationDefaults: null, description: "", ...o });
const LIST = [
  ind({ name: "Plumbing", slug: "plumbing", businessCount: 14 }),
  ind({ name: "Healthcare", slug: "healthcare", launchState: "not_launched", regulated: true, sensitive: true, bookingModel: "staff_appointment" }),
  ind({ name: "Hospitality", slug: "hospitality", launchState: "pilot", bookingModel: "stay" }),
  ind({ name: "Old trade", slug: "old", is_active: false }),
];

test("filters: all, launched, pilot, not launched, regulated and stopped, with counts from the list", () => {
  assert.deepEqual(FILTERS.map(([k]) => k), ["all", "launched", "pilot", "not_launched", "regulated", "inactive"]);
  assert.deepEqual(filterCounts(LIST), { all: 4, launched: 2, pilot: 1, not_launched: 1, regulated: 1, inactive: 1 });
  assert.deepEqual(filterIndustries(LIST, "regulated", "").map((i) => i.slug), ["healthcare"]);
  assert.deepEqual(filterIndustries(LIST, "all", "  heal ").map((i) => i.slug), ["healthcare"]);
  assert.deepEqual(filterIndustries(LIST, "inactive", "").map((i) => i.slug), ["old"]);
});

test("launch words: a status the server didn't send is Not known, never Launched", () => {
  assert.deepEqual(launchWords("launched"), { tone: "success", word: "Launched" });
  assert.deepEqual(launchWords("pilot"), { tone: "info", word: "Pilot" });
  assert.deepEqual(launchWords("not_launched"), { tone: "neutral", word: "Not launched" });
  assert.deepEqual(launchWords(undefined), { tone: "neutral", word: "Launch status not known" });
  assert.equal(statusWords(ind({ is_active: false })).word, "Not offered");
});

test("addresses: /industries, /industries/<slug>, /industries/<slug>/<tab>; an unknown tab opens Overview", () => {
  assert.equal(industryPath(null), "/industries");
  assert.equal(industryPath("plumbing"), "/industries/plumbing");
  assert.equal(industryPath("plumbing", "modules"), "/industries/plumbing/modules");
  assert.equal(industryPath("plumbing", "overview"), "/industries/plumbing");
  assert.deepEqual(readIndustryRoute("plumbing", "words"), { slug: "plumbing", tab: "words" });
  assert.deepEqual(readIndustryRoute("plumbing", "nope"), { slug: "plumbing", tab: "overview" });
  assert.deepEqual(readIndustryRoute(null, null), { slug: null, tab: "overview" });
  assert.deepEqual(INDUSTRY_TABS.map(([k]) => k), ["overview", "crm", "words", "ai", "modules", "records", "automations", "look", "activity"]);
});

test("the draft: only what the industry save sends, and a change is seen", () => {
  const p = LIST[0];
  const d = toDraft({ ...p, modules: [{ id: "m1", name: "Calls", slug: "calls", description: "x", is_active: true }], terminology: { customer: "Customer" } });
  assert.deepEqual(d.modules, [{ id: "m1", name: "Calls", slug: "calls", description: "x", isActive: true }]);
  assert.equal(draftChanged(p, toDraft(p)), false);
  assert.equal(draftChanged(p, { ...toDraft(p), description: "new" }), true);
});

test("what every business starts with, in words, from the industry's own data", () => {
  const p = ind({ name: "Plumbing", slug: "plumbing", terminology: { customers: "Customers", staff_plural: "Technicians" },
    modules: [{ is_active: true }, { is_active: true }, { is_active: false }], automationDefaults: { a: { enabled: true }, b: { enabled: false } }, safetyLineCount: 2 });
  const rows = Object.fromEntries(startsWith(p));
  assert.equal(rows.Booking, "Jobs at the customer's place");
  assert.equal(rows["Customers are called"], "Customers");
  assert.equal(rows["Team members are called"], "Technicians");
  assert.equal(rows["Modules offered"], "2 of 3");
  assert.equal(rows["Automations on at start"], "1 of 2");
  assert.equal(rows["Safety lines"], "2 lines");
  // nothing set: left empty, so Facts shows the small dash with a spoken "Not set" (D-317), never an empty cell or 0
  const empty = Object.fromEntries(startsWith(ind({ bookingModel: null })));
  assert.equal(empty.Booking, null);
  assert.equal(empty["Customers are called"], null);
  assert.equal(empty["Automations on at start"], "The standard set");
  assert.equal(empty["Safety lines"], "Not known");
  assert.ok(BOOKING_WORDS.consultation);
});

test("safety lines are counted by their non blank lines", () => {
  assert.equal(safetyCount("- one\n\n- two\n  \n"), 2);
  assert.equal(safetyCount(""), 0);
  assert.equal(safetyCount(null), 0);
  assert.equal(safetyWords(2), "2 lines");
  assert.equal(safetyWords(1), "1 line");
  assert.equal(safetyWords(0), "None yet");
});

test("launch status choices: the current one is marked; a regulated industry going live needs the legal review tick", () => {
  const c = launchChoices(LIST[1]);
  assert.deepEqual(c.choices.map((x) => x.value), ["not_launched", "pilot", "launched"]);
  assert.equal(c.current, "not_launched");
  assert.equal(c.needsLegal("pilot"), true);
  assert.equal(c.needsLegal("not_launched"), false);
  assert.equal(launchChoices(LIST[0]).needsLegal("launched"), false);
});

import { offeredWords, moduleTiles } from "../src/admin/industries/modules.js";

test("Modules & features: where a module is offered, and the three numbers, from modules_overview", () => {
  assert.equal(offeredWords({ offeredIn: Array(28).fill("x") }, 28), "All 28 industries");
  assert.equal(offeredWords({ offeredIn: ["Plumbing", "HVAC"] }, 28), "2 of 28 industries");
  assert.equal(offeredWords({ offeredIn: [] }, 28), "Not offered");
  assert.equal(offeredWords({ offeredIn: ["Plumbing"] }, undefined), "1 industry");
  const data = { industries: 28, modules: [{ offeredIn: Array(28).fill("x"), hiddenIn: [] }, { offeredIn: ["a"], hiddenIn: ["b", "c"] }] };
  assert.deepEqual(moduleTiles(data), [["Modules", "2"], ["Offered in every industry", "1 of 2"], ["Switched off somewhere", "1"]]);
  assert.deepEqual(moduleTiles(null), [["Modules", "Not available"], ["Offered in every industry", "Not available"], ["Switched off somewhere", "Not available"]]);
});

import { readFileSync } from "node:fs";
const srcOf = (f) => readFileSync(new URL(`../src/admin/industries/${f}`, import.meta.url), "utf8");

test("the industry page keeps the old page's rules: switching a module off lists who loses it and asks for a reason", () => {
  const d = srcOf("IndustryDetail.jsx");
  assert.match(d, /const losing = modulesLosingUsers\(industry\.modules, draft\.modules, usage\);/);
  assert.match(d, /if \(losing\.length\) return setConfirm\(\{ kind: "modules", losing \}\);/);
  // counting failed or still counting: never saved as "nobody loses it"
  assert.match(d, /if \(off && usage === undefined\) return setError/);
  assert.match(d, /if \(off && usage === null\) return setError/);
  // a business started using the module meanwhile: counted again, the draft kept
  assert.match(d, /if \(err\?\.status === 409\) \{ setUsageTick/);
  // sensitive off needs the typed word, as before
  assert.match(d, /word=\{confirm\.sensitive \? undefined : "TURN OFF"\}/);
});

test("launch status and safety lines: owner only on screen, the database decides, a reason and the legal tick are asked for", () => {
  const dlg = srcOf("IndustryDialogs.jsx");
  assert.match(dlg, /callOwnerFunction\("industry_status_set", \{ industryId: industry\.id, launchState: to, expectedLaunchState: c\.current, reason: reason\.trim\(\), legalReview: legal \}\)/);
  assert.match(dlg, /if \(legalNeeded && !legal\) return setError/);
  assert.match(dlg, /callOwnerFunction\("industry_safety_save", \{ industryId: industry\.id, lines, expectedMd5: d\.md5 \?\? null, reason: reason\.trim\(\), legalReview: legal \}\)/);
  assert.match(dlg, /if \(industry\.regulated && !legal\) return setMsg/);
  // only an owner sees the editor; everyone else reads the lines
  assert.match(dlg, /const canEdit = owner && d\?\.can_edit !== false;/);
  const detail = srcOf("IndustryDetail.jsx");
  assert.match(detail, /\{owner && industry\.launchState != null && \(/);
});
