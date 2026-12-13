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

test("the page: one primary action, the summary, every filter inside Filters, no number cards (D-284)", () => {
  const p = src("BusinessesPage.jsx");
  // the page header holds the one primary action; on a phone the bottom bar holds it instead (UX-7)
  assert.match(p, /<PageHeader title="Businesses"[^>]*action=\{canManage \? \{ label: "Create business", icon: "add", onClick: onCreate, phoneBar: true \} : null\}/);
  assert.match(p, /listSummary\(stats\)/);
  // the stage tabs and industry chips moved into Filters (owner decision 13 Dec 2026, the kit's Users list)
  assert.doesNotMatch(p, /stageChips\(stats\)|<IndustryFilterChips/);
  assert.doesNotMatch(p, /<Metric /, "the four number cards are gone");
  for (const keep of ['label="Stage"', 'label="Industry"', 'label="Plan"', 'label="Sort"', "With a problem", "footerText("]) assert.ok(p.includes(keep), keep);
});

test("rows carry the industry badge and, for a live business, the live light", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /<IndustryBadge identity=\{displayIdentity\(b\)\} name=\{b\.name\}/);
  assert.match(p, /b\.stage === "live" && !b\.cancelling \? <LiveLight live label=\{stage\.label\}/);
  // the preview is gone (D-284): each row has its own actions menu
  assert.doesNotMatch(p, /BusinessPreview/);
  assert.match(p, /rowActions\(b, canManage\)/);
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

test("the list (D-284): kit columns, a row opens its business, Up and Down move between rows", () => {
  const p = src("BusinessesPage.jsx");
  for (const h of ["Business", "Industry", "Plan", "Stage", "Last call", "Added"]) assert.match(p, new RegExp(`>${h}<|label="${h}"`), h);
  assert.doesNotMatch(p, /useSyncExternalStore|const WIDE|chosenId/, "no preview, nothing to choose");
  assert.match(p, /<TableRow onClick=\{\(\) => onOpen\(b\.id\)\}/);
  assert.match(p, /<TableBody ref=\{listBox\} onKeyDown=\{move\}[ >]/);
  assert.match(p, /ArrowDown/);
  assert.match(p, /ArrowUp/);
  // Filters is the kit popover, with how many are on
  assert.match(p, /<PopoverTrigger asChild>\s*<Button[^>]*>\s*<Icon name="filter_list" size="sm" \/> Filters\{on \? ` \(\$\{on\}\)` : ""\}/);
});

test("sort arrows only where the server can sort: Business by name, Added newest or oldest", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /<SortHead label="Business" sort=\{filters\.sort\} asc="name"/);
  assert.match(p, /<SortHead label="Added" sort=\{filters\.sort\} asc="oldest" desc="newest"/);
  assert.match(p, /aria-sort=/);
  assert.equal((p.match(/<SortHead /g) ?? []).length, 2, "Industry, Plan, Stage and Last call can't be sorted on the server");
});

test("the row menu: Open, and Continue or Edit setup for people who can manage", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /from "@\/components\/ui\/dropdown-menu"/);
  assert.match(p, /aria-label=\{`Actions for \$\{b\.name\}`\}/);
  assert.match(p, /<DropdownMenuItem onSelect=\{\(\) => onOpen\(b\.id\)\}>/);
  assert.match(p, /\{actions\.setup && <DropdownMenuItem onSelect=\{\(\) => onSetup\(b\.id\)\}>\{actions\.setup\}<\/DropdownMenuItem>\}/);
});

test("on a phone the columns fold into the business cell, so nothing scrolls sideways (UX-21)", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /<TableHead className="tw:hidden[^"]*tw:md:table-cell[^"]*">Industry</);
  assert.match(p, /<TableHead className="tw:hidden[^"]*tw:md:table-cell[^"]*">Plan</);
  assert.match(p, /<small className="tw:truncate tw:text-sm tw:text-muted-foreground tw:md:hidden">/);
  // below xl the Last call and Added columns are hidden: both are said under the name (CodeAnt on #803)
  assert.match(p, /<small className="tw:truncate tw:text-sm tw:text-muted-foreground tw:xl:hidden">\{call\}, added \{formatDate\(b\.created_at\)\}<\/small>/);
  // the mock-up shows sort arrows only where the real page has them
  const mock = src("dev/KitBusinesses.jsx");
  assert.equal((mock.match(/unfold_more|arrow_downward/g) ?? []).length, 2, "Business and Added only");
  // a draft's next step: under the name on a phone, under the stage from tablet width up, so the menu stays in view
  assert.match(p, /\{stage\.note && <small className="tw:truncate tw:text-sm tw:text-muted-foreground tw:md:hidden">\{stage\.note\}<\/small>\}/);
  assert.match(p, /\{stage\.note && <small className="tw:mt-1 tw:hidden tw:text-sm tw:text-muted-foreground tw:md:block">\{stage\.note\}<\/small>\}/);
});

test("Up and Down move from the row that has focus", () => {
  assert.match(src("BusinessesPage.jsx"), /document\.activeElement\?\.dataset\?\.id/);
});

test("stageChipsNote: says so when a stage chip's count wasn't read", async () => {
  const { stageChipsNote } = await import("../src/businessList.js");
  assert.equal(stageChipsNote({ totalBusinesses: 1, drafts: 0, complete: 0, live: 1, withProblems: 0 }), null);
  assert.equal(stageChipsNote({ totalBusinesses: 1, drafts: 0, live: 1, withProblems: 0 }), "Some counts aren't available right now.");
});

// The kit's Users list look (D-283): one Card holds the list, the rows are the kit Table, and the list stays paged on
// the server (SCL-1): no client-side table model, the pager asks for the next page.
test("the list is one kit Card with a kit Table, still paged on the server", () => {
  const p = src("BusinessesPage.jsx");
  assert.match(p, /from "@\/components\/ui\/card"/);
  assert.match(p, /from "@\/components\/ui\/table"/);
  assert.equal((p.match(/<Card[ >]/g) ?? []).length, 1, "one card holds the list");
  assert.match(p, /<Table className=/);
  assert.match(p, /<BusinessRow key=\{b\.id\}/);
  assert.match(p, /data-id=\{b\.id\}/);
  assert.doesNotMatch(p, /@tanstack\/react-table|getPaginationRowModel|useReactTable/, "no client-side table");
  assert.match(p, /rpc\("zella_admin_businesses_page", \{ p: listRequest\(q, f, p\) \}\)/);
  assert.match(p, /onClick=\{\(\) => setPage\(list\.page - 1\)\} aria-label="Previous page"/);
  assert.match(p, /onClick=\{\(\) => setPage\(list\.page \+ 1\)\} aria-label="Next page"/);
  assert.match(p, /list\.total > PAGE_SIZE/);
  // a failed first load is the error state, never the empty one (UX-1)
  assert.match(p, /error && !loadedAt \? \(\s*<StateView state="error" title="Businesses didn't load" detail=\{error\} onRetry=\{refresh\} retrying=\{loading\} \/>/);
});

test("CodeAnt on #803: the Industry filter keeps industries whose count wasn't sent (the older list)", async () => {
  const { filterIndustries } = await import("../src/businessList.js");
  const ids = (list, chosen) => filterIndustries(list, chosen).map((i) => i.id);
  // the server-paged list sends a count: industries with none are left out, the chosen one always stays
  assert.deepEqual(ids([{ id: "a", businesses: 3 }, { id: "b", businesses: 0 }, { id: "c", businesses: 0 }], "c"), ["a", "c"]);
  // the older list (dashboard_data) sends no count: every industry stays, as the old chips did
  assert.deepEqual(ids([{ id: "a" }, { id: "b", businesses: null }], ""), ["a", "b"]);
  assert.deepEqual(filterIndustries(undefined, ""), []);
  assert.match(src("BusinessesPage.jsx"), /filterIndustries\(list\?\.industries, filters\.industryId\)/);
});

test("owner, 13 Dec 2026: the industry chips left with the Businesses rebuild (D-284), and their styles with them", async () => {
  const { existsSync } = await import("node:fs");
  assert.equal(existsSync(new URL("../src/admin/spaces/IndustryFilterChips.jsx", import.meta.url)), false);
  assert.doesNotMatch(src("admin/spaces/spaces.css"), /\.sp-ind-/);
  // the desk preview went with the kit business page (the page no longer uses its JourneyBar or NextStep): no leftovers
  assert.equal(existsSync(new URL("../src/admin/spaces/BusinessPreview.jsx", import.meta.url)), false);
  assert.doesNotMatch(src("business/locations.js"), /export function previewLocations/);
});

test("CodeAnt on #803: the Plan column says the billing interval and the subscription's state under the plan", async () => {
  const { planCell, planDetail } = await import("../src/businessList.js");
  assert.equal(planDetail(planCell({ tier: "pro", version: 2, billing_interval: "monthly" }, { status: "active" })), "Monthly, Active");
  assert.equal(planDetail(planCell({ tier: "pro", version: 2, billing_interval: "yearly" }, null)), "Yearly");
  assert.equal(planDetail(planCell(null, { status: "past_due" })), "Past due");
  assert.equal(planDetail(planCell(undefined, null)), "");
  assert.match(src("BusinessesPage.jsx"), /planDetail\(plan\)/);
});

test("CodeAnt on #803: on a phone a long stage badge wraps inside its 92px column, never into the actions", () => {
  const p = src("BusinessesPage.jsx");
  const cell = p.slice(p.indexOf('<TableCell className="tw:whitespace-normal">'), p.indexOf("{stage.note && <small className=\"tw:mt-1"));
  const badges = cell.match(/<StatusBadge [^>]*>/g) ?? [];
  assert.equal(badges.length, 2);
  for (const b of badges) assert.match(b, /className="tw:max-w-full tw:whitespace-normal"/, b);
});

test("CodeAnt on #803: rows from an earlier search can't be opened while the new one loads", () => {
  // pageable is false while the rows on screen belong to an earlier search or filter; they stay visible, dimmed,
  // and can't be clicked or reached, as the pager is already off for them
  const p = src("BusinessesPage.jsx");
  assert.match(p, /<TableBody ref=\{listBox\} onKeyDown=\{move\} inert=\{pageable \? undefined : true\} aria-busy=\{!pageable\}/);
  assert.match(p, /className=\{pageable \? undefined : "tw:opacity-60"\}/);
});
