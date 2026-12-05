// Design review (owner rule 14, UX-13): the "Manage after setup" styles say "tokens only"; spacing, line height and
// the focus ring come from tokens/tokens.css, never raw values.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const css = readFileSync(new URL("../src/business/businessDetail.css", import.meta.url), "utf8");
const block = css.slice(css.indexOf("/* Manage after setup"));

test("the Manage after setup block has no raw spacing, line height or shadow", () => {
  const decls = [...block.replace(/\/\*[\s\S]*?\*\//g, "").matchAll(/(?<![\w-])(gap|padding(?:-[a-z]+)?|margin(?:-[a-z]+)?|line-height|box-shadow)\s*:\s*([^;}]+)/g)];
  const raw = decls.filter(([, p, v]) => {
    const rest = v.replace(/var\([^)]*\)/g, "").replace(/calc\(|\)/g, "");
    return p === "line-height" ? /\d/.test(rest) : /(?<![\w.-])[1-9]\d*(\.\d+)?px/.test(rest);
  }).map(([m]) => m.trim());
  assert.deepEqual(raw, []);
});

// Design review (UX-19): "Move a number from another business" measured 20 px tall; it is a 44 px target
test("the move a number link is a 44 px target", () => {
  assert.match(block, /\.bd-move \.ao-link \{[^}]*min-height: 44px;/);
});
