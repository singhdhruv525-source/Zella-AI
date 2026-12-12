// Batch 1b (12 Dec 2026): Leads sort every lead on the server, and Clients page on the server instead of loading the
// newest 1,000 into the browser (sql/zella_crm_sorted_pages.sql; database checks in tests/crm_sorted_pages).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const leads = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
const kit = readFileSync(new URL("../src/ui/table/TableKit.jsx", import.meta.url), "utf8");

test("Leads asks the server for the chosen sort, so it orders every lead, not only the page on screen", () => {
  assert.match(leads, /useServerPages\("zella_leads_page_sorted", \{/);
  assert.match(leads, /p_sort: sort\?\.key \?\? "added", p_dir: sort\?\.dir \?\? "desc",/);
  assert.doesNotMatch(leads, /useServerPages\("zella_leads_page",/);
});

test("the Lead, Last contact, Next follow up and Added columns sort; the others don't", () => {
  for (const [key, sort] of [["lead", "name"], ["last", "last"], ["next", "next"], ["added", "added"]]) {
    assert.match(leads, new RegExp(`\\{ key: "${key}", [^}]*sort: "${sort}"`), key);
  }
  for (const key of ["stage", "source", "owner", "priority"]) assert.doesNotMatch(leads, new RegExp(`\\{ key: "${key}", [^}]*sort:`), key);
  assert.match(leads, /c\.sort && view === "list"\s*\? <SortHeader key=\{c\.key\} label=\{c\.label\} col=\{c\.sort\} sort=\{sort\} fallback=\{LEAD_DEFAULT_SORT\} onSort=\{setSort\} className=\{c\.wide \? "ba-wide" : undefined\} \/>/);
  assert.match(kit, /export function SortHeader\(\{ label, col, sort, fallback, onSort, align, className \}\)/);
});

test("Clients pages on the server: no 1,000 limit, no browser filtering, and no 'newest 1,000' notice", () => {
  assert.match(pages, /useServerPages\("zella_clients_page", \{/);
  assert.match(pages, /p_business_id: workspace\.id, p_query: search \|\| null, p_source: source === ALL_SOURCES \? null : source\.slice\(2\), p_sort: sort\?\.key \?\? "added", p_dir: sort\?\.dir \?\? "desc",/);
  assert.doesNotMatch(pages, /from\("customers"\)\.select\("\*"\)\.eq\("business_id", workspace\.id\)/);
  assert.doesNotMatch(pages, /Showing the newest 1,000/);
  // and the rows shown are exactly the server's page: nothing filters, searches, sorts or slices them in the browser
  const clients = pages.slice(pages.indexOf("function ClientsPage("), pages.indexOf('export { LeadsPage } from "./BusinessLeads";'));
  assert.match(clients, /const rows = list\.rows;/);
  assert.doesNotMatch(clients, /rows\.(filter|sort|slice)\(|list\.rows\.(filter|sort|slice)\(|phoneMatches|\.toLowerCase\(\)\.includes\(q\)/);
  assert.doesNotMatch(pages, /const CLIENT_SORT =/);
});

test("Clients' Source list is every source the business has, from the server, and the pager follows the server's pages", () => {
  assert.match(pages, /const sources = Array\.isArray\(list\.data\?\.sources\) \? list\.data\.sources : \[\];/);
  assert.match(pages, /<Pager page=\{list\.shownPage\} pages=\{list\.pages\} total=\{list\.total\} hasNext=\{list\.hasNext\} busy=\{list\.loading\}/);
});

test("Clients keeps the truthful states: a failed refresh keeps the last list and says so; a failed first load never shows 'No clients yet'", () => {
  assert.match(pages, /<Notice error=\{list\.status === "stale" \? `\$\{list\.error\} Showing the last list loaded\.` : list\.error\} onRetry=\{list\.reload\} \/>/);
  assert.match(pages, /list\.status === "failed" \? null : !rows\.length && list\.page > 0 \?/);
});

test("hiding the column the Leads table is sorted by goes back to the default order, so no hidden column orders the table", () => {
  assert.match(leads, /onToggle=\{\(key\) => \{\n\s+const next = toggleColumn\(LEAD_COLUMNS, prefs\.columns, key\);\n\s+if \(sort && !visibleColumns\(LEAD_COLUMNS, next\)\.some\(\(c\) => c\.sort === sort\.key\)\) setSort\(null\);\n\s+updatePrefs\(\{ \.\.\.prefs, columns: next \}\);\n\s+\}\}/);
  assert.match(leads, /onReset=\{\(\) => \{ if \(sort && !visibleColumns\(LEAD_COLUMNS, null\)\.some\(\(c\) => c\.sort === sort\.key\)\) setSort\(null\); updatePrefs\(\{ \.\.\.prefs, columns: null \}\); \}\}/);
});

test("Clients' empty state follows the search the server answered (the settled one), not the box mid typing", () => {
  assert.match(pages, /const search = useSettled\(\(query \?\? ""\)\.trim\(\)\);/);
  assert.match(pages, /const searching = Boolean\(search\);/);
  assert.doesNotMatch(pages, /const searching = Boolean\(\(?query/);
});

test("the Leads table always tells a screen reader its order, even when the sorted column is hidden", () => {
  assert.match(leads, /<table className="ba-table ba-lead-table">\n\s+<caption className="zv-visually-hidden">\{leadSortCaption\(sort \?\? LEAD_DEFAULT_SORT\)\}<\/caption>/);
  assert.match(leads, /export function leadSortCaption\(\{ key, dir \}\)/);
  assert.match(leads, /key === "name" \? \(dir === "asc" \? "A to Z" : "Z to A"\) : dir === "asc" \? "earliest first" : "latest first"/);
});

test("a later Clients page that has emptied (clients removed meanwhile) offers the first page, never a dead end", () => {
  assert.match(pages, /: !rows\.length && list\.page > 0 \? \(\n\s+<div className="ba-panel-body">\n\s+<Empty icon="group" title="Nothing more on this page"\n\s+action=\{<button type="button" className="ba-btn sm" onClick=\{list\.first\}>Back to the first page<\/button>\}>/);
});

test("All sources can't collide with a real source: sources are sent with an s: prefix, All sources as all", () => {
  assert.match(pages, /const ALL_SOURCES = "all";/);
  assert.match(pages, /const sourceKey = \(s\) => `s:\$\{s\}`;/);
  assert.match(pages, /const \[source, setSource\] = useState\(ALL_SOURCES\);/);
  assert.match(pages, /p_source: source === ALL_SOURCES \? null : source\.slice\(2\),/);
  assert.match(pages, /options=\{\[\[ALL_SOURCES, "All sources"\], \.\.\.sources\.map\(\(s\) => \[sourceKey\(s\), sourceLabel\(s\)\]\)\]\}/);
  assert.match(pages, /const filtered = searching \|\| source !== ALL_SOURCES;/);
});

test("a later Leads page that has emptied (bulk change or leads removed) offers the first page, never a dead end", () => {
  assert.match(leads, /: !leads\.length && list\.page > 0 \? \(\n\s+<Empty icon="person_add" title="Nothing more on this page"\n\s+action=\{<button type="button" className="ba-btn sm" onClick=\{list\.first\}>Back to the first page<\/button>\}>/);
});

test("on a phone, where the date columns are folded away, a Sort by picker offers the same sorts", () => {
  // every order a header can give, so a sort chosen at desk width is always one of the choices
  assert.match(leads, /export const LEAD_SORT_CHOICES = \[\["added:desc", "Newest first"\], \["added:asc", "Oldest first"\], \["name:asc", "Name A to Z"\], \["name:desc", "Name Z to A"\], \["last:desc", "Last contact, latest first"\], \["last:asc", "Last contact, earliest first"\], \["next:asc", "Next follow up, soonest first"\], \["next:desc", "Next follow up, latest first"\]\];/);
  assert.match(leads, /<span className="ba-lead-sortpick">\s*<ChipSelect label="Sort by" value=\{`\$\{\(sort \?\? LEAD_DEFAULT_SORT\)\.key\}:\$\{\(sort \?\? LEAD_DEFAULT_SORT\)\.dir\}`\}/);
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /\.ba-lead-sortpick \{ display: none; \}/);
  assert.match(css, /@media \(max-width: 767px\) \{ \.ba-lead-sortpick \{ display: inline-flex; \} \}/);
});

test("while a new sort or page loads, the last rows stay on screen but dimmed and marked busy (never the old order passed off as the new one)", () => {
  for (const src of [leads, pages]) {
    assert.match(src, /<div className=\{`ba-table-wrap\$\{list\.loading \? " zv-table-busy" : ""\}`\} tabIndex=\{0\} aria-busy=\{list\.loading \|\| undefined\}>/);
  }
  const kitCss = readFileSync(new URL("../src/ui/table/tableKit.css", import.meta.url), "utf8");
  // the rows keep full contrast; a bar along the top edge and the progress cursor say it's loading
  assert.match(kitCss, /\.zv-table-busy \{ position: relative; pointer-events: none; cursor: progress; \}/);
  assert.match(kitCss, /\.zv-table-busy::before \{ content: ""; position: absolute; inset: 0 0 auto 0; height: var\(--zella-space-1\); background: var\(--zella-primary\); z-index: 1; \}/);
  assert.doesNotMatch(kitCss, /\.zv-table-busy \{[^}]*opacity/);
  // the rows shown while loading are the last page the server sent, and the loader replaces them only before any page arrived
  assert.match(pages, /list\.status === "loading" \|\| \(list\.loading && !list\.data\) \? <div className="ba-panel-body"><ZellaLoader \/><\/div>/);
});

test("Clients sorts by Name, Added and Last contacted from their headers", () => {
  assert.match(pages, /<SortHeader label="Name" col="name" sort=\{sort\} onSort=\{setSort\} \/>/);
  assert.match(pages, /<SortHeader label="Added" col="added" sort=\{sort\} fallback=\{CLIENT_DEFAULT_SORT\} onSort=\{setSort\} \/>/);
  assert.match(pages, /<SortHeader label="Last contacted" col="last" sort=\{sort\} onSort=\{setSort\} \/>/);
});

test("after a page fails to load, the pager names the page the rows on screen belong to, not the one that failed", () => {
  const paging = readFileSync(new URL("../src/crm/paging.js", import.meta.url), "utf8");
  assert.match(paging, /shownPage: state\.data \? state\.dataPage : state\.page,/);
  for (const src of [leads, pages]) {
    assert.match(src, /<Pager page=\{list\.shownPage\} pages=\{list\.pages\} total=\{list\.total\} hasNext=\{list\.hasNext\} busy=\{list\.loading( \|\| bulkBusy)?\}/);
    assert.match(src, /onPage=\{\(n\) => \(n > list\.shownPage \? \(list\.page > list\.shownPage \? list\.reload\(\) : list\.next\(\)\) : list\.prev\(\)\)\}/);
  }
});

test("after a page fails to load, Next tries that page again instead of doing nothing", () => {
  for (const src of [leads, pages]) {
    assert.match(src, /onPage=\{\(n\) => \(n > list\.shownPage \? \(list\.page > list\.shownPage \? list\.reload\(\) : list\.next\(\)\) : list\.prev\(\)\)\}/);
  }
});
