// Create a business, Add ons (owner, 16 Dec 2026: "build it a", mock-up create-addons-kit layout A): built from the
// shadcn UI Kit's checkout and shopping cart blocks, the total beside the list (a bar at the bottom on a phone), numbers
// shown the US way. What it loads and saves is unchanged (addonsStep.test.mjs).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const step = src("wizard/AddonsStep.jsx");
const render = step.slice(step.indexOf("export default function AddonsStep"));

test("layout A: each group a kit Card of Item rows, with the total beside it", () => {
  for (const c of ['from "@/components/ui/card"', 'from "@/components/ui/item"', 'from "@/components/ui/button"', 'from "@/components/ui/alert"', 'from "@/components/ui/separator"'])
    assert.ok(step.includes(c), c);
  assert.match(render, /tw:lg:grid-cols-\[minmax\(0,1fr\)_320px\]/);
  assert.match(render, /<QuotePanel quote=\{shown\}/);
  assert.match(step, /<Card id="addons-total" className="tw:lg:sticky tw:lg:top-4" aria-label="Live total">/);
  assert.match(step, /Nothing is charged: payments are off\./);
});

test("the step's own screen uses no old page styles (the business page's Stepper keeps its own)", () => {
  assert.doesNotMatch(render, /className="po-|owner-primary-button|owner-secondary-button/);
  assert.doesNotMatch(step.slice(step.indexOf("export function QuotePanel")), /className="po-/);
  assert.doesNotMatch(src("wizard/NumberPicker.jsx"), /className="po-|owner-secondary-button/);
});

test("on a phone the monthly total stays in a bar at the bottom", () => {
  assert.match(render, /tw:sticky tw:bottom-\[var\(--ao-bar-bottom,0px\)\][^"]*tw:lg:hidden/);
  assert.match(render, /<a href="#addons-total">See the total<\/a>/);
});

test("quantity buttons are 44px and say what they do; numbers are shown the US way", () => {
  assert.match(step, /className="tw:size-11" aria-label=\{`One fewer \$\{name\}`\}/);
  assert.match(step, /className="tw:size-11" aria-label=\{`One more \$\{name\}`\}/);
  assert.match(src("wizard/NumberPicker.jsx"), /phoneShown\(n\.e164\)/);
});

test("a row that can't be added says why once, in its badge (no grey copy of the same words)", () => {
  assert.match(render, /\{\(i\.pickable \|\| i\.note\) && <ItemDescription/);
  assert.doesNotMatch(render, /: i\.note \|\| i\.state\}/);
});

// CodeAnt on #855: Try again on a failed draft total asks again for the draft on screen; it never reloads the saved add
// ons, which would reset the choices and clear the unsaved changes guard
test("a failed draft total's Try again re-asks for the draft, keeping the choices", () => {
  assert.match(step, /onRetry=\{dirty \? retryDraft : load\}/);
  assert.match(step, /const retryDraft = \(\) => setRetry\(\(n\) => n \+ 1\);/);
  assert.match(step, /\}, \[listKey, saved, dirty, businessId, catalog, retry\]\);/);
});

// CodeAnt on #855 (AddonsStep.jsx:209): each group's title and the summary's are real h3 headings inside the kit's
// CardTitle (a div), as the other kit steps do, so a screen reader can move by heading
test("the add on groups and the summary have h3 headings", () => {
  const s = readFileSync(new URL("../src/wizard/AddonsStep.jsx", import.meta.url), "utf8");
  assert.match(s, /<CardTitle><h3 className="tw:m-0 tw:text-base tw:font-semibold">\{g\.title\}<\/h3><\/CardTitle>/);
  assert.match(s, /<CardTitle><h3 className="tw:m-0 tw:text-base tw:font-semibold">Each month<\/h3><\/CardTitle>/);
  assert.doesNotMatch(s, /<CardTitle>\{g\.title\}<\/CardTitle>/);
});

// CodeAnt on #855 (AddonsStep.jsx:246): on a phone the monthly total bar rests above the phone's fixed tab bar, as the
// plan step's total bar does (plan/planStep.css), never under it; with the keyboard open it goes back to the bottom
test("the phone total bar sits above the phone's tab bar", () => {
  assert.match(step, /tw:sticky tw:bottom-\[var\(--ao-bar-bottom,0px\)\]/);
  assert.doesNotMatch(step, /tw:sticky tw:bottom-0/);
  const css = src("CreateBusinessWizard.css");
  assert.match(css, /\.wiz-builder \{ --ao-bar-bottom: 0px; \}/);
  assert.match(css, /html\.pn-phone:not\(\.pn-kb\) \.wiz-builder \{ --ao-bar-bottom: calc\(var\(--pn-bar-h\) \+ var\(--pn-safe\) \+ var\(--pn-strip-h\)\); \}/);
});

// CodeAnt on #855 (KitAddonsStep.jsx:87): the mock-up's total charges only what the chosen plan sells, up to its limit:
// an add on the plan includes or doesn't offer is never added to the month, also after switching plan
test("the mock-up's total leaves out what the plan includes or doesn't offer", () => {
  const kit = src("dev/KitAddonsStep.jsx");
  assert.match(kit, /const charged = \(items, plan, sel\) => items\.flatMap\(\(\[c, n, cents, per\]\) => \{/);
  assert.match(kit, /if \(rule === "inc" \|\| rule === "na"\) return \[\];/);
  assert.match(kit, /const monthly = charged\(\[\.\.\.SERVICES, \.\.\.AUTOMATION\], plan, sel\);/);
  assert.match(kit, /const once = charged\(PACKS, plan, sel\);/);
});
