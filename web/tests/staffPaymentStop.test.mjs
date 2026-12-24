// A payment stop that begins while a panel of the Staff page is open (review of #1011): it can't save any more, and says why. Only taking access away still works (D-132). The panels are the real ones, in headless
// Chrome (tests/render). The database refuses the same changes: tests/staff_page/run.sh.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { chrome, renderInChrome } from "./render/renderInChrome.mjs";

test("an open panel stops saving the moment the payment stop begins", { skip: chrome ? false : "no Chrome installed" }, async () => {
  const shown = await renderInChrome(fileURLToPath(new URL("./render/staffPaymentStop.entry.jsx", import.meta.url)));
  assert.equal(shown.crash, undefined, shown.crash);
  assert.equal(Object.keys(shown).length, 9);
  const { "remove access": gone, ...rest } = shown;
  assert.deepEqual([gone.before, gone.after, gone.sent, gone.says], [false, false, ["zella_offboard_member"], ""], "taking somebody's access away stays possible (D-132)");
  for (const [name, x] of Object.entries(rest)) assert.deepEqual([x.before, x.after, x.sent, x.says], [false, true, [], "Changes are paused until the plan payment is made."], `${name}: ${JSON.stringify(x)}`);
});

test("every button that sends a form or confirms a change is the one that knows the stop", () => {
  for (const f of ["Panels", "OnCall", "TimeOff"]) {
    const code = readFileSync(new URL(`../src/staff/${f}.jsx`, import.meta.url), "utf8");
    assert.doesNotMatch(code, /<Button [^>]*(type="submit"|variant="destructive"|onClick=\{(save|remove)\})/, f);
  }
});
