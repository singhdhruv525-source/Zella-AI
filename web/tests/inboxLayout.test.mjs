// The Inbox, industry by industry (CRM redesign batch 1; docs/superpowers/specs/2026-12-09-crm-batch1-design.md, Inbox).
// It only orders and words the Inbox's existing filters (zella_inbox_page's p_filter) and links; run over 28 industries
// and 5 roles.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { INBOX_FILTER_KEYS, inboxLayout } from "../src/crm/inboxLayout.js";
import { makeTerm } from "../src/businessWorkspace.js";

const INDUSTRIES = JSON.parse(readFileSync(new URL("./fixtures/industries.json", import.meta.url), "utf8"));
const WORDS = JSON.parse(readFileSync(new URL("./fixtures/industryWords.json", import.meta.url), "utf8"));
const ROLES = ["owner", "admin", "manager", "staff", "viewer"];
const layoutFor = (slug, role = "owner", unread = 0) => inboxLayout({ industry: slug, role, term: makeTerm({ terminology: WORDS[slug] }), unread });
const strings = (l) => [l.title, l.line, l.unknown, l.sender, l.empty.all.title, l.empty.all.body, l.empty.filtered.title, l.empty.filtered.body,
  ...l.filters.map(([, label]) => label), ...l.actions.map((a) => a.label), ...l.links.map((x) => x.label)].filter(Boolean);
function foreignWords(slug) {
  const own = Object.values(WORDS[slug]).map((w) => w.toLowerCase());
  const others = new Set(Object.entries(WORDS).filter(([s]) => s !== slug).flatMap(([, w]) => Object.values(w)));
  return [...others].map((w) => w.toLowerCase()).filter((w) => !own.some((o) => o.includes(w)));
}

test("the server's seven filters, nothing invented", () => {
  assert.deepEqual([...INBOX_FILTER_KEYS].sort(), ["all", "calls", "email", "human", "missed", "sms", "unread"]);
});

for (const ind of INDUSTRIES) {
  test(`${ind.slug}: the inbox in its own words and order, for every role`, () => {
    for (const role of ROLES) {
      const l = layoutFor(ind.slug, role, 3);
      const keys = l.filters.map(([k]) => k);
      assert.deepEqual([...keys].sort(), [...INBOX_FILTER_KEYS].sort(), `${ind.slug} ${role} filters`);
      assert.equal(keys[0], "all", "All comes first");
      assert.equal(keys[1], "unread", "Unread comes second");
      assert.equal(l.counts.unread, 3);
      // other filters have no count from the server: never a made up one
      for (const k of keys.filter((k) => k !== "unread")) assert.equal(l.counts[k], null, `${ind.slug} ${k} count`);
      if (role === "viewer") assert.deepEqual(l.actions, []);
      assert.equal(l.links.some((x) => x.page === "failed"), ["owner", "admin", "manager"].includes(role), `${ind.slug} ${role} failed`);
      assert.equal(l.links.some((x) => x.page === "drafts"), role !== "viewer", `${ind.slug} ${role} drafts`);
      const text = strings(l).join(" | ").toLowerCase();
      for (const w of [...foreignWords(ind.slug), "table"]) {
        assert.ok(!new RegExp(`\\b${w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`).test(text), `${ind.slug} ${role} says "${w}": ${text}`);
      }
      assert.ok(!/undefined|null|\{/.test(text), text);
    }
  });
}

test("a message bubble names the sender in the industry's word (Patient, Guest, Client)", () => {
  assert.equal(layoutFor("dental").sender, "Patient");
  assert.equal(layoutFor("restaurant").sender, "Guest");
  assert.equal(layoutFor("legal").sender, "Client");
  assert.equal(layoutFor("hvac").sender, "Customer");
  for (const ind of INDUSTRIES) assert.equal(layoutFor(ind.slug).sender, WORDS[ind.slug].customer, ind.slug);
});

test("field service: missed calls and calls first (a missed call is a lost job)", () => {
  const l = layoutFor("hvac");
  assert.equal(l.family, "field");
  assert.deepEqual(l.filters.map(([k]) => k), ["all", "unread", "missed", "human", "calls", "sms", "email"]);
  assert.equal(l.unknown, "Unknown customer");
});

test("health: needs a person first, then calls", () => {
  const l = layoutFor("dental");
  assert.deepEqual(l.filters.map(([k]) => k).slice(0, 4), ["all", "unread", "human", "calls"]);
  assert.equal(l.unknown, "Unknown patient");
  assert.match(l.empty.all.body, /patients/);
});

test("restaurant and salon: texts first", () => {
  assert.deepEqual(layoutFor("restaurant").filters.map(([k]) => k).slice(0, 3), ["all", "unread", "sms"]);
  assert.deepEqual(layoutFor("beauty-salon").filters.map(([k]) => k).slice(0, 3), ["all", "unread", "sms"]);
  assert.equal(layoutFor("restaurant").unknown, "Unknown guest");
});

test("advisory and ecommerce: email first", () => {
  assert.deepEqual(layoutFor("legal").filters.map(([k]) => k).slice(0, 3), ["all", "unread", "email"]);
  assert.deepEqual(layoutFor("ecommerce").filters.map(([k]) => k).slice(0, 3), ["all", "unread", "email"]);
});

test("the band's one action is New callback; the other inbox pages are links in the toolbar", () => {
  const l = layoutFor("hvac", "staff");
  assert.deepEqual(l.actions.map((a) => a.key), ["callback"]);
  assert.deepEqual(l.links.map((x) => x.page), ["callbacks", "drafts"]);
  assert.deepEqual(layoutFor("hvac", "owner").links.map((x) => x.page), ["callbacks", "drafts", "failed"]);
});

test("the line says how many are unread, else what the page is", () => {
  assert.equal(layoutFor("dental", "owner", 2).line, "2 conversations unread");
  assert.equal(layoutFor("dental", "owner", 1).line, "1 conversation unread");
  assert.equal(layoutFor("dental", "owner", 0).line, "Every call, text and email from your patients");
});
