// CRM building blocks (redesign phase 1): the logic behind summary tiles and badges, and the rules their stylesheet
// must keep (tokens only, motion off under reduced motion).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { badgeTone, tileState } from "../src/ui/blocksLogic.js";

test("a figure that didn't load is a small note, never 0", () => {
  const s = tileState({ loaded: false, error: true });
  assert.equal(s.kind, "missing");
  assert.equal(s.text, "Didn't load");
  assert.equal(s.trend, null);
});

test("a true zero reads 0", () => {
  assert.deepEqual(tileState({ value: 0, loaded: true }), { kind: "zero", text: "0", trend: null });
});

test("a trend only when there is an earlier figure", () => {
  assert.equal(tileState({ value: 12, previous: 8, loaded: true }).trend, "up");
  assert.equal(tileState({ value: 3, previous: 8, loaded: true }).trend, "down");
  assert.equal(tileState({ value: 8, previous: 8, loaded: true }).trend, "flat");
  assert.equal(tileState({ value: 8, loaded: true }).trend, null);
  assert.equal(tileState({ value: 8, previous: null, loaded: true }).trend, null);
});

test("large figures are grouped", () => {
  assert.equal(tileState({ value: 12345, loaded: true }).text, "12,345");
});

test("still loading is neither zero nor missing", () => {
  assert.equal(tileState({ loaded: false }).kind, "loading");
});

test("badge tones", () => {
  assert.equal(badgeTone("Paused for payment"), "warning");
  assert.equal(badgeTone("Paused"), "warning");
  assert.equal(badgeTone("Confirmed"), "success");
  assert.equal(badgeTone("Live"), "live");
  assert.equal(badgeTone("Failed"), "danger");
  assert.equal(badgeTone("Overdue"), "danger");
  assert.equal(badgeTone("unknown"), "neutral");
  assert.equal(badgeTone(undefined), "neutral");
});

const css = readFileSync(new URL("../src/ui/blocks.css", import.meta.url), "utf8");
test("blocks.css uses tokens only", () => {
  const noComments = css.replace(/\/\*[\s\S]*?\*\//g, "");
  assert.doesNotMatch(noComments, /#[0-9a-fA-F]{3,8}\b/, "hex colour");
  assert.doesNotMatch(noComments, /\brgba?\(/, "rgb colour");
  assert.doesNotMatch(noComments, /font-size:\s*\d/, "font size outside a token");
});
test("blocks.css turns motion off under reduced motion", () => {
  assert.match(css, /@media \(prefers-reduced-motion: reduce\)\s*\{[\s\S]*animation: none/);
});
