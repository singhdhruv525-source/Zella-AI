// Calls, its own page again (owner, 9 Dec 2026, D-274; CRM redesign batch 1). It only orders and words what the Calls
// page already has: the six filters the server pages by (zella_calls_page's p_filter), the missed calls still waiting
// for a follow up it returns, the call's own pane, New callback, and links to the Inbox group. 28 industries x 5 roles.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { CALL_FILTER_KEYS, callsLayout } from "../src/crm/callsLayout.js";
import { makeTerm } from "../src/businessWorkspace.js";

const INDUSTRIES = JSON.parse(readFileSync(new URL("./fixtures/industries.json", import.meta.url), "utf8"));
const WORDS = JSON.parse(readFileSync(new URL("./fixtures/industryWords.json", import.meta.url), "utf8"));
const ROLES = ["owner", "admin", "manager", "staff", "viewer"];
const layoutFor = (slug, role = "owner", missedOpen = 0, focus) => callsLayout({ industry: slug, role, term: makeTerm({ terminology: WORDS[slug] }), missedOpen, focus });
const strings = (l) => [l.title, l.line, l.empty.all.title, l.empty.all.body, l.empty.filtered.title, l.empty.filtered.body,
  ...l.filters.map(([, label]) => label), ...l.actions.map((a) => a.label), ...l.links.map((x) => x.label)];
function foreignWords(slug) {
  const own = Object.values(WORDS[slug]).map((w) => w.toLowerCase());
  const others = new Set(Object.entries(WORDS).filter(([s]) => s !== slug).flatMap(([, w]) => Object.values(w)));
  return [...others].map((w) => w.toLowerCase()).filter((w) => !own.some((o) => o.includes(w)));
}

test("the server's six call filters, nothing invented", () => {
  assert.deepEqual([...CALL_FILTER_KEYS].sort(), ["ai", "all", "answered", "human", "missed", "recorded"]);
});

for (const ind of INDUSTRIES) {
  test(`${ind.slug}: calls in its own words and order, for every role`, () => {
    for (const role of ROLES) {
      const l = layoutFor(ind.slug, role, 2);
      const keys = l.filters.map(([k]) => k);
      assert.deepEqual([...keys].sort(), [...CALL_FILTER_KEYS].sort());
      assert.equal(l.initial, keys[0], "the page opens on its first tab");
      if (role === "viewer") assert.deepEqual(l.actions, []);
      else assert.deepEqual(l.actions.map((a) => a.key), ["callback"]);
      const text = strings(l).join(" | ").toLowerCase();
      for (const w of [...foreignWords(ind.slug), "table"]) {
        assert.ok(!new RegExp(`\\b${w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`).test(text), `${ind.slug} ${role} says "${w}": ${text}`);
      }
      assert.ok(!/undefined|null|\{/.test(text), text);
    }
  });
}

test("labels: All, Missed, Needs a person, AI answered, Answered, Recordings", () => {
  const l = Object.fromEntries(layoutFor("other").filters);
  assert.deepEqual(l, { all: "All", missed: "Missed", human: "Needs a person", ai: "AI answered", answered: "Answered", recorded: "Recordings" });
});

test("field service opens on Missed (a missed call is a lost job); health puts Needs a person second", () => {
  assert.deepEqual(layoutFor("hvac").filters.map(([k]) => k), ["missed", "all", "human", "ai", "answered", "recorded"]);
  assert.equal(layoutFor("plumbing").initial, "missed");
  assert.deepEqual(layoutFor("dental").filters.map(([k]) => k).slice(0, 3), ["all", "human", "missed"]);
  assert.deepEqual(layoutFor("legal").filters.map(([k]) => k).slice(0, 3), ["all", "missed", "human"]);
});

test("Today's Missed calls figure opens Calls on Missed, whatever the family", () => {
  assert.equal(layoutFor("dental", "owner", 0, "missed").initial, "missed");
  assert.equal(layoutFor("dental", "owner", 0, "nonsense").initial, "all");
});

test("the line says how many missed calls still wait for a follow up, in the industry's word otherwise", () => {
  assert.equal(layoutFor("dental", "owner", 2).line, "2 missed calls still waiting for a follow up");
  assert.equal(layoutFor("dental", "owner", 1).line, "1 missed call still waiting for a follow up");
  assert.equal(layoutFor("dental", "owner", 0).line, "Every call from your patients, what came of it, and who is following up");
});

test("links to the rest of the Inbox group", () => {
  assert.deepEqual(layoutFor("hvac").links.map((x) => x.page), ["inbox", "callbacks"]);
});
