// CRM building blocks (redesign phase 1): thin wrappers over the approved CRM components (Pill, PageHead, Empty, the
// Today number card), so the redesign adds no new look. The logic: a figure that didn't load is a small note, never 0;
// badge tones follow docs/DESIGN_SYSTEM.md "Badge tones".
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { badgeTone, tileState } from "../src/ui/blocksLogic.js";

test("a figure that didn't load is a small note, never 0", () => {
  const s = tileState({ loaded: false, error: true });
  assert.equal(s.kind, "missing");
  assert.equal(s.text, "Didn't load");
  assert.equal(s.trend, null);
});

test("a true zero reads 0", () => {
  assert.deepEqual(tileState({ value: 0, loaded: true }), { kind: "zero", value: 0, text: "0", trend: null });
});

test("a trend only when there is an earlier figure", () => {
  assert.equal(tileState({ value: 12, previous: 8, loaded: true }).trend, "up");
  assert.equal(tileState({ value: 3, previous: 8, loaded: true }).trend, "down");
  assert.equal(tileState({ value: 8, previous: 8, loaded: true }).trend, "flat");
  assert.equal(tileState({ value: 8, loaded: true }).trend, null);
});

test("the trend says how much, and its colour follows what is good for this figure", () => {
  const up = tileState({ value: 12, previous: 8, loaded: true });
  assert.equal(up.change, "Up 50% vs last period");
  assert.equal(up.tone, "up");
  assert.equal(tileState({ value: 12, previous: 8, loaded: true, upIsGood: false }).tone, "down");
  assert.equal(tileState({ value: 4, previous: 8, loaded: true }).change, "Down 50% vs last period");
  assert.equal(tileState({ value: 8, previous: 8, loaded: true }).change, "Same as last period");
  assert.equal(tileState({ value: 3, previous: 0, loaded: true }).change, "Up from 0 last period");
});

test("still loading is neither zero nor missing", () => {
  assert.equal(tileState({ loaded: false }).kind, "loading");
});

test("badge tones follow the design system table", () => {
  for (const w of ["Live", "Active", "Ready", "Healthy"]) assert.equal(badgeTone(w), "success", w);
  for (const w of ["Trial", "In progress", "Scheduled"]) assert.equal(badgeTone(w), "info", w);
  for (const w of ["Draft", "Not yet", "Pending", "Paused", "Paused for payment"]) assert.equal(badgeTone(w), "warning", w);
  for (const w of ["Failed", "Suspended", "Urgent"]) assert.equal(badgeTone(w), "danger", w);
  for (const w of ["Canceled", "No plan", "Not available yet", "Confirmed", undefined]) assert.equal(badgeTone(w), "", String(w));
});

test("the blocks add no stylesheet and reuse the approved CRM classes", () => {
  const dir = new URL("../src/ui/", import.meta.url);
  const files = readdirSync(dir);
  assert.ok(!files.includes("blocks.css"), "blocks.css must not exist");
  const src = (f) => readFileSync(new URL(f, dir), "utf8");
  assert.match(src("SummaryTile.jsx"), /ba-kpi/);
  assert.match(src("SummaryTile.jsx"), /ba-kpi-missing/);
  assert.match(src("StatusBadge.jsx"), /Pill/);
  assert.match(src("EmptyState.jsx"), /Empty/);
  assert.match(src("PageHeader.jsx"), /PageHead/);
});

// CodeAnt on #747 (SummaryTile.jsx:10): the plan's contract is SummaryTile({ label, state, onRetry, icon }), state being
// tileState's answer. A caller passing state gets its figure drawn, never the loading ellipsis; the raw props still work.
test("SummaryTile takes the documented state, and tileState carries the figure", () => {
  assert.equal(tileState({ value: 7, previous: 5, loaded: true }).value, 7);
  assert.equal(tileState({ value: 0, loaded: true }).value, 0);
  const tile = readFileSync(new URL("../src/ui/SummaryTile.jsx", import.meta.url), "utf8");
  assert.match(tile, /export function SummaryTile\(\{[^}]*\bstate\b/);
  assert.match(tile, /const s = state \?\? tileState\(/);
  assert.match(tile, /<CountUp value=\{Number\(s\.value\)\} \/>/);
});
