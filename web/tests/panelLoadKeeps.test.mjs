// CodeAnt on #816 (4992508423): a reread that fails after a panel has loaded keeps the editor (and its unsaved changes)
// on screen with a stale notice, never swapping it for the error card; the editor stays in the same place in the tree
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("PanelLoad keeps the loaded editor when a reread fails", () => {
  const s = readFileSync(new URL("../src/components/zv/SettingsParts.jsx", import.meta.url), "utf8");
  const fn = s.slice(s.indexOf("export function PanelLoad"), s.indexOf("const NOTE ="));
  assert.match(fn, /if \(state\.error && !state\.data\)/, "the error card only when nothing loaded yet");
  assert.match(fn, /state="stale"/, "a failed reread says the panel didn't refresh");
  assert.match(fn, /<>\{state\.error \? <StateView[\s\S]*\{children\(state\.data\)\}<\/>/, "the editor keeps one place in the tree");
});
