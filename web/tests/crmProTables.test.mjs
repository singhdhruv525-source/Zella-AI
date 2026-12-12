import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
const kit = readFileSync(new URL("../src/ui/table/TableKit.jsx", import.meta.url), "utf8");
const kitCss = readFileSync(new URL("../src/ui/table/tableKit.css", import.meta.url), "utf8");

test("Leads: a Columns menu, with the lead's name always shown and Added and Priority hidden at first", () => {
  assert.match(src, /\{ key: "lead", label: "Lead", locked: true \}/);
  assert.match(src, /\{ key: "added", label: "Added", wide: true, hidden: true \}/);
  assert.match(src, /<ColumnsMenu columns=\{LEAD_COLUMNS\} shown=\{shownCols\}/);
  assert.match(src, /const prefsKey = `\$\{workspace\.id\}:leads`;/);
});

test("Leads: rows can be ticked and acted on together, never by a viewer", () => {
  assert.match(src, /const canEdit = workspace\.role !== "viewer";/);
  assert.match(src, /\{canEdit && <th className="zv-col-select"><SelectAll/);
  assert.match(src, /\{canEdit && \(\n\s+<BulkBar count=\{selected\.size\}/);
});

test("bulk actions use the same server functions as one lead, and report only what the server confirmed", () => {
  assert.match(src, /supabase\.rpc\("zella_assign_lead", \{ p_customer_id: id, p_user_id: v === "none" \? null : v \}\)/);
  assert.match(src, /supabase\.rpc\("zella_set_lead_stage", \{ p_customer_id: id, p_stage: v \}\)/);
  assert.match(src, /r\.status === "fulfilled" && !r\.value\?\.error/);
  assert.match(src, /bulkSummary\(done, ids\.length, ok, ids\.length - ok\)/);   // inside withUnchanged (below)
});

test("Lost is never a bulk move, since it asks for a reason", () => {
  assert.doesNotMatch(src.match(/const BULK_STAGES = \[[^\n]*\]/)[0], /lost/);
});

test("a new page, filter or view clears the selection", () => {
  assert.match(src, /useEffect\(\(\) => \{ setSelected\(new Set\(\)\); \}, \[pageIds, view\]\);/);
});

test("the table kit is accessible: aria-sort on headers, a named mixed select all, Escape closes Columns", () => {
  assert.match(kit, /<th scope="col" aria-sort=\{state\}/);
  assert.match(kit, /aria-checked=\{mixed \? "mixed" : checked\}/);
  assert.match(kit, /e\.key === "Escape"\) \{ setOpen\(false\); button\.current\?\.focus\(\);/);
  assert.match(kit, /role="region" aria-label="Selected rows"/);
});

test("the table kit uses tokens only", () => {
  assert.doesNotMatch(kitCss, /#[0-9a-fA-F]{3,6}\b/);
});

test("on a phone the select column hides, so the table never scrolls sideways", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /\.ba-lead-table \.zv-col-select \{ display: none; \}/);
});

test("Clients sorts on the server by name, added or last contacted, and defaults to newest first", () => {
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  // a client with only a company name (no first or last name) is still ordered, after the named ones, by company
  assert.match(pages, /const CLIENT_SORT = \{ name: \["first_name", "last_name", "company_name"\], added: \["created_at"\], last: \["last_contacted_at"\] \};/);
  assert.match(pages, /\(sort \? CLIENT_SORT\[sort\.key\] : \["created_at"\]\)\.forEach\(\(col\) => \{ req = req\.order\(col, \{ ascending: sort \? sort\.dir === "asc" : false, nullsFirst: false \}\); \}\);/);
  assert.match(pages, /<SortHeader label="Name" col="name" sort=\{sort\} onSort=\{setSort\} \/>/);
  assert.match(pages, /\[workspace\.id, refreshKey, sort\?\.key, sort\?\.dir\]/);
});

test("Clients: the 1,000 notice says which 1,000 are shown, newest by default or the first in the chosen order", () => {
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  const notice = pages.match(/\(data\?\.length \?\? 0\) >= 1000 && \([\s\S]*?\n      \)\}/)[0];
  assert.match(notice, /sort\s*\?/, "the words depend on whether a sort is chosen");
  assert.match(notice, /Showing the first 1,000 \$\{term\("customers"\)\.toLowerCase\(\)\} in this order\./);
  assert.match(notice, /Showing the newest 1,000 \$\{term\("customers"\)\.toLowerCase\(\)\}\./);
});

test("Clients: before any header click, Added reads as sorted newest first for screen readers", () => {
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  assert.match(pages, /<SortHeader label="Added" col="added" sort=\{sort\} fallback=\{CLIENT_DEFAULT_SORT\} onSort=\{setSort\} \/>/);
  assert.match(pages, /const CLIENT_DEFAULT_SORT = \{ key: "added", dir: "desc" \};/);
  assert.match(kit, /export function SortHeader\(\{ label, col, sort, fallback, onSort, align \}\)/);
  assert.match(kit, /ariaSort\(sort, col, fallback\)/);
});

test("a select box has a target of at least 24 by 24 CSS pixels (WCAG 2.5.8)", () => {
  assert.match(kit, /<label className="zv-select-hit" onClick=\{\(e\) => e\.stopPropagation\(\)\}>/);
  assert.match(kitCss, /\.zv-select-hit \{[^}]*min-width: 24px;[^}]*min-height: 24px;/);
});

test("on a phone the bulk bar hides with the select column, so a desk selection can't be acted on unseen", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  const phone = css.match(/@media \(max-width: 767px\) \{   \/\* a phone folds source[\s\S]*?\n\}/)[0];
  assert.match(phone, /\.ba-lead-panel \.zv-bulkbar \{ display: none; \}/);
  const src2 = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
  assert.match(src2, /<section className="ba-panel ba-lead-panel">/);
});

test("a new page, filter, source, owner, search or view clears the selection at once, before the new rows arrive", () => {
  assert.match(src, /const selectionKey = \[view, filter, source, assignee, \(query \?\? ""\)\.trim\(\), list\.page\]\.join\("\|"\);/);
  assert.match(src, /useEffect\(\(\) => \{ setSelected\(new Set\(\)\); \}, \[selectionKey\]\);/);
});

test("while a bulk action runs, the select boxes and the pager are disabled, so the selection can't change under it", () => {
  assert.match(src, /<SelectAll disabled=\{bulkBusy\}/);
  assert.match(src, /<SelectBox disabled=\{bulkBusy\}/);
  assert.match(src, /busy=\{list\.loading \|\| bulkBusy\}/);
  assert.match(kit, /export function SelectBox\(\{ checked, mixed = false, label, onChange, disabled = false \}\)/);
  assert.match(kit, /aria-label=\{label\} disabled=\{disabled\}/);
});

test("Columns is a disclosure, not a menu: aria-expanded and aria-controls, no aria-haspopup", () => {
  assert.doesNotMatch(kit, /aria-haspopup/);
  assert.match(kit, /aria-expanded=\{open\} aria-controls=\{panelId\}/);
  assert.match(kit, /<fieldset id=\{panelId\} className="zv-colmenu-panel">/);
  assert.match(kit, /Escape closes it and returns focus to the button; a click outside closes it and leaves focus where the/);
});

test("on a phone the Columns button, Reset and the sort headers are 44px targets", () => {
  const phone = kitCss.match(/@media \(max-width: 767px\) \{[\s\S]*?\n\}/)[0];
  assert.match(phone, /\.zv-colmenu > \.ba-btn, \.zv-colmenu-panel \.ba-link, \.zv-sort \{ min-height: var\(--zella-tap-min\); \}/);
});

test("in Glass, the Columns panel and the bulk bar are nearly solid, like every other menu over content", () => {
  const glass = readFileSync(new URL("../src/styles/glass.css", import.meta.url), "utf8");
  const rule = glass.match(/\/\* menus, dialogs and the notification panel sit over other content: nearly solid \*\/\n[^{]*\{\n  background: var\(--glass-solid\);/)[0];
  assert.match(rule, /\.zv-colmenu-panel/);
  assert.match(rule, /\.zv-bulkbar/);
});

test("bulk Assign skips leads that already have that owner, and says so", () => {
  assert.match(src, /async function bulk\(done, call, unchanged = null, unchangedText = ""\) \{/);
  assert.match(src, /const same = unchanged \? \[\.\.\.selected\]\.filter\(\(id\) => unchanged\(leads\.find\(\(p\) => p\.id === id\)\)\) : \[\];/);
  assert.match(src, /\(p\) => \(p\?\.assigned_to \?\? "none"\) === v, "already had that owner"/);
  assert.match(src, /onNotice\?\.\(withUnchanged\(ids\.length \? bulkSummary\(done, ids\.length, ok, ids\.length - ok\) : null, same\.length, unchangedText\)\);/);
});

test("while a bulk action runs, no lead opens, so its own actions can't race the bulk change", () => {
  assert.match(src, /const setOpenId = \(id\) => \{ if \(id && bulkBusy\) return; setOpened\(id \? leads\.find\(\(p\) => p\.id === id\) \?\? null : null\); \};/);
});

test("on a phone the Columns menu hides: the detail columns fold under the name there, so choosing them would do nothing", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  const phone = css.match(/@media \(max-width: 767px\) \{   \/\* a phone folds source[\s\S]*?\n\}/)[0];
  assert.match(phone, /\.ba-lead-tools \.zv-colmenu \{ display: none; \}/);
});

test("Clients: a new sort shows the table as busy (dimmed, aria-busy) until the new order arrives", () => {
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  assert.match(pages, /<div className=\{`ba-table-wrap\$\{loading \? " zv-table-busy" : ""\}`\} tabIndex=\{0\} aria-busy=\{loading \|\| undefined\}>/);
  assert.match(kitCss, /\.zv-table-busy \{ opacity: 0\.6; \}/);
});

test("bulk Move to skips leads already in that stage, so converting twice never re-runs on the server (even before #788 is live)", () => {
  const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
  assert.match(src, /bulk\("Stage changed", \(id\) => supabase\.rpc\("zella_set_lead_stage", \{ p_customer_id: id, p_stage: v \}\),\s*\(p\) => Boolean\(p\) && leadStage\(p\) === v, "already had that stage"\)/);
});

test("bulk Move to compares the stage the lead shows (contacted by history counts), not only the stored one", () => {
  const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
  assert.match(src, /\(p\) => Boolean\(p\) && leadStage\(p\) === v, "already had that stage"\)/);
});

test("Clients goes back to page 1 when the sort changes, so a new order never opens on an empty later page", () => {
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  assert.match(pages, /useEffect\(\(\) => setPage\(0\), \[filter, source, query, mode, sort\?\.key, sort\?\.dir\]\);/);
});

test("Leads marks its table busy while a new page loads, like Clients", () => {
  const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
  assert.match(src, /<div className=\{`ba-table-wrap\$\{list\.loading \? " zv-table-busy" : ""\}`\} tabIndex=\{0\} aria-busy=\{list\.loading \|\| undefined\}>/);
});

test("sort headers and the other table controls are full touch size across the whole phone layout (under 768px)", () => {
  const css = readFileSync(new URL("../src/ui/table/tableKit.css", import.meta.url), "utf8");
  assert.match(css, /@media \(max-width: 767px\) \{\n  \.zv-select \{ width: 22px; height: 22px; \}\n  \.zv-colmenu-panel label \{ min-height: var\(--zella-tap-min\); \}\n  \.zv-colmenu > \.ba-btn, \.zv-colmenu-panel \.ba-link, \.zv-sort \{ min-height: var\(--zella-tap-min\); \}/);
});
