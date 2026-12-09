// The pop-up system (owner decision MA3): the pure rules behind every Popup. Sizes and tints, which control takes
// focus when it opens (UX-17), what Escape and the scrim do (top layer only, the unsaved guard first, nothing while
// saving: UX-6), the step tracker's words and the typed confirm.
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  SIZES, TINTS, popupKind, popupClass, escapeAction, initialFocus, stepStates, stepWord, typedState, wordTiles,
  createLayers, isDirty, safeTint, dragBelongs,
} from "../src/ui/popupLogic.js";

test("four sizes: narrow and wide side panels, two dialog widths", () => {
  assert.deepEqual(SIZES, { narrow: 480, wide: 940, dialog: 460, dialog560: 560 });
  assert.equal(popupKind("narrow"), "side");
  assert.equal(popupKind("wide"), "side");
  assert.equal(popupKind("dialog"), "dialog");
  assert.equal(popupKind("dialog560"), "dialog");
  assert.equal(popupKind("anything else"), "side", "an unknown size falls back to the narrow side panel");
});

test("seven tints, and an unknown one is the business tint", () => {
  assert.deepEqual(TINTS, ["biz", "core", "nova", "cust", "apex", "calm", "danger"]);
  assert.equal(safeTint("nova"), "nova");
  assert.equal(safeTint("red"), "biz");
  assert.equal(safeTint(undefined), "biz");
});

test("class names carry the kind, size and tint", () => {
  assert.equal(popupClass({ size: "wide", tint: "core" }), "zp zp-side zp-wide zp-t-core");
  assert.equal(popupClass({ size: "dialog", tint: "danger" }), "zp zp-dialog zp-s-dialog zp-t-danger");
  assert.equal(popupClass({ size: "dialog560" }), "zp zp-dialog zp-s-dialog560 zp-t-biz");
  assert.equal(popupClass({}), "zp zp-side zp-narrow zp-t-biz");
});

test("Escape: nothing while saving, the guard first with unsaved input, else close", () => {
  assert.equal(escapeAction({ busy: true }), "ignore");
  assert.equal(escapeAction({ busy: true, dirty: true }), "ignore", "saving wins over unsaved input");
  assert.equal(escapeAction({ dirty: true }), "guard");
  assert.equal(escapeAction({ dirty: true, guard: true }), "ignore", "the guard is its own top layer and answers its own Escape");
  assert.equal(escapeAction({}), "close");
  assert.equal(escapeAction({ closable: false }), "ignore", "a dialog that must be answered has no way out but its buttons");
});

const el = (name, o = {}) => ({ name, ...o });
test("focus: data-autofocus first, then the safe button in a danger dialog, then the first field", () => {
  const safe = el("cancel"), field = el("reason"), auto = el("auto"), btn = el("ok");
  assert.equal(initialFocus({ autofocus: auto, danger: true, safe, fields: [field], buttons: [btn] }), auto);
  assert.equal(initialFocus({ danger: true, safe, fields: [field], buttons: [btn] }), safe, "danger: the safe button, even with fields");
  assert.equal(initialFocus({ safe, fields: [field], buttons: [btn] }), field);
  assert.equal(initialFocus({ fields: [], buttons: [btn, safe] }), btn, "no field: the first button");
  const box = el("box");
  assert.equal(initialFocus({ fields: [], buttons: [], box }), box, "nothing to focus: the pop-up itself");
  assert.equal(initialFocus({ danger: true, fields: [field], buttons: [btn] }), field, "a danger dialog with no safe button falls back to the field");
});

test("step tracker: done before, you are here, to do after", () => {
  assert.deepEqual(stepStates(4, 1), ["done", "now", "todo", "todo"], "current is counted from 0");
  assert.deepEqual(stepStates(3, 0), ["now", "todo", "todo"]);
  assert.equal(stepWord("done"), "Done");
  assert.equal(stepWord("now"), "You are here");
  assert.equal(stepWord("todo"), "To do");
});

test("typed confirm: empty, on its way, matches, or doesn't match", () => {
  assert.equal(typedState("", "RELEASE"), "empty");
  assert.equal(typedState("REL", "RELEASE"), "partial");
  assert.equal(typedState("RELEASE", "RELEASE"), "match");
  assert.equal(typedState(" RELEASE ", "RELEASE"), "match", "spaces around are ignored");
  assert.equal(typedState("RELESE", "RELEASE"), "wrong");
  assert.equal(typedState("release", "RELEASE"), "wrong", "exact by default");
  assert.equal(typedState("release", "RELEASE", { caseless: true }), "match");
  assert.equal(typedState("rel", "RELEASE", { caseless: true }), "partial");
  assert.equal(typedState("anything", ""), "match", "no word asked for: nothing to type");
});

test("the word is shown as letter tiles, a space as a gap", () => {
  assert.deepEqual(wordTiles("OFF"), ["O", "F", "F"]);
  assert.deepEqual(wordTiles("PURGE 12"), ["P", "U", "R", "G", "E", " ", "1", "2"]);
  assert.deepEqual(wordTiles(""), []);
});

test("layers: only the newest open pop-up is on top", () => {
  const layers = createLayers();
  const a = {}, b = {};
  layers.open(a);
  assert.equal(layers.isTop(a), true);
  layers.open(b);
  assert.equal(layers.isTop(a), false, "a guard over a panel takes the keyboard");
  assert.equal(layers.isTop(b), true);
  layers.close(b);
  assert.equal(layers.isTop(a), true, "closing the top layer gives it back");
  layers.close(b);
  assert.equal(layers.size(), 1, "closing twice is harmless");
});

test("unsaved input: any field that differs from where it started", () => {
  assert.equal(isDirty({ a: "", b: 1 }, { a: "", b: 1 }), false);
  assert.equal(isDirty({ a: "" }, { a: "x" }), true);
  assert.equal(isDirty({ a: "" }, { a: "  " }), false, "only spaces is not input");
  assert.equal(isDirty(null, { a: "x" }), true);
});

test("a fact's icon comes from its label, and anything unknown gets a quiet dot", async () => {
  const { factIcon } = await import("../src/ui/popupLogic.js");
  assert.equal(factIcon("Business"), "storefront");
  assert.equal(factIcon("Business live"), "storefront");
  assert.equal(factIcon("Status"), "flag");
  assert.equal(factIcon("Event status"), "flag");
  assert.equal(factIcon("Created"), "event");
  assert.equal(factIcon("Last call"), "event");
  assert.equal(factIcon("Phone number"), "call");
  assert.equal(factIcon("Error"), "error");
  assert.equal(factIcon("Price"), "payments");
  assert.equal(factIcon("Reason"), "chat");
  assert.equal(factIcon("Something new"), "radio_button_checked");
  assert.equal(factIcon(42), "radio_button_checked", "a label that isn't text still gets an icon");
});

test("initials for an avatar, from a name or an email address", async () => {
  const { initialsOf } = await import("../src/ui/popupLogic.js");
  assert.equal(initialsOf("Morgan Hale"), "MH");
  assert.equal(initialsOf("jordan.lee@example.com"), "JL");
  assert.equal(initialsOf("sam@example.com"), "S");
  assert.equal(initialsOf(""), "?");
});

test("status tones from the rest of the admin map to chip tones", async () => {
  const { tagTone } = await import("../src/ui/popupLogic.js");
  assert.equal(tagTone("red"), "d");
  assert.equal(tagTone("danger"), "d");
  assert.equal(tagTone("amb"), "w");
  assert.equal(tagTone("warning"), "w");
  assert.equal(tagTone("ok"), "on", "working and live: the coral live dot");
  assert.equal(tagTone("success"), "ok", "done: midnight");
  assert.equal(tagTone("grey"), "");
  assert.equal(tagTone("neutral"), "");
  assert.equal(tagTone(undefined), "");
});

test("Zella Voice never breaks across a line in a pop-up's text", async () => {
  const { keepBrand } = await import("../src/ui/popupLogic.js");
  assert.equal(keepBrand("Release (555) 555 0177 from Zella Voice"), "Release (555) 555 0177 from Zella Voice");
  assert.equal(keepBrand("Zella Voice and Zella Voice"), "Zella Voice and Zella Voice");
  const node = { type: "b" };
  assert.equal(keepBrand(node), node, "an element is left as it is");
});

test("a reason: required ones need their minimum, optional ones take any length (as GuardDialog did)", async () => {
  const { reasonShort } = await import("../src/ui/popupLogic.js");
  assert.equal(reasonShort("", { required: true, min: 3 }), true);
  assert.equal(reasonShort(" ab ", { required: true, min: 3 }), true);
  assert.equal(reasonShort("abc", { required: true, min: 3 }), false);
  assert.equal(reasonShort("", { required: false, min: 3 }), false, "optional and empty is fine");
  assert.equal(reasonShort("ab", { required: false, min: 3 }), false, "optional and short is fine too");
  assert.equal(reasonShort("123456789", { required: true, min: 10 }), true, "the Verification reject's 10 characters");
  assert.equal(reasonShort("anything", null), false, "no reason asked for");
  const { readFileSync } = await import("node:fs");
  assert.match(readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8"), /const short = reasonShort\(text, reason\);/);
});

test("the first focus never lands on Close when there is something else to focus", async () => {
  const { readFileSync } = await import("node:fs");
  assert.match(readFileSync(new URL("../src/ui/Popup.jsx", import.meta.url), "utf8"), /buttons: items\.filter\(\(el\) => !el\.classList\?\.contains\("zp-x"\)\)/);
});

test("a phone sheet drag belongs only to the nearest pop-up: a nested confirm's drag never closes the panel under it", async () => {
  const outer = { name: "outer" }; const inner = { name: "inner" };
  const at = (box) => ({ closest: (sel) => (sel === ".zp" ? box : null) });
  assert.equal(dragBelongs(at(outer), outer), true, "the panel's own header");
  assert.equal(dragBelongs(at(inner), inner), true, "the confirm's own header");
  assert.equal(dragBelongs(at(inner), outer), false, "the confirm's drag bubbling to the panel is ignored");
  assert.equal(dragBelongs(null, outer), false);
  const { readFileSync } = await import("node:fs");
  assert.match(readFileSync(new URL("../src/ui/Popup.jsx", import.meta.url), "utf8"), /if \(!dragBelongs\(e\.target, e\.currentTarget\)\) return;/);
});

test("a confirm with its own fields passes its dirty state: Escape and Close open the unsaved guard", async () => {
  const { readFileSync } = await import("node:fs");
  const confirm = readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8");
  assert.match(confirm, /dirty=\{Boolean\(dirty \|\| text\.trim\(\) \|\| typed\.trim\(\)\)\}/);
  const providers = readFileSync(new URL("../src/admin/aiphone/ProvidersView.jsx", import.meta.url), "utf8");
  assert.match(providers, /<GuardConfirm[^>]*dirty=\{isDirty\(START, f\)\}/, "Add a price: a typed price counts as unsaved input");
});

test("a guarded change says Nothing was changed only for a server refusal, and focuses the new code field", async () => {
  const { readFileSync } = await import("node:fs");
  const confirm = readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8");
  assert.match(confirm, /errorText=\{\(e\) => \(e\?\.handled \? e\.message : `\$\{friendlyError\(e\)\} \$\{failureNote\(e\)\}`\)\}/);
  assert.doesNotMatch(confirm, /\} Nothing was changed\.`/, "no fixed Nothing was changed after any failure");
  assert.match(confirm, /if \(askingCode && !busy\) codeRef\.current\?\.focus\(\);/);
  assert.match(confirm, /<input ref=\{codeRef\} value=\{code\}/);
});

// review 6176095590: the page's own fields inside a confirm wait while it saves (a price changed during the wait would
// be lost when the confirm closes), and come back when the request fails. Cancel or Go back closes the way Escape
// does, so a typed reason opens the unsaved guard first.
test("a confirm's own fields wait while saving, and its Cancel goes through the unsaved guard", async () => {
  const { readFileSync } = await import("node:fs");
  const confirm = readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8");
  assert.match(confirm, /\{children && <fieldset className="zp-fields" disabled=\{busy\}>\{children\}<\/fieldset>\}/);
  assert.match(confirm, /<CloseButton disabled=\{busy\}>\{cancelLabel\}<\/CloseButton>/);
  assert.doesNotMatch(confirm, /onClick=\{onClose\} disabled=\{busy\}>\{cancelLabel\}/, "Cancel never closes past the guard");
  const css = readFileSync(new URL("../src/ui/popup.css", import.meta.url), "utf8");
  assert.match(css, /\.zp-fields \{ display: grid; gap: 14px; \}/, "the fieldset keeps the form's spacing");
});

test("a reason has no length limit unless its preset sets one (the settings confirm had none before the pop-up)", async () => {
  const { reasonMax, reasonMaxUnits: reasonMaxUnits_ } = await import("../src/ui/popupLogic.js");
  const { readFileSync } = await import("node:fs");
  assert.equal(reasonMax({ label: "Reason", min: 3, rows: 2 }), undefined, "the settings confirm sets no maximum, so a 400 character reason reaches onConfirm whole");
  assert.equal(reasonMax({ min: 3, max: 300 }), 300, "an explicit maximum is kept");
  assert.equal(reasonMax({ min: 1, max: 500 }), 500);
  assert.equal(reasonMax(null), undefined);
  const confirm = readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(confirm, /maxLength=\{reason\.max \?\? 300\}/, "no hidden 300 character default in the box itself");
  assert.equal((confirm.match(/maxLength=\{reasonMaxUnits\(reason\)\} onChange=\{\(e\) => setText\(clampReason\(e\.target\.value, reason\)\)\}/g) ?? []).length, 2, "the one line and the multi line box both use the preset's maximum (in characters)");
  assert.equal(reasonMaxUnits_({ label: "Reason", min: 3, rows: 2 }), undefined, "no maximum: no cap in the box either");
  const kit = readFileSync(new URL("../src/settings/SettingsKit.jsx", import.meta.url), "utf8");
  assert.match(kit, /reason=\{reason \? \{ label: "Reason", hint: "Kept in the audit log\.", min: 3, rows: 2 \} : null\}/, "the settings confirm still sets no maximum");
});

// CodeAnt nitpick on #602: a reason's length is counted in characters (Unicode code points), as the validator and the
// database count it (length(), REASON_LENGTH), never in UTF-16 units as HTML maxlength does: 300 emoji are 300 characters
test("a reason's limits count characters (code points), not UTF-16 units", async () => {
  const { clampReason, reasonShort, reasonMaxUnits } = await import("../src/ui/popupLogic.js");
  const { readFileSync } = await import("node:fs");
  const r = { min: 10, max: 300 };
  const e300 = "😀".repeat(300);
  assert.equal(clampReason(e300, r), e300, "300 emoji (600 UTF-16 units) are kept whole");
  assert.equal([...clampReason(e300 + "😀", r)].length, 300, "the 301st character is cut");
  assert.equal(clampReason("abc", { min: 3 }), "abc", "no max: unchanged");
  assert.equal(reasonShort("😀".repeat(9), { required: true, min: 10 }), true);
  assert.equal(reasonShort("😀".repeat(10), { required: true, min: 10 }), false, "10 emoji are 10 characters");
  assert.equal(reasonMaxUnits(r), 600, "the browser's own cap never cuts below 300 characters");
  const popup = readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(popup, /maxLength=\{reasonMax\(reason\)\}/);
  assert.match(popup, /onChange=\{\(e\) => setText\(clampReason\(e\.target\.value, reason\)\)\}/);
});
