import test from "node:test";
import assert from "node:assert/strict";
import { dialogBoxFocus } from "../src/useDialogFocus.js";

// The shared sheet and the CRM's centred dialog (owner, 4 Dec 2026; UX-17): when one opens, focus goes to the dialog
// itself, not to its first control (the sheet's drag handle or the Close button), so no focus ring shows on a tap or a
// click. An element marked data-autofocus still takes focus first. Keyboard users then Tab to the controls.
const box = (autofocus) => ({ querySelector: (sel) => (sel === "[data-autofocus]" ? autofocus : null), name: "box" });

test("focus goes to the dialog itself, not its first control", () => {
  const b = box(null);
  const handle = { name: "handle" };
  assert.equal(dialogBoxFocus(b, [handle]), b);
});

test("an element marked data-autofocus still wins", () => {
  const field = { name: "field" };
  assert.equal(dialogBoxFocus(box(field), [{ name: "handle" }, field]), field);
});

test("no dialog: nothing to focus", () => {
  assert.equal(dialogBoxFocus(null, []), null);
});
