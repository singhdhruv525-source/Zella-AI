// The CRM feature map (docs/superpowers/specs/crm-feature-map.md) must list every menu entry and every settings page
// exactly once, each with one of the five statuses, so no page is lost in the redesign.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../../", import.meta.url));
const read = (p) => readFileSync(root + p, "utf8");
const STATUSES = new Set(["keep", "merge", "move", "remove", "gap"]);

export function navIds(src) {
  const start = src.indexOf("export const NAV_ITEMS");
  const body = src.slice(start, src.indexOf("];", src.indexOf("{ id: \"settings\"", start)) + 2);
  return [...body.matchAll(/\{\s*id: "([a-z-]+)"/g)].map((m) => m[1]);
}

export function settingsPages(src) {
  const out = [];
  let section = null;
  for (const line of src.split("\n")) {
    const s = line.match(/\{ key: "([a-z-]+)", label: "[^"]*", icon:/);
    if (s) section = s[1];
    for (const p of line.matchAll(/page\("([a-z-]+)", "[^"]*"/g)) out.push(`${section}/${p[1]}`);
  }
  return out;
}

function mapRows(md) {
  const rows = [];
  let inPages = false;
  for (const line of md.split("\n")) {
    if (/^## Pages/.test(line)) { inPages = true; continue; }
    if (/^## /.test(line)) inPages = false;
    if (!inPages || !line.startsWith("|") || /^\|\s*(-|Current page)/.test(line)) continue;
    const cells = line.split("|").slice(1, -1).map((c) => c.trim());
    rows.push({ key: cells[1].replace(/`/g, ""), status: cells[9] });
  }
  return rows;
}

test("every menu entry and settings page appears exactly once with a known status", () => {
  const ids = navIds(read("web/src/navigation/navConfig.js")).map((id) => `nav:${id}`);
  const pages = settingsPages(read("web/src/BusinessSettings.jsx")).map((k) => `settings:${k}`);
  assert.ok(ids.length > 30, `expected the full menu, got ${ids.length}`);
  assert.ok(pages.length > 80, `expected every settings page, got ${pages.length}`);
  const rows = mapRows(read("docs/superpowers/specs/crm-feature-map.md"));
  for (const want of [...ids, ...pages]) {
    const hits = rows.filter((r) => r.key === want);
    assert.equal(hits.length, 1, `${want} appears ${hits.length} times in the map`);
    assert.ok(STATUSES.has(hits[0].status), `${want} has status "${hits[0].status}"`);
  }
});
