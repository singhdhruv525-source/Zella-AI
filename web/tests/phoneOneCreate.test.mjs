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
