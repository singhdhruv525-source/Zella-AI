// The Missing documents tab (web/src/MissingDocuments.jsx): one Request documents at a time.
//   cd web && node --test tests/missingDocuments.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("CodeAnt on #807: while one request is sent, every Request documents button is off (one at a time, as ask allows)", () => {
  const md = readFileSync(new URL("../src/MissingDocuments.jsx", import.meta.url), "utf8");
  assert.match(md, /<Button type="button" variant="outline" size="sm" disabled=\{Boolean\(busy\)\} onClick=\{\(\) => ask\(b\)\}/);
});

test("CodeAnt on #807: the rejection reason stays on a phone row, where the status column is hidden", () => {
  const kit = readFileSync(new URL("../src/admin/VerificationKit.jsx", import.meta.url), "utf8");
  assert.match(kit, /\{showNote && d\.status === "rejected" && d\.review_note && <div className="tw:mt-1 tw:text-sm tw:text-muted-foreground tw:\[overflow-wrap:anywhere\] tw:sm:hidden">\{d\.review_note\}<\/div>\}/);
});

test("CodeAnt on #807: .vq-stat cards are plain figures now (Security and abuse), so no pointer or hover that looks clickable", () => {
  const css = readFileSync(new URL("../src/OwnerPages.css", import.meta.url), "utf8");
  const rule = css.match(/\n\.vq-stat \{[^}]*\}/)[0];
  assert.doesNotMatch(rule, /cursor: pointer/);
  assert.doesNotMatch(css, /\.vq-stat:hover/);
});
