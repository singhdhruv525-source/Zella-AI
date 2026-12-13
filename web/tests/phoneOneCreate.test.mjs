import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

// UX-7: one primary action. On a phone the bottom bar already holds Create business, so the page's own copy hides.
test("the page's Create business hides on a phone when the bottom bar holds it", () => {
  assert.match(src("styles/phone-nav.css"), /html\.pn-phone\.pn-has-action \[data-pn-page-action\]\s*\{\s*display:\s*none/);
  assert.match(src("OwnerOverview.jsx"), /<Button[^>]*data-pn-page-action[^>]*>\s*<Icon name="add" size="sm" \/>\s*Create business/);
  // Businesses puts it in the shared page header, marked for the phone bar
  assert.match(src("BusinessesPage.jsx"), /phoneBar: true/);
  assert.match(src("components/zv/PageHeader.jsx"), /data-pn-page-action=\{action\.phoneBar \? "" : undefined\}/);
});

// CodeAnt on #803: an empty list also offers "Create your first business"; on a phone the bottom bar already holds it
test("every Create business button on these pages is marked for the phone bar, the empty state's too", () => {
  for (const f of ["BusinessesPage.jsx", "OwnerOverview.jsx"]) {
    const p = src(f);
    const buttons = p.match(/<Button[^>]*>\s*<Icon name="add" size="sm" \/>\s*Create (?:your first )?business/g) ?? [];
    assert.ok(buttons.length > 0, f);
    for (const b of buttons) assert.match(b, /data-pn-page-action/, `${f}: ${b}`);
  }
});

// CodeAnt on #803: on a computer the header's Create business is already the one primary action (UX-7), so the empty
// state's "Create your first business" is an outline button
test("the empty state's Create button is outline, so each page keeps one primary action", () => {
  for (const f of ["BusinessesPage.jsx", "OwnerOverview.jsx"]) {
    const buttons = src(f).match(/<Button[^>]*>\s*<Icon name="add" size="sm" \/>\s*Create your first business/g) ?? [];
    assert.ok(buttons.length > 0, f);
    for (const b of buttons) assert.match(b, /variant="outline"/, `${f}: ${b}`);
  }
});
