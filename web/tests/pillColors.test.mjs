// A success, info, warning or danger pill keeps its color: no general .op-pill block may come after the colored ones and
// reset them to grey (the Offers and Plans review found every Active and Paid pill grey on every admin page).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// line endings normalized, so a CRLF checkout reads the same
const css = readFileSync(new URL("../src/styles/components.css", import.meta.url), "utf8").replace(/\r\n?/g, "\n");

test("every colored op-pill rule comes after the last general op-pill rule", () => {
  // the last general rule: a selector list starting with .op-pill on its own line (spacing around the comma may vary)
  const general = [...css.matchAll(/(^|\n)\s*\.op-pill\s*,\s*\n/g)].map((m) => m.index);
  const lastGeneral = general.length ? Math.max(...general) : -1;
  assert.ok(lastGeneral > 0, "no general `.op-pill,` selector list found in components.css: was the rule renamed or reformatted?");
  for (const tone of ["success", "info", "warning", "danger"]) {
    const re = new RegExp(`\\.op-pill-${tone}[^{]*\\{[^}]*background: var\\(--zella-${tone}-bg\\)`, "g");
    const hits = [...css.matchAll(re)].map((m) => m.index);
    assert.ok(hits.length, tone);
    assert.ok(Math.max(...hits) > lastGeneral, `${tone} is overridden by the later .op-pill block`);
  }
});
