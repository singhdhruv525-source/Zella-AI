// CodeAnt on PR 935 at fd5d85687.
// 5007287942: the compact 76px sidebar dock (wider than 900px, the owner's Appearance choice) showed the Businesses sub
// pages as words with the rail's indent. It now gets the same icon only treatment as the 601 to 900px rail: centred
// 44px icon links with the waiting count as a small badge, named by aria-label and title. The words stay wherever the
// sidebar is open (the expanded sidebar, the tablet's open sidebar, the phone's side panel).
// The rail look is written once (the sub items read custom properties); each narrow context only switches it on.
// Source checks: nothing calls a server.
//   cd web && node --test tests/signupsThreads935f.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const CSS = readFileSync(new URL("../src/OwnerDashboard.css", import.meta.url), "utf8");

// the custom properties one rule sets, as a sorted "name: value" list
const varsOf = (body) => [...body.matchAll(/(--zv-sub-[a-z-]+)\s*:\s*([^;]+);/g)].map((m) => `${m[1]}: ${m[2].trim()}`).sort();
const ruleBody = (selector) => {
  const at = CSS.indexOf(selector);
  if (at < 0) return "";
  const open = CSS.indexOf("{", at);
  return CSS.slice(open + 1, CSS.indexOf("}", open));
};

const DOCK = 'html[data-zella-sidebar="compact"] .owner-sidebar:not(.open)';

test("5007287942: the compact dock switches the sub items to icons", () => {
  const dock = varsOf(ruleBody(DOCK));
  assert.ok(dock.includes("--zv-sub-icon: inline-flex"), "the icon shows in the dock");
  assert.ok(dock.includes("--zv-sub-text: none"), "the words hide in the dock");
  assert.ok(dock.includes("--zv-sub-width: var(--zella-tap-min)"), "each icon link is tap-min wide");
  const media = CSS.slice(0, CSS.indexOf(DOCK)).lastIndexOf("@media (min-width: 601px)");
  assert.ok(media >= 0, "the dock rule lives where the sidebar is shown beside the page");
});

test("5007287942: the dock and the 601 to 900px rail use exactly the same rail look", () => {
  const rail = varsOf(ruleBody(".owner-sidebar:not(.open) { /* rail */"));
  assert.ok(rail.length >= 8, "the rail sets the sub item properties");
  assert.deepEqual(varsOf(ruleBody(DOCK)), rail, "one look, switched on in two places");
});

test("5007287942: the sub item rules are written once and read the switches", () => {
  assert.match(CSS, /\.owner-nav-subicon \{[^}]*display: var\(--zv-sub-icon, none\)/);
  assert.match(CSS, /\.owner-nav-subtext \{[^}]*display: var\(--zv-sub-text, inline\)/);
  assert.equal(CSS.match(/\.owner-nav-subicon \{/g)?.length, 1, "no second copy of the icon rule");
  assert.doesNotMatch(CSS, /\.pn-panel \.owner-nav-sub/, "the phone panel sits outside the sidebar and keeps the words by default");
});
