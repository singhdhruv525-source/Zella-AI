// Security and abuse and Audit logs in the owner's UI Kit (owner approved mock-ups, 20 Dec 2026): four tabs, the
// incident and entry side panels, one Save per platform defaults card, system changes hidden by default, the phone's
// Filters button, and the empty value.
//   cd web && node --test tests/securityAuditKit.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { POLICY, TABS, cardPolicy, rebaseForm, tabFrom } from "../src/admin/secaudit/security.js";
import { RECORD_TYPES, auditQuery, filtersOn, isSystemRecord, recordTypeLabel } from "../src/adminAccess.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("four tabs; the old Platform defaults and Automation tabs open Rules; anything else opens Overview", () => {
  assert.deepEqual(TABS.map(([k]) => k), ["overview", "incidents", "coverage", "rules"]);
  assert.deepEqual(TABS.map(([, l]) => l), ["Overview", "Incidents", "Protection by business", "Rules"]);
  assert.equal(tabFrom("#policy"), "rules");
  assert.equal(tabFrom("#automation"), "rules");
  assert.equal(tabFrom("#coverage"), "coverage");
  assert.equal(tabFrom("#incidents"), "incidents");
  for (const h of ["", "#", "#nope", "#constructor", null, undefined]) assert.equal(tabFrom(h), "overview", String(h));
});

test("a defaults card's Save sends its own values over the saved policy, never another card's unsaved edits", () => {
  const saved = { repeat_call_limit: 5, repeat_window_minutes: 60, medium_score: 40, high_score: 70, retention_days: 365 };
  const [, , detection] = POLICY[0];
  const [, , risk] = POLICY[1];
  // the Risk scores card was edited but not saved; the Detection card saves
  const out = cardPolicy(saved, detection, { repeat_call_limit: "7", repeat_window_minutes: "60", sms_flood_limit: "" });
  assert.deepEqual(out, { repeat_call_limit: 7, repeat_window_minutes: 60, medium_score: 40, high_score: 70, retention_days: 365 });
  const riskOut = cardPolicy(saved, risk, { medium_score: "45", high_score: "75", auto_restrict_hours: "24" });
  assert.deepEqual(riskOut, { ...saved, medium_score: 45, high_score: 75, auto_restrict_hours: 24 });
  // every field is in exactly one card
  const keys = POLICY.flatMap(([, , f]) => f.map(([k]) => k));
  assert.equal(new Set(keys).size, keys.length);
  assert.equal(keys.length, 12);
});

test("record types are words, never raw table names; system records are the audit trigger's three", () => {
  for (const [v, l] of RECORD_TYPES) {
    assert.match(v, /^[a-z][a-z0-9_]*$/);
    assert.doesNotMatch(l, /_/, l);
  }
  assert.equal(recordTypeLabel("platform_settings"), "Platform setting (system record)");
  assert.equal(recordTypeLabel("industry"), "Industry");
  assert.equal(recordTypeLabel("some_new_table"), "Some new table");
  assert.equal(recordTypeLabel("constructor"), "Constructor");
  assert.equal(recordTypeLabel(""), "");
  for (const a of ["privileged_insert", "privileged_update", "privileged_delete"]) assert.equal(isSystemRecord(a), true, a);
  for (const a of ["admin.updated", "privileged_", "privileged_upsert", null]) assert.equal(isSystemRecord(a), false, String(a));
});

test("the system switch: off by default and left out of the request; on, it's sent; the phone's count ignores it", () => {
  assert.deepEqual(auditQuery({ businessId: "", system: false }), {});
  assert.deepEqual(auditQuery({ system: true }), { system: true });
  assert.equal(filtersOn({ businessId: "b", auditAction: " ", from: "2026-12-01", system: true }), 3);
  assert.equal(filtersOn({ businessId: "", system: false }), 0);
  const page = src("AuditLogs.jsx");
  assert.match(page, /const NONE = \{[^}]*system: false \};/);
  assert.match(page, /Show system changes/);
  assert.match(page, /System changes are left out, as on the page\./);   // the export says what it followed
  // the phone's Filters button says how many are on, and controls the folded filters
  assert.match(page, /aria-controls="audit-filters"/);
  assert.match(page, /Filters\{chosen \? ` \(\$\{chosen\} on\)` : ""\}/);
  assert.match(page, /tw:md:hidden/);
});

test("Audit logs: no raw record id field; an entry opens in a side panel with the raw record one click away", () => {
  const page = src("AuditLogs.jsx");
  assert.doesNotMatch(page, /Record id|The record's id|for example platform_admin/);
  assert.match(page, /<Sheet open/);
  assert.match(page, /Show the raw record/);
  assert.match(page, /Entries for this record/);
  // the record filter is the list in words; an entity id only comes from "Entries for this record"
  assert.match(page, /RECORD_TYPES\.map/);
  assert.doesNotMatch(page, /value=\{filters\.entityId\}/);
});

test("Security and abuse: an incident opens in a side panel; reasons and the two step on rule stay", () => {
  const page = src("SecurityAbuse.jsx");
  assert.match(page, /function IncidentPanel/);
  assert.match(page, /<Sheet open/);
  assert.doesNotMatch(page, /Popup|PillTabs/);
  // a rule needs a reason (3 or more characters); AI second opinion asks for one
  assert.match(page, /form\.reason\.trim\(\)\.length < 3/);
  assert.match(page, /reason\.trim\(\)\.length < 3\} onClick=\{\(\) => save\(\{ ai_live: true \}/);
  // senders are what the server sends (masked); no message text or note field is read
  assert.doesNotMatch(page, /\.(message_text|body|transcript|note_text)\b/);
});

test("the empty value is one small dash, alone, with words for a screen reader; failures stay words", () => {
  const parts = src("admin/secaudit/parts.jsx");
  // the one shared empty value of D-317 (EMPTY in lib/format.js, EmptyValue in admin/adminOps.jsx), never a dash typed here
  assert.match(parts, /export \{ EMPTY \} from "\.\.\/\.\.\/lib\/format\.js";/);
  assert.match(parts, /export const Empty = EmptyValue;/);
  assert.doesNotMatch(parts, /\\u2013|[\u2013\u2014]/);
  assert.doesNotMatch(src("dev/KitSecurityAudit.jsx"), /const EMPTY = /);
  assert.match(parts, /Try again/);
  // no page writes a dash itself; both use the shared empty value
  for (const f of ["SecurityAbuse.jsx", "AuditLogs.jsx"]) assert.doesNotMatch(src(f), /[\u2013\u2014]/, f);
});

test("one card's save keeps another card's unsaved edits; untouched fields follow the reloaded defaults", () => {
  const [, , risk] = POLICY[1];
  const before = { medium_score: 40, high_score: 70, auto_restrict_hours: 24 };
  const after = { medium_score: 40, high_score: 80, auto_restrict_hours: 48 };   // saved elsewhere, then reloaded
  // medium_score was edited here and not saved; it stays. The untouched two take the new saved values.
  assert.deepEqual(rebaseForm(before, after, risk, { medium_score: "45", high_score: "70", auto_restrict_hours: "24" }),
    { medium_score: "45", high_score: 80, auto_restrict_hours: 48 });
  assert.deepEqual(rebaseForm(null, after, risk, { medium_score: "", high_score: "", auto_restrict_hours: "" }),
    { medium_score: 40, high_score: 80, auto_restrict_hours: 48 });
  // the cards are keyed by title alone, so a reload never remounts them and drops a card's form
  const page = src("SecurityAbuse.jsx");
  assert.match(page, /<PolicyCard key=\{title\}/);
  assert.doesNotMatch(page, /key=\{`\$\{title\}\$\{JSON\.stringify/);
  assert.match(page, /rebaseForm\(/);
});

test("the system changes switch has its own name; block rules stack on a phone like incidents", () => {
  assert.match(src("AuditLogs.jsx"), /<Switch aria-label="Show system changes"/);
  const page = src("SecurityAbuse.jsx");
  const rules = page.slice(page.indexOf("function Rules("), page.indexOf("function Automation("));
  assert.match(rules, /tw:md:hidden/);
  assert.match(rules, /tw:hidden tw:md:block/);
});

// Owner, 20 Dec 2026: Block everywhere really blocks. The server reads the full sender from the incident
// (spam_admin_incident_block); the page sends only the incident's id and a reason, after a confirm.
test("Block everywhere asks first, then blocks by incident id; the full sender never comes to the page", async () => {
  const { blockedText } = await import("../src/admin/secaudit/security.js");
  assert.equal(blockedText({ existing: false }), "Blocked for every business. The rule is on the Rules tab, where it can be removed.");
  assert.equal(blockedText({ existing: true }), "This sender was already blocked for every business. Nothing was changed.");
  const page = src("SecurityAbuse.jsx");
  assert.match(page, /callOwnerFunction\("spam_admin_incident_block", \{ incidentId: inc\.id, reason: reason\.trim\(\) \}\)/);
  assert.match(page, /<DialogTitle>Block this sender for every business\?<\/DialogTitle>/);
  assert.match(page, /disabled=\{busy \|\| reason\.trim\(\)\.length < 3\} onClick=\{block\}/);
  assert.doesNotMatch(page, /onBlock=\{\(\) => setTab\("rules"\)\}/);
  // a rule made from an incident says so in the list
  assert.match(page, /r\.from_incident \? ", from an incident" : ""/);
});

// CodeAnt on #893: a null in a card's form is no value, never 0 over the saved one
test("a card's null field keeps the saved value instead of sending 0", () => {
  const [, , risk] = POLICY[1];
  const saved = { medium_score: 40, high_score: 70, auto_restrict_hours: 24 };
  assert.deepEqual(cardPolicy(saved, risk, { medium_score: null, high_score: "75", auto_restrict_hours: null }), { medium_score: 40, high_score: 75, auto_restrict_hours: 24 });
});

// CodeAnt on #893: who made an entry follows the same rule in the whole panel. A system record (written by the
// database's audit trigger) with a person behind it names the person and says the database recorded it.
test("an entry's Who: a person when there is one, the database otherwise; a system record says the database wrote it", async () => {
  const { entryWho } = await import("../src/adminAccess.js");
  assert.deepEqual(entryWho({ user_id: null, action: "privileged_update" }), { person: false, recordedByDatabase: true });
  assert.deepEqual(entryWho({ user_id: "u1", action: "privileged_update" }), { person: true, recordedByDatabase: true });
  assert.deepEqual(entryWho({ user_id: "u1", action: "admin.updated" }), { person: true, recordedByDatabase: false });
  assert.deepEqual(entryWho({ user_id: null, action: "admin.updated" }), { person: false, recordedByDatabase: false });
  const page = src("AuditLogs.jsx");
  assert.match(page, /const who = entryWho\(log\);/);
  assert.doesNotMatch(page, /const system = !log\.user_id;/);
});
