// A success, info, warning or danger pill keeps its color: no general .op-pill block may come after the colored ones and
// reset them to grey (the Offers and Plans review found every Active and Paid pill grey on every admin page).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const css = readFileSync(new URL("../src/styles/components.css", import.meta.url), "utf8");

test("every colored op-pill rule comes after the last general op-pill rule", () => {
  const lastGeneral = css.lastIndexOf("\n.op-pill,\n");
  assert.ok(lastGeneral > 0);
  for (const tone of ["success", "info", "warning", "danger"]) {
    const re = new RegExp(`\\.op-pill-${tone}[^{]*\\{[^}]*background: var\\(--zella-${tone}-bg\\)`, "g");
    const hits = [...css.matchAll(re)].map((m) => m.index);
    assert.ok(hits.length, tone);
    assert.ok(Math.max(...hits) > lastGeneral, `${tone} is overridden by the later .op-pill block`);
  }
});
