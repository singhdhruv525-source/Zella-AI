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
  assert.match(src, /onNotice\?\.\(bulkSummary\(done, ids\.length, ok, ids\.length - ok\)\)/);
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
  assert.match(pages, /const CLIENT_SORT = \{ name: \["first_name", "last_name"\], added: \["created_at"\], last: \["last_contacted_at"\] \};/);
  assert.match(pages, /\(sort \? CLIENT_SORT\[sort\.key\] : \["created_at"\]\)\.forEach\(\(col\) => \{ req = req\.order\(col, \{ ascending: sort \? sort\.dir === "asc" : false, nullsFirst: false \}\); \}\);/);
  assert.match(pages, /<SortHeader label="Name" col="name" sort=\{sort\} onSort=\{setSort\} \/>/);
  assert.match(pages, /\[workspace\.id, refreshKey, sort\?\.key, sort\?\.dir\]/);
});
