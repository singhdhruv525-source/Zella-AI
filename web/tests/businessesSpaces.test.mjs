// The Businesses list on the industry spaces language (docs/superpowers/plans/2026-12-01-admin-businesses-page.md,
// Task 3): the summary line, the page's own Needs you chips, the industry filter chips and the rows.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { listSummary, pageNeeds } from "../src/businessList.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("listSummary: one sentence from real counts, a missing count left out", () => {
  assert.equal(listSummary({ totalBusinesses: 16, live: 12 }), "16 businesses, 12 live.");
  assert.equal(listSummary({ totalBusinesses: 1, live: 0 }), "1 business, 0 live.");
  assert.equal(listSummary({ totalBusinesses: 1200, live: null }), "1,200 businesses.");
  assert.equal(listSummary({ live: 3 }), "");
  assert.equal(listSummary(null), "");
});

test("pageNeeds: drafts, problems and waiting invitations, each with its filter; none at 0 or unknown", () => {
  const rows = pageNeeds({ drafts: 3, withProblems: 2, pendingInvitations: 1 });
  assert.deepEqual(rows.map((r) => [r.kind, r.label, r.count]), [
    ["problems", "With a problem", 2], ["drafts", "Drafts to finish", 3], ["invitations", "Owner invitations waiting", 1]]);
  assert.deepEqual(rows[0].filter, { problem: true, sort: "problems" });
  assert.deepEqual(rows[1].filter, { stage: "draft" });
  assert.equal(rows[2].filter, null);
  assert.deepEqual(pageNeeds({ drafts: 0, withProblems: null }), []);
  assert.deepEqual(pageNeeds(undefined), []);
});

test("the page: one primary action, the summary, Needs you chips, industry chips, no number cards", () => {
  const p = src("BusinessesPage.jsx");
  assert.equal((p.match(/owner-primary-button/g) ?? []).filter(Boolean).length >= 1, true);
  assert.match(p, /listSummary\(stats\)/);
  assert.match(p, /<NeedsChips rows=\{needs\}/);
  assert.match(p, /<IndustryFilterChips/);
  assert.doesNotMatch(p, /<Metric /, "the four number cards are gone");
  assert.doesNotMatch(p, /label="Industry"/, "the industry select is replaced by the chips");
  for (const keep of ['label="Stage"', 'label="Plan"', 'label="Sort"', "Has a problem", "footerText("]) assert.ok(p.includes(keep), keep);
});

test("rows carry the industry badge and, for a live business, the live light", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /<IndustryBadge identity=\{identityOf\(b\)\} name=\{b\.name\}/);
  assert.match(p, /b\.stage === "live" \? <LiveLight live label=\{stage\.label\}/);
  assert.match(p, /rowActions\(b, canManage\)/);
});

test("IndustryFilterChips is a keyboard radio group that scrolls in its own row", () => {
  const c = src("admin/spaces/IndustryFilterChips.jsx");
  assert.match(c, /role="radiogroup"/);
  assert.match(c, /role="radio"/);
  assert.match(c, /aria-checked=/);
  assert.match(c, /ArrowRight/);
  assert.match(c, /ArrowLeft/);
  assert.match(src("admin/spaces/spaces.css"), /\.sp-ind-chips \{[^}]*overflow-x: auto/);
});

test("NeedsChips: a chip can set a filter (button) or only say a count (no link)", () => {
  const n = src("admin/spaces/NeedsChips.jsx");
  assert.match(n, /row\.onSelect/);
  assert.match(n, /<button type="button" className=\{`sp-chip/);
});

test("the live light keeps its inline layout inside the list's table cells (td > span is block there)", () => {
  assert.match(src("BusinessesPage.css"), /\.bl-table td > span[^{]*\{[^}]*display: block/);
  assert.match(src("admin/spaces/spaces.css"), /\.bl-table td > \.sp-live \{ display: inline-flex; \}/);
});
