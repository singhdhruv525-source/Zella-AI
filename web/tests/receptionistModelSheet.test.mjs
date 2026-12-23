// CodeAnt on #849 (ReceptionistStep ~189): closing the Conversation style panel unmounted the model card, whose cleanup
// cleared the unsaved flag, so an AI model chosen but not saved was dropped without a word. The panel now stays open
// while the model has unsaved changes and says what to do: Save model, or the Cancel next to it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const step = readFileSync(new URL("../src/wizard/ReceptionistStep.jsx", import.meta.url), "utf8");

test("the panel can't close while the AI model has unsaved changes", async () => {
  const { panelCloseBlock } = await import("../src/wizard/receptionistSummary.js");
  assert.equal(panelCloseBlock({ modelDirty: false }), null);
  assert.equal(panelCloseBlock({ modelDirty: true }), "The AI model has unsaved changes. Select Save model to save it, or the Cancel next to Save model to undo it, before closing.");
});

test("Cancel, Keep changes, the close button and Open Automations all ask first", () => {
  assert.match(step, /const closeBlocked = \(\) => \{ const note = panelCloseBlock\(\{ modelDirty \}\); setCloseNote\(note\); return Boolean\(note\); \};/);
  assert.match(step, /const cancel = \(\) => \{ if \(closeBlocked\(\)\) return;/);
  assert.match(step, /const keep = \(\) => \{ if \(closeBlocked\(\)\) return false;/);
  assert.match(step, /onClick=\{\(\) => \{ if \(keep\(\)\) onGoTo\("automations"\); \}\}/);
  assert.match(step, /<Sheet open=\{Boolean\(part\)\} onOpenChange=\{\(o\) => \{ if \(!o\) cancel\(\); \}\}>/);
  assert.match(step, /\{closeNote && <Alert variant="destructive" role="alert"><AlertTitle className="tw:line-clamp-none">\{closeNote\}<\/AlertTitle><\/Alert>\}/);
});

test("the model card's report is a stable function, so it doesn't clear and set the flag on every render", () => {
  assert.match(step, /const modelChanged = useCallback\(\(d\) => \{ setModelDirty\(Boolean\(d\)\); onModelDirty\?\.\(d\); if \(!d\) setCloseNote\(null\); \}, \[onModelDirty\]\);/);
  assert.match(step, /<ModelCard businessId=\{businessId\} bare onDirty=\{modelChanged\} \/>/);
});
