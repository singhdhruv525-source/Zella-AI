// The admin menu's twelve sections (navigation/adminSections.js).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ADMIN_SECTIONS, SECTION_GROUPS, sectionLinks, sectionOf, visibleSections } from "../src/navigation/adminSections.js";

const dash = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
const navLabels = [...dash.slice(dash.indexOf("const NAVIGATION = ["), dash.indexOf("];", dash.indexOf("const NAVIGATION = ["))).matchAll(/label: "([^"]+)"/g)].map((m) => m[1]);

test("twelve sections, and every admin page is in exactly one", () => {
  assert.equal(ADMIN_SECTIONS.length, 12);
  const inSections = ADMIN_SECTIONS.flatMap((s) => s.pages);
  assert.deepEqual([...inSections].sort(), [...navLabels].sort());
  assert.equal(new Set(inSections).size, inSections.length);
  for (const s of ADMIN_SECTIONS) assert.ok(SECTION_GROUPS.includes(s.group), s.key);
});

test("the menu item opens the first page the admin may use; a section with none is hidden", () => {
  const onlyAudit = (p) => p === "Audit logs" || p === "Settings";
  const v = visibleSections(onlyAudit);
  assert.deepEqual(v.map((s) => s.key), ["Security", "Settings"]);
  assert.equal(v[0].entry, "Audit logs");
  assert.equal(visibleSections(() => true).find((s) => s.key === "Security").entry, "Security & abuse");
});

test("the links at the top of a page list only pages the admin may open, and only when there is somewhere to go", () => {
  const all = () => true;
  // Operations is one screen with its own tabs (owner, 20 Dec 2026): no row of links on top
  assert.deepEqual(sectionLinks("Automations", all), []);
  assert.deepEqual(sectionLinks("Platform operations", all), []);
  assert.deepEqual(sectionLinks("Messaging", all), []);
  // Businesses' pages are sub items in the sidebar (D-348 layout, owner 21 Dec 2026), so no row of links on top
  assert.deepEqual(sectionLinks("Businesses", all), []);
  assert.deepEqual(sectionLinks("Signups", (p) => p !== "Verification"), []);
  assert.deepEqual(sectionLinks("Users & access", (p) => p !== "Security & abuse"), ["Users & access", "Audit logs"]);
  assert.deepEqual(sectionLinks("Nope", all), []);
  // the Help assistant is its own item below Support (owner, 21 Dec 2026; D-349): no row of links between them
  assert.deepEqual(sectionLinks("Help assistant", all), []);
  assert.deepEqual(sectionLinks("Support", all), []);
  assert.equal(sectionOf("Verification").key, "Businesses");
  // Providers is its own item, right after Messaging (owner, 14 Dec 2026)
  assert.equal(sectionOf("Providers").key, "Providers");
  assert.equal(ADMIN_SECTIONS.findIndex((x) => x.key === "Providers"), ADMIN_SECTIONS.findIndex((x) => x.key === "Messaging") + 1);
});

test("the shell builds its menu from the sections and shows the links on list pages only", () => {
  assert.match(dash, /visibleSections\(\(page\) => allowed\(navItem\(page\)\)\)/);
  assert.match(dash, /sectionLinks\(activePage, \(page\) => allowed\(navItem\(page\)\)\)/);
  assert.match(dash, /<SectionLinks /);
});

test("sidebar sections are real links with their page's address; a plain click stays in the app (CodeRabbit, PR #159)", () => {
  assert.match(dash, /<a\n\s+key=\{section\.key\}\n\s+href=\{pathFor\(section\.entry\)\}/);
  assert.match(dash, /event\.button !== 0 \|\| event\.metaKey \|\| event\.ctrlKey \|\| event\.shiftKey \|\| event\.altKey\) return;\n\s+event\.preventDefault\(\);\n\s+onPick\(section\.entry\);/);
});
