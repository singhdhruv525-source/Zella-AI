// The Industries desk (admin redesign, page 4): chips, counts, launch state in words and the list rows, from today's
// industries_list answer, shaped so the list can switch to industry_page when the backend lands.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  SECTIONS, chipOptions, readiness, offeredWords, saveWords, deskState, draftSections, headCount, launchState, listRows, readIndustryPage, rowOf, chipKeyTarget,
} from "../src/admin/industries.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

const salon = { id: "s", name: "Salon", is_active: true, sensitive: false, businessCount: 12, modules: [], identity: null };
const dental = { id: "d", name: "Dental", is_active: true, sensitive: true, businessCount: 1, modules: [] };
const pest = { id: "p", name: "Pest control", is_active: false, sensitive: false, businessCount: 0, modules: [] };
const all = [dental, pest, salon];

test("launch state in words: not tracked yet in grey until the backend sends one, never a made-up state", () => {
  assert.deepEqual(launchState(salon), { key: "untracked", word: "Not tracked yet", tone: "neutral" });
  assert.deepEqual(launchState(pest), { key: "untracked", word: "Not tracked yet", tone: "neutral" });
  // industry_page's launch state wins: not launched and pilot are grey, launched is green
  assert.deepEqual(launchState({ ...salon, launch_state: "not_launched" }), { key: "not_launched", word: "Not launched", tone: "neutral" });
  assert.deepEqual(launchState({ ...salon, launch_state: "pilot" }), { key: "pilot", word: "Pilot", tone: "neutral" });
  assert.deepEqual(launchState({ ...pest, launch_state: "launched" }), { key: "launched", word: "Launched", tone: "success" });
  // an unknown state is not tracked, never a raw code
  assert.equal(launchState({ ...salon, launch_state: "weird_code" }).word, "Not tracked yet");
  for (const st of ["not_launched", "pilot", "launched", "x"]) assert.notEqual(launchState({ launch_state: st }).tone, "danger");
});

test("offered in words, from is_active: offered to new businesses or not", () => {
  assert.equal(offeredWords(salon), "Offered");
  assert.equal(offeredWords(pest), "Not offered");
});

test("ready to sell: done from the data the page has, missing is grey Not yet, unbuilt checks never pass", () => {
  const none = readiness({ ...salon, bookingModel: null, terminology: {} }, { records: null });
  const byLabel = Object.fromEntries(none.map((i) => [i.label, i]));
  assert.deepEqual(none.map((i) => i.label), [
    "Booking model", "Default greeting", "Record types", "Modules", "Safety lines", "Legal review", "Pilot sign off", "AI evaluation set", "Industry journey test",
  ]);
  assert.deepEqual([byLabel["Booking model"].word, byLabel["Booking model"].tone], ["Not yet", "neutral"]);
  assert.equal(byLabel["Default greeting"].word, "Not yet");
  assert.equal(byLabel["Record types"].word, "Not checked yet");   // the records answer hasn't come
  assert.equal(byLabel.Modules.word, "Not yet");
  assert.equal(byLabel["Safety lines"].word, "Not tracked yet");
  assert.equal(byLabel["AI evaluation set"].word, "Not built yet");
  assert.equal(byLabel["Industry journey test"].word, "Not built yet");
  for (const i of none) assert.ok(["neutral"].includes(i.tone), `${i.label} is grey`);

  const set = readiness({ ...salon, bookingModel: "class", terminology: { voice: { greeting: "Hi" } }, modules: [{ is_active: true }, { is_active: false }] },
    { records: { types: 3, usesGeneral: false } });
  const on = Object.fromEntries(set.map((i) => [i.label, i]));
  assert.deepEqual([on["Booking model"].word, on["Booking model"].tone, on["Booking model"].detail], ["Done", "success", "Classes"]);
  assert.equal(on["Default greeting"].word, "Done");
  assert.deepEqual([on["Record types"].word, on["Record types"].detail], ["Done", "3 record types"]);
  assert.deepEqual([on.Modules.word, on.Modules.detail], ["Done", "1 offered"]);
  assert.equal(on["AI evaluation set"].word, "Not built yet");
  // the general set counts, said as such; none at all is Not yet
  assert.equal(readiness(salon, { records: { types: 2, usesGeneral: true } }).find((i) => i.label === "Record types").detail, "Uses the general set");
  assert.equal(readiness(salon, { records: { types: 0, usesGeneral: true } }).find((i) => i.label === "Record types").word, "Not yet");
  // a failed records read is not "no record types"
  assert.equal(readiness(salon, { records: { failed: true } }).find((i) => i.label === "Record types").word, "Couldn't check");
});

test("the save state covers the whole industry: never All changes saved while a tab has unsaved edits", () => {
  assert.equal(saveWords([]), "All changes saved");
  assert.equal(saveWords(["identity"]), "Unsaved changes in Identity");
  assert.equal(saveWords(["modules", "records"]), "Unsaved changes in Modules and terms and Records");
  assert.equal(saveWords(["identity", "modules", "receptionist"]), "Unsaved changes in Identity, Modules and terms and AI receptionist");
});

test("chips: All, Offered, Not offered and, with industry data, Sensitive, each with its count", () => {
  assert.deepEqual(chipOptions(all, { industryData: true }).map((c) => [c.key, c.label, c.count]), [
    ["all", "All", 3], ["offered", "Offered", 2], ["inactive", "Not offered", 1], ["sensitive", "Sensitive", 1],
  ]);
  // without the industry data migration nobody knows who is sensitive: no chip, never a 0
  assert.deepEqual(chipOptions(all, { industryData: false }).map((c) => c.key), ["all", "offered", "inactive"]);
});

test("chip keys: arrows move and wrap, Home and End jump, other keys do nothing", () => {
  assert.equal(chipKeyTarget("ArrowRight", 0, 4), 1);
  assert.equal(chipKeyTarget("ArrowDown", 3, 4), 0);
  assert.equal(chipKeyTarget("ArrowLeft", 0, 4), 3);
  assert.equal(chipKeyTarget("ArrowUp", 2, 4), 1);
  assert.equal(chipKeyTarget("Home", 2, 4), 0);
  assert.equal(chipKeyTarget("End", 0, 4), 3);
  assert.equal(chipKeyTarget("a", 0, 4), null);
});

test("the head count, in words", () => {
  assert.equal(headCount(all), "3 industries");
  assert.equal(headCount([salon]), "1 industry");
  assert.equal(headCount(Array.from({ length: 1200 }, (_, i) => ({ ...salon, id: String(i) }))), "1,200 industries");
});

test("a list row: badge identity, name, businesses using it and launch state", () => {
  assert.deepEqual(rowOf(salon), {
    id: "s", name: "Salon", identity: null, businesses: 12, using: "12 businesses", sensitive: false, regulated: false,
    offered: true, launch: { key: "untracked", word: "Not tracked yet", tone: "neutral" }, changed: "",
  });
  // last change, when the list knows it
  assert.match(rowOf({ ...salon, configUpdatedAt: "2026-11-30T12:00:00Z" }).changed, /^Changed Nov 30, 2026$/);
  // the Regulated tag only when the backend says so
  assert.equal(rowOf({ ...dental, regulated: true }).regulated, true);
  assert.equal(rowOf(dental).using, "1 business");
  assert.equal(rowOf(pest).using, "No businesses");
  // the industry_page shape (businesses, not businessCount) reads the same
  assert.equal(rowOf({ id: "x", name: "X", is_active: true, businesses: 4 }).using, "4 businesses");
  // a count that didn't come is not zero
  assert.equal(rowOf({ id: "x", name: "X", is_active: true }).using, "");
});

test("list rows: filtered by chip and by name, in the order given", () => {
  assert.deepEqual(listRows(all, { chip: "all", q: "" }).map((r) => r.id), ["d", "p", "s"]);
  assert.deepEqual(listRows(all, { chip: "offered", q: "" }).map((r) => r.id), ["d", "s"]);
  assert.deepEqual(listRows(all, { chip: "inactive", q: "" }).map((r) => r.id), ["p"]);
  assert.deepEqual(listRows(all, { chip: "sensitive", q: "" }).map((r) => r.id), ["d"]);
  assert.deepEqual(listRows(all, { chip: "all", q: "  SAL " }).map((r) => r.id), ["s"]);
  assert.deepEqual(listRows(all, { chip: "offered", q: "pest" }), []);
});

test("desk states: loading, error, stale, empty and ready are different", () => {
  assert.equal(deskState({ loading: true, loadFailed: false, loaded: false, count: 0 }), "loading");
  assert.equal(deskState({ loading: false, loadFailed: true, loaded: false, count: 0 }), "error");
  assert.equal(deskState({ loading: false, loadFailed: true, loaded: true, count: 3 }), "stale");
  assert.equal(deskState({ loading: false, loadFailed: false, loaded: true, count: 0 }), "empty");
  assert.equal(deskState({ loading: false, loadFailed: false, loaded: true, count: 3 }), "ready");
  // a refresh keeps the list it has on screen
  assert.equal(deskState({ loading: true, loadFailed: false, loaded: true, count: 3 }), "ready");
});

test("industry_page answers: rows, total and totals, or null (never an empty list)", () => {
  const ok = readIndustryPage({ rows: [{ id: "s", name: "Salon", is_active: true, businesses: 2 }], total: 1, totals: { offered: 1 } });
  assert.equal(ok.rows.length, 1);
  assert.equal(ok.rows[0].using, "2 businesses");
  assert.equal(ok.total, 1);
  assert.deepEqual(ok.totals, { offered: 1 });
  assert.equal(readIndustryPage(null), null);
  assert.equal(readIndustryPage({ rows: "x", total: 1 }), null);
  assert.equal(readIndustryPage({ rows: [] }), null);
  assert.equal(readIndustryPage({ rows: [{ name: "No id" }], total: 1 }), null);
});

test("the sections, in the order the brief sets, after an Overview (dashboard review)", () => {
  assert.deepEqual(SECTIONS.map((s) => s.label), [
    "Overview", "Identity", "Modules and terms", "Records", "Services", "Automations", "Safety lines", "AI receptionist",
  ]);
});

test("which sections hold unsaved changes", () => {
  const saved = { description: "a", bookingModel: "", automationDefaults: null, terminology: { customer: "Client", voice: { greeting: "Hi" } }, modules: [] };
  assert.deepEqual(draftSections(saved, structuredClone(saved), false), []);
  assert.deepEqual(draftSections(saved, { ...saved, description: "b" }, false), ["identity"]);
  assert.deepEqual(draftSections(saved, saved, true), ["identity"]);
  assert.deepEqual(draftSections(saved, { ...saved, terminology: { ...saved.terminology, customer: "Guest" } }, false), ["modules"]);
  assert.deepEqual(draftSections(saved, { ...saved, terminology: { ...saved.terminology, voice: { greeting: "Hello" } } }, false), ["receptionist"]);
  assert.deepEqual(draftSections(saved, { ...saved, modules: [{ name: "New" }] }, false), ["modules"]);
  assert.deepEqual(draftSections(saved, { ...saved, automationDefaults: { x: 1 } }, false), ["automations"]);
  assert.deepEqual(draftSections(null, null, false), []);
  // unsaved record types count too
  assert.deepEqual(draftSections(saved, saved, false, true), ["records"]);
});

test("the page: a desk with chips as a radiogroup, nothing chosen first, focus to the title and back to the row", () => {
  const page = src("IndustryConfiguration.jsx");
  assert.match(page, /role="radiogroup" aria-label="Show"/);
  assert.match(page, /chipKeyTarget\(/);
  assert.match(page, /useMedia\("\(min-width: 1100px\)"\)/);
  // nothing is chosen until the admin chooses: a load keeps only the industry already open
  assert.doesNotMatch(page, /data\.industries\[0\]/);
  assert.match(page, /titleRef\.current\?\.focus\(\)/);
  assert.match(page, /rowRefs\.current\.get\(/);
  assert.match(page, /role="tablist" aria-label="Industry sections"/);
  // every section stays mounted once visited, so a hidden tab never loses its draft
  assert.match(page, /hidden=\{section !== /);
  // adding an industry is a reviewed config change (BIZ-10): a secondary button, so with nothing chosen there is no
  // primary; the warnings use secondary too
  assert.match(page, /className="owner-secondary-button"\s+onClick=\{startCreating\}/);
  assert.doesNotMatch(page, /owner-primary-button op-small" onClick=\{discardAnd/);
});

test("owner controls review: honest note, read only safety lines, launch checklist, businesses using it", () => {
  const page = src("IndustryConfiguration.jsx");
  // the note says edits reach live businesses at once, on every industry, not only ones with businesses
  assert.match(page, /className="ic-apply" role="note"/);
  assert.doesNotMatch(page, /selected\.businessCount > 0 && \(\s*<div className="ic-apply"/);
  assert.match(page, /reach every business in this industry at once/);
  assert.match(page, /Editing comes with industry versions/);
  assert.match(page, /readiness\(selected, \{ records \}\)/);
  assert.match(page, /Ready to sell/);
  assert.match(page, /Businesses using this industry/);
});

test("the editing components and their save calls are unchanged", () => {
  const page = src("IndustryConfiguration.jsx");
  for (const call of ["industry_save", "industry_set_sensitive", "industry_set_active", "industry_create", "industry_module_usage", "industries_list"]) {
    assert.match(page, new RegExp(`callOwnerFunction\\("${call}"`));
  }
  assert.match(page, /<IndustryRecords key=/);
  assert.match(page, /<IdentityEditor key=/);
});

test("dashboard review: warnings in the save bar, leave guard, roving list, honest record types, quiet colors", () => {
  const page = src("IndustryConfiguration.jsx");
  // the unsaved warning sits in the sticky save bar, so it is always in view (UX-5)
  assert.match(page, /<div className="wiz-footer ind-savebar"[^>]*>\s*\{warnings\}/);
  // leaving the page with unsaved edits asks first, through the router's guard
  assert.match(page, /addLeaveGuard\(\(\) => unsavedRef\.current\)/);
  // the list is one tab stop; arrow keys move between rows
  assert.match(page, /tabIndex=\{r\.id === rovingId \? 0 : -1\}/);
  assert.match(page, /onKeyDown=\{rowKeys\}/);
  // amber is not used for things that haven't failed
  assert.doesNotMatch(page, /tone=\{selected\.sensitive \? "warning"/);
  // New industry can't start while the list failed (its copy from choice would be empty)
  assert.match(page, /disabled=\{saving \|\| state === "error"\}/);
  const records = src("IndustryRecords.jsx");
  assert.doesNotMatch(records, /tone=\{data\.usesGeneral \? "warning"/);
  // "the general set shown below" only when there is a set below
  assert.match(records, /data\.usesGeneral && types\.length > 0 &&/);
});

test("UX and content review: guards, records, words and the transcripts switch", () => {
  const page = src("IndustryConfiguration.jsx");
  // Add an industry goes through the unsaved changes guard, and a stale warning never stays up
  assert.match(page, /function startCreating\(\) \{\s*if \(unsaved\) \{/);
  // unsaved record types guard switching and leaving
  assert.match(page, /<IndustryRecords [^>]*onDirtyChange=\{setRecordsDirty\}/);
  assert.match(page, /const unsaved = dirty \|\| identityDirty \|\| recordsDirty;/);
  assert.match(src("IndustryRecords.jsx"), /onDirtyChange\?\.\(Boolean\(dirty\)\)/);
  assert.match(page, /saveWords\(unsavedTabs\)/);
  assert.doesNotMatch(page, /\{dirty \? "Unsaved changes" : "All changes saved"\}/);
  assert.match(page, /Hide transcripts from staff/);
  assert.match(page, /Spanish terms come with languages/);
});
