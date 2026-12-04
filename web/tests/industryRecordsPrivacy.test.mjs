// The Industries > Industry records editor sends each field's private flag back on save, so a save never asks to make
// a private field ordinary (sql/zella_preset_field_privacy.sql refuses that; PRV-3).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const editor = readFileSync(new URL("../src/IndustryRecords.jsx", import.meta.url), "utf8");
const save = editor.slice(editor.indexOf("function forSave("), editor.indexOf("export default function IndustryRecords"));

test("forSave keeps a field's private flag", () => {
  assert.ok(save.length > 0, "forSave found");
  assert.match(save, /\.\.\.\(f\.sensitive === true \? \{ sensitive: true \} : \{\}\)/);
});
