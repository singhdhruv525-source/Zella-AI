// The Missing documents tab (web/src/MissingDocuments.jsx): one Request documents at a time.
//   cd web && node --test tests/missingDocuments.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("CodeAnt on #807: while one request is sent, every Request documents button is off (one at a time, as ask allows)", () => {
  const md = readFileSync(new URL("../src/MissingDocuments.jsx", import.meta.url), "utf8");
  assert.match(md, /<Button type="button" variant="outline" size="sm" disabled=\{Boolean\(busy\)\} onClick=\{\(\) => ask\(b\)\}/);
});
