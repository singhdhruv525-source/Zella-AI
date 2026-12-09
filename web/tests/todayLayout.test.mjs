// Today, industry by industry (CRM redesign batch 1; docs/superpowers/specs/2026-12-09-crm-batch1-design.md). The
// layout only orders and words what Zella Voice already has; these tests run it over all 28 industries and 5 roles.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { TODAY_FAMILY, legacyTodayLayout, todayFamily, todayLayout } from "../src/crm/todayLayout.js";
import { makeTerm } from "../src/businessWorkspace.js";

const INDUSTRIES = JSON.parse(readFileSync(new URL("./fixtures/industries.json", import.meta.url), "utf8"));
const WORDS = JSON.parse(readFileSync(new URL("./fixtures/industryWords.json", import.meta.url), "utf8"));
const CATALOG = ["scheduling", "checkins", "waitlist", "dispatch", "classes", "orders", "money", "access_vault", "tables"];
const ROLES = ["owner", "admin", "manager", "staff", "viewer"];
const caps = (ind) => Object.fromEntries(CATALOG.map((k) => [k, { enabled: ind.on.includes(k) }]));
const layoutFor = (ind, role = "owner", extra = {}) =>
  todayLayout({ industry: ind.slug, capabilities: caps(ind), role, term: makeTerm({ terminology: WORDS[ind.slug] }), isToday: true, ...extra });
const ind = (slug) => INDUSTRIES.find((i) => i.slug === slug);

// every string the layout puts on screen
function strings(l) {
  return [
    ...l.stats.map((s) => s.label),
    ...l.sections.flatMap((s) => [s.title, s.empty?.title, s.empty?.body, s.action?.label]),
    ...l.actions.map((a) => a.label),
  ].filter(Boolean);
}
const ownPhrases = (slug) => Object.values(WORDS[slug]).map((w) => w.toLowerCase());
// another industry's word, unless it is part of this industry's own words ("Service" inside "Service call")
function foreignWords(slug) {
  const own = ownPhrases(slug);
  const others = new Set(Object.entries(WORDS).filter(([s]) => s !== slug).flatMap(([, w]) => Object.values(w)));
  return [...others].map((w) => w.toLowerCase()).filter((w) => !own.some((o) => o.includes(w)));
}

test("every one of the 28 industries has a Today family", () => {
  assert.equal(INDUSTRIES.length, 28);
  for (const i of INDUSTRIES) assert.ok(TODAY_FAMILY[i.slug], `${i.slug} has no family`);
  assert.equal(todayFamily("not-an-industry"), "general");
  assert.equal(todayFamily(undefined), "general");
});

for (const i of INDUSTRIES) {
  test(`${i.slug}: only what its capabilities allow, in its own words, for every role`, () => {
    const on = (k) => i.on.includes(k);
    for (const role of ROLES) {
      const l = layoutFor(i, role);
      const stats = l.stats.map((s) => s.key);
      const sections = l.sections.map((s) => s.key);
      assert.ok(stats.length >= 3 && stats.length <= 6, `${i.slug} ${role} has ${stats.length} figures`);
      assert.equal(new Set(stats).size, stats.length, `${i.slug} ${role} repeats a figure`);
      assert.equal(new Set(sections).size, sections.length, `${i.slug} ${role} repeats a section`);
      assert.equal(sections.includes("tables"), on("tables"), `${i.slug} ${role} tables`);
      assert.equal(stats.includes("guests"), i.slug === "restaurant" || i.slug === "hospitality", `${i.slug} ${role} guests`);
      if (on("dispatch")) assert.ok(stats.includes("jobs") && stats.includes("unassigned"), `${i.slug} ${role} jobs figures`);
      if (!on("dispatch")) assert.ok(!stats.includes("jobs") && !stats.includes("unassigned") && l.list !== "jobs", `${i.slug} ${role} shows jobs`);
      if (on("dispatch")) assert.equal(l.list, "jobs", `${i.slug} leads with its jobs`);
      if (!on("checkins")) assert.ok(!stats.includes("arrived"), `${i.slug} ${role} arrived without check ins`);
      if (!on("waitlist")) assert.ok(!stats.includes("waitlist"), `${i.slug} ${role} waitlist`);
      if (!on("scheduling")) {
        assert.equal(l.list, null);
        for (const k of ["bookings", "arrived", "guests"]) assert.ok(!stats.includes(k), `${i.slug} ${k} without bookings`);
        for (const k of ["top", "upcoming", "needsRecord", "list"]) assert.ok(!sections.includes(k), `${i.slug} ${k} without bookings`);
      }
      if (!["owner", "admin", "manager"].includes(role)) assert.ok(!stats.includes("spam"), `${i.slug} ${role} sees spam`);
      if (role === "viewer") assert.deepEqual(l.actions, [], `${i.slug} viewer gets actions`);
      // no connect placeholders in the redesign: every card has a feature behind it
      assert.ok(!sections.includes("connect"));
      const text = strings(l).join(" | ").toLowerCase();
      for (const w of [...foreignWords(i.slug), "table"]) {
        if (w === "table" && on("tables")) continue;
        assert.ok(!new RegExp(`\\b${w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`).test(text), `${i.slug} ${role} says "${w}": ${text}`);
      }
      assert.ok(!/undefined|null|\{/.test(text), `${i.slug} ${role} has a broken word: ${text}`);
    }
  });
}

test("field service leads with today's jobs from the dispatch board, in its job word", () => {
  const l = layoutFor(ind("hvac"));
  assert.equal(l.family, "field");
  assert.equal(l.list, "jobs");
  assert.deepEqual(l.stats.map((s) => s.key).slice(0, 4), ["jobs", "unassigned", "callbacks", "missed"]);
  assert.equal(l.stats[0].label, "HVAC jobs today");
  assert.equal(l.sections[0].key, "list");
  assert.equal(l.sections[0].title, "Today's HVAC jobs");
  assert.equal(l.sections[0].empty.title, "No HVAC jobs today");
  assert.equal(l.actions[0].label, "New service call");
  assert.ok(l.actions[0].primary);
  assert.equal(l.arrived, "On site");
});

test("health leads with appointments and check ins, and never ranks patients", () => {
  const l = layoutFor(ind("dental"));
  assert.equal(l.family, "health");
  assert.deepEqual(l.stats.map((s) => s.key).slice(0, 2), ["bookings", "arrived"]);
  assert.equal(l.stats[1].label, "Checked in");
  assert.ok(!l.sections.some((s) => s.key === "top"));
  assert.equal(l.sections[0].title, "Today's appointments");
});

test("restaurant: reservations, guests, the waitlist and the live table layout", () => {
  const l = layoutFor(ind("restaurant"));
  assert.equal(l.family, "hospitality");
  assert.deepEqual(l.stats.map((s) => s.key).slice(0, 3), ["bookings", "guests", "waitlist"]);
  assert.deepEqual(l.sections.map((s) => s.key).slice(0, 2), ["list", "tables"]);
  assert.equal(l.stats[1].label, "Total guests");
  assert.deepEqual(l.actions.map((a) => a.key), ["book", "walkin"]);
  assert.equal(l.actions[1].label, "Seat a walk in");
  assert.equal(l.arrived, "Seated");
});

test("beauty: appointments with the stylist, regular clients near the top", () => {
  const l = layoutFor(ind("beauty-salon"));
  assert.equal(l.family, "beauty");
  assert.deepEqual(l.sections.map((s) => s.key).slice(0, 2), ["list", "top"]);
  assert.equal(l.sections[1].title, "Top clients");
  assert.ok(l.staffFirst);
  assert.deepEqual(l.actions.map((a) => a.key), ["book", "walkin"]);
  assert.equal(l.actions[1].label, "Add a walk in");
});

test("advisory leads with new leads and callbacks, then consultations and open matters", () => {
  const l = layoutFor(ind("legal"));
  assert.equal(l.family, "advisory");
  assert.deepEqual(l.stats.map((s) => s.key).slice(0, 2), ["leads", "callbacks"]);
  // callbacks and open matters side by side, then the day's consultations across the page
  assert.deepEqual(l.sections.map((s) => s.key).slice(0, 3), ["callbacks", "work", "list"]);
  assert.equal(l.sections[2].title, "Today's consultations");
  assert.equal(l.actions[0].key, "lead");
  assert.ok(l.actions[0].primary);
});

test("a business without bookings (ecommerce) leads with callbacks and open work", () => {
  const l = layoutFor(ind("ecommerce"));
  assert.equal(l.family, "commerce");
  assert.equal(l.list, null);
  assert.deepEqual(l.stats.map((s) => s.key).slice(0, 2), ["callbacks", "work"]);
  assert.deepEqual(l.sections.map((s) => s.key).slice(0, 3), ["callbacks", "tasks", "work"]);
  assert.ok(l.sections.find((s) => s.key === "work").wide);
  assert.ok(!l.actions.some((a) => a.key === "book"));
});

test("the bookings list offers its check in tab only where check ins are on", () => {
  assert.equal(layoutFor(ind("legal")).arrivedTab, false);
  assert.equal(layoutFor(ind("dental")).arrivedTab, true);
});

test("another day: no 'today' in the figures or titles", () => {
  const l = layoutFor(ind("hvac"), "owner", { isToday: false });
  assert.equal(l.stats[0].label, "HVAC jobs");
  assert.equal(l.sections[0].title, "HVAC jobs");
});

test("a business that switched dispatch off gets its bookings instead", () => {
  const i = { ...ind("hvac"), on: ["scheduling", "money"] };
  const l = layoutFor(i);
  assert.equal(l.list, "bookings");
  assert.equal(l.sections[0].title, "Today's service calls");
});

test("no capability data (older database): bookings on, dispatch off as in the menu", () => {
  const l = todayLayout({ industry: "hvac", capabilities: undefined, role: "owner", term: makeTerm({}), isToday: true });
  assert.equal(l.list, "bookings");
});

test("the live menu keeps today's Today until the redesign is switched on", () => {
  const l = legacyTodayLayout({ capabilities: caps(ind("dental")), tablesOn: false });
  assert.deepEqual(l.sections.map((s) => s.key), ["list", "activity", "week", "work", "needsRecord", "records", "top", "tasks", "upcoming", "connect"]);
  const shop = legacyTodayLayout({ capabilities: caps(ind("ecommerce")), tablesOn: false });
  assert.deepEqual(shop.sections.map((s) => s.key), ["work", "activity", "week", "records", "tasks", "connect"]);
  const r = legacyTodayLayout({ capabilities: caps(ind("restaurant")), tablesOn: true });
  assert.ok(r.sections.map((s) => s.key).includes("tables"));
});
