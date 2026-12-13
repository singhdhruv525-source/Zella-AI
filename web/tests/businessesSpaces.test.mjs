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
  // the kit's primary button (D-283): Create business, a Button with no variant
  assert.match(p, /<Button type="button" data-pn-page-action onClick=\{onCreate\}>\s*<Icon name="add" size="sm" \/> Create business/);
  assert.match(p, /listSummary\(stats\)/);
  // Needs you became the stage chips' "Need you" (owner decision, Desk with preview)
  assert.match(p, /stageChips\(stats\)/);
  assert.match(p, /<IndustryFilterChips/);
  assert.doesNotMatch(p, /<Metric /, "the four number cards are gone");
  assert.doesNotMatch(p, /label="Industry"/, "the industry select is replaced by the chips");
  for (const keep of ['label="Stage"', 'label="Plan"', 'label="Sort"', "With a problem", "footerText("]) assert.ok(p.includes(keep), keep);
});

test("rows carry the industry badge and, for a live business, the live light", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /<IndustryBadge identity=\{displayIdentity\(b\)\} name=\{b\.name\}/);
  assert.match(p, /b\.stage === "live" && !b\.cancelling \? <LiveLight live label=\{stage\.label\}/);
  // row actions moved to the preview (its next step and Open full page)
  assert.match(p, /<BusinessPreview businessId=/);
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
  // the table is gone (Desk with preview): the live light sits in a flex row, so nothing can collapse it
  assert.doesNotMatch(src("BusinessesPage.jsx"), /owner-table/);
  assert.match(src("admin/spaces/spaces.css"), /\.sp-brow \{[^}]*display: grid/);
});

// Final review fixes (1 Dec 2026)
test("opening the list still finishes due cancellations first (BIZ-03), without blocking the list", () => {
  const p = src("BusinessesPage.jsx");
  const open = p.indexOf('callOwnerFunction("businesses_open")');
  assert.ok(open > 0 && open < p.indexOf('rpc("zella_admin_businesses_page"'));
  assert.match(p.slice(open - 200, open + 200), /\.catch\(/);
  const fn = readFileSync(new URL("../supabase/functions/owner-provision-business/index.ts", import.meta.url), "utf8");
  assert.match(fn, /businesses_open: async \(\) => \{\s*await processCancellations\(adminClient\);/);
  assert.match(readFileSync(new URL("../supabase/functions/owner-provision-business/settings.ts", import.meta.url), "utf8"), /businesses_open: "businesses\.view"/);
});

test("a cancelling business doesn't get the plain live light", () => {
  assert.match(src("BusinessesPage.jsx"), /b\.stage === "live" && !b\.cancelling \? <LiveLight live/);
});

test("Needs you chips: pressed means that filter is on, and pressing again turns it off", async () => {
  const { pageNeedsChips } = await import("../src/businessList.js");
  const rows = pageNeeds({ drafts: 3, withProblems: 2, pendingInvitations: 1 });
  const off = pageNeedsChips(rows, { problem: false, stage: "", sort: "name" });
  assert.deepEqual(off.map((r) => [r.kind, r.pressed, r.next]), [
    ["problems", false, { problem: true, sort: "problems" }], ["drafts", false, { stage: "draft" }], ["invitations", undefined, null]]);
  const on = pageNeedsChips(rows, { problem: true, stage: "draft", sort: "name" });
  assert.deepEqual(on.map((r) => [r.kind, r.pressed, r.next]), [
    ["problems", true, { problem: false }], ["drafts", true, { stage: "" }], ["invitations", undefined, null]]);
});

test("Needs you says when a count isn't available, never 'nothing is waiting'", async () => {
  const { pageNeedsStatus } = await import("../src/businessList.js");
  assert.equal(pageNeedsStatus({ drafts: 0, withProblems: 0, pendingInvitations: 0 }), null);
  assert.equal(pageNeedsStatus({ withProblems: 0, pendingInvitations: 0 }), "Some counts aren't available right now.");
  assert.equal(pageNeedsStatus(null), "Some counts aren't available right now.");
  // on the desk the counts are on the stage chips: a count that wasn't read shows no number there (stageChips)
  assert.match(src("BusinessesPage.jsx"), /stageChipsNote\(stats\)/);
});

test("industry chips: always one tab stop, and up and down move too", () => {
  const c = src("admin/spaces/IndustryFilterChips.jsx");
  assert.match(c, /tabIndex=\{checked \|\| \(!anyChecked && i === 0\) \? 0 : -1\}/);
  assert.match(c, /ArrowDown/);
  assert.match(c, /ArrowUp/);
  // every industry with businesses shows, canceled ones counted (the count the filter returns)
  assert.match(c, /i\.businesses > 0/);
});

// Desk with preview (owner decision 1 Dec 2026), Task 4
test("stageChips: All, Setting up, Ready to go live, Live, Need you, with counts and filters", async () => {
  const { stageChips } = await import("../src/businessList.js");
  const c = stageChips({ totalBusinesses: 16, drafts: 3, complete: 1, live: 12, withProblems: 3 });
  assert.deepEqual(c.map((x) => [x.key, x.label, x.count]), [["all", "All", 16], ["draft", "Setting up", 3], ["complete", "Ready to go live", 1], ["live", "Live", 12], ["need", "Need you", 3]]);
  assert.deepEqual(c[0].filter, { stage: "", problem: false });
  assert.deepEqual(c[2].filter, { stage: "complete", problem: false });
  assert.deepEqual(c[4].filter, { stage: "", problem: true });
  assert.equal(stageChips({ totalBusinesses: 16 })[2].count, null, "a count that wasn't read is no number, never 0");
});

test("chosenStage: which chip is on for the filters", async () => {
  const { chosenStage } = await import("../src/businessList.js");
  assert.equal(chosenStage({ stage: "", problem: false }), "all");
  assert.equal(chosenStage({ stage: "live", problem: false }), "live");
  assert.equal(chosenStage({ stage: "", problem: true }), "need");
  assert.equal(chosenStage({ stage: "suspended", problem: false }), null, "other stages are chosen in More filters");
});

test("the desk: stage radio group, a list of rows, the preview on wide screens, a page on narrow ones", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /role="radiogroup" aria-label="Stage"/);
  // the rows are the kit table (D-283); Up and Down still move through them
  assert.match(p, /<TableBody ref=\{listBox\} onKeyDown=\{move\}>/);
  assert.match(p, /aria-current=\{/);
  assert.match(p, /const WIDE = "\(min-width: 1100px\)";/);
  assert.doesNotMatch(p, /matchMedia\("\(min-width/, "no comment standing in for the code");
  assert.match(p, /useSyncExternalStore/);
  // nothing is chosen until the admin chooses (opening the preview records a view, BIZ-22); a choice that leaves the
  // list is dropped, never moved to another business
  assert.match(p, /const shownId = list\?\.rows\?\.some\(\(b\) => b\.id === chosenId\) \? chosenId : null;/);
  assert.match(p, /Choose a business to see its journey, next step and latest activity\./);
  assert.match(p, /ArrowDown/);
  assert.match(p, /ArrowUp/);
  // More filters is the kit popover (D-283)
  assert.match(p, /<PopoverTrigger asChild>\s*<Button[^>]*>\s*<Icon name="filter_list" size="sm" \/> More filters\{more \? ` \(\$\{more\}\)` : ""\}/);
});

// Final review fixes (1 Dec 2026)
test("one status announces the choice, outside the preview that remounts", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /<p className="tw:sr-only" role="status" aria-live="polite">\{announce\}<\/p>/);
});

test("Up and Down move from the row that has focus", () => {
  assert.match(src("BusinessesPage.jsx"), /document\.activeElement\?\.dataset\?\.id/);
});

test("stageChipsNote: says so when a stage chip's count wasn't read", async () => {
  const { stageChipsNote } = await import("../src/businessList.js");
  assert.equal(stageChipsNote({ totalBusinesses: 1, drafts: 0, complete: 0, live: 1, withProblems: 0 }), null);
  assert.equal(stageChipsNote({ totalBusinesses: 1, drafts: 0, live: 1, withProblems: 0 }), "Some counts aren't available right now.");
  assert.match(src("BusinessesPage.jsx"), /stageChipsNote\(stats\)/);
});

// The kit's Users list look (D-283): one Card holds the list, the rows are the kit Table, and the list stays paged on
// the server (SCL-1): no client-side table model, the pager asks for the next page.
test("the list is one kit Card with a kit Table, still paged on the server", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /from "@\/components\/ui\/card"/);
  assert.match(p, /from "@\/components\/ui\/table"/);
  assert.equal((p.match(/<Card[ >]/g) ?? []).length, 1, "one card holds the list");
  assert.match(p, /<Table className=/);
  assert.match(p, /<DeskRow key=\{b\.id\}/);
  assert.match(p, /<TableRow data-state=\{chosen \? "selected" : undefined\} onClick=\{onChoose\}/);
  assert.match(p, /data-id=\{b\.id\} aria-current=\{chosen \? "true" : undefined\}/);
  assert.doesNotMatch(p, /@tanstack\/react-table|getPaginationRowModel|useReactTable/, "no client-side table");
  assert.match(p, /rpc\("zella_admin_businesses_page", \{ p: listRequest\(q, f, p\) \}\)/);
  assert.match(p, /onClick=\{\(\) => setPage\(list\.page - 1\)\} aria-label="Previous page"/);
  assert.match(p, /onClick=\{\(\) => setPage\(list\.page \+ 1\)\} aria-label="Next page"/);
  assert.match(p, /list\.total > PAGE_SIZE/);
  // a failed first load is the error state, never the empty one (UX-1)
  assert.match(p, /error && !loadedAt \? \(\s*<StateView state="error" title="Businesses didn't load" detail=\{error\} onRetry=\{refresh\} retrying=\{loading\} \/>/);
});
