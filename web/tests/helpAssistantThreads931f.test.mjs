// CodeAnt on #931 at 79c16aa87 (threads 5006254260, 5006255808, 5006255825): the Help assistant page.
// The model picker has no empty choice once a model is saved (the server refuses "") and only a disabled placeholder
// before; Archive with unsaved edits says they are lost, like Restore; each rule switch is named by its row's title.
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/helpAssistantThreads931f.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { archiveWords, modelOptions } from "../src/admin/helpAssistant/helpAssistant.js";

const PAGE = readFileSync(new URL("../src/admin/helpAssistant/HelpAssistantPage.jsx", import.meta.url), "utf8");

test("5006254260: with a saved model there is no empty choice; without one it is a disabled placeholder", () => {
  assert.deepEqual(modelOptions(["m-a", "m-b"], "m-a"), [{ value: "m-a", label: "m-a" }, { value: "m-b", label: "m-b" }]);
  // a saved model no longer on the list is still shown, so the picker never goes blank
  assert.deepEqual(modelOptions(["m-b"], "m-old").map((o) => o.value), ["m-b", "m-old"]);
  assert.deepEqual(modelOptions(["m-a"], ""), [{ value: "", label: "Not picked yet", disabled: true }, { value: "m-a", label: "m-a" }]);
  assert.deepEqual(modelOptions([], null), [{ value: "", label: "No approved models yet", disabled: true }]);
  assert.match(PAGE, /modelOptions\(models, saved\?\.model\)\.map\(\(o\) => <NativeSelectOption key=\{o\.value \|\| "none"\} value=\{o\.value\} disabled=\{o\.disabled\}>/);
});

test("5006255808: Archive with unsaved edits says they are lost, like Restore", () => {
  assert.match(archiveWords(true), /You have unsaved changes\. Archiving discards them/);
  assert.doesNotMatch(archiveWords(false), /unsaved/);
  assert.match(PAGE, /: confirm === "archive"\s*\? archiveWords\(dirty\)/);
  assert.match(PAGE, /confirm === "archive" \? \(dirty \? "Keep editing" : "Cancel"\)/);
});

test("5006255825: each rule switch is named by its row's title", () => {
  assert.match(PAGE, /<span id=\{`\$\{id\}-title`\} className="tw:font-medium">\{title\}<\/span>/);
  assert.match(PAGE, /<Switch id=\{id\} aria-labelledby=\{`\$\{id\}-title`\} aria-describedby=\{`\$\{id\}-text`\}/);
});
