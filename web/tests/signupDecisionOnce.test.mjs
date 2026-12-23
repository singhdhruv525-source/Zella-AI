// The owner (21 Dec 2026, "finish this"): Approve, Ask for changes and Decline appear once, in the signup page's header.
// The Overview card shows the decision's state read only; the three checks and the AI model are chosen in the dialog
// that the header's Approve opens (D-348 layout).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const review = readFileSync(new URL("../src/admin/signups/SignupReview.jsx", import.meta.url), "utf8");
const page = readFileSync(new URL("../src/admin/signups/SignupPage.jsx", import.meta.url), "utf8");
const body = (name) => {
  const start = review.indexOf(`export function ${name}(`);
  assert.ok(start >= 0, `${name} exists`);
  const next = review.indexOf("\nexport function ", start + 1);
  return review.slice(start, next < 0 ? undefined : next);
};

test("the Overview side card has no decision buttons and no inputs", () => {
  const side = body("ReviewSide");
  assert.doesNotMatch(side, /openPanel\(/);
  assert.doesNotMatch(side, /<Button/);
  assert.doesNotMatch(side, /<Checkbox/);
  assert.doesNotMatch(side, /<Select/);
});

test("the header's Approve always opens the approve dialog", () => {
  const b = body("DecisionButtons");
  assert.doesNotMatch(b, /onShowCard/);
  assert.match(b, /openPanel\("approve"\)/);
  assert.doesNotMatch(page, /onShowCard/);
});

test("the approve dialog holds the three checks, the AI model and the code, and stays off until they are done", () => {
  const p = body("DecisionPanels");
  const dialog = p.slice(p.indexOf('<Dialog open={panel === "approve"}'), p.indexOf("</Dialog>"));
  assert.match(dialog, /APPROVE_CHECKS\.map/);
  assert.match(dialog, /<FieldLabel htmlFor="ai-model">AI model for this business<\/FieldLabel>/);
  assert.match(dialog, /<CodeField id="approve-code"/);
  assert.match(dialog, /disabled=\{busy \|\| Boolean\(approveBlock\) \|\| !validCode\(code\)\}/);
});
