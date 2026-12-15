import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// CodeAnt design nitpick on #832 (ProviderOrders.jsx:146): a checkbox inside .owner-field took the text field rules
// (width 100%, at least 38 to 42px tall, padding and border), so it drew as a large box. The shared components.css keeps
// a checkbox or radio there at its own size, more specific than every .owner-field input rule, so file order can't undo it.
const css = readFileSync(new URL("../src/styles/components.css", import.meta.url), "utf8");

test("a checkbox or radio inside an owner field keeps its own size", () => {
  const rule = /\.owner-field input:is\(\[type="checkbox"\], \[type="radio"\]\) \{([^}]*)\}/.exec(css);
  assert.ok(rule, "the rule is in components.css");
  for (const d of ["width: auto", "min-height: 0", "padding: 0", "margin: 0"]) assert.match(rule[1], new RegExp(d));
});

test("the owner field checkboxes on the Numbers and receptionist screens use it", () => {
  for (const f of ["../src/admin/ProviderOrders.jsx", "../src/admin/aiphone/ReceptionistsView.jsx"]) {
    const src = readFileSync(new URL(f, import.meta.url), "utf8");
    assert.match(src, /<label className="owner-field"><span><input type="checkbox"/);
  }
});
