// The admin routing dialog (GuardConfirm, as "Edit transfers" uses it), rendered in headless Chrome and submitted as a
// person would, with the server's answer stubbed (tests/render): a failure shows exactly one statement of what happened,
// never "Nothing was changed" (or "Nothing was saved") and "couldn't confirm" together. A refusal with one of the
// server's own codes says "Nothing was changed." once, whatever status came with it (CodeAnt nitpicks on #681, UX-10).
import { test } from "node:test";
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { chrome, renderInChrome } from "./render/renderInChrome.mjs";

const OUTCOME = /Nothing was (?:saved|changed)|couldn't confirm/gi;
test("the routing dialog's failure alert states one outcome, and a known refusal says Nothing was changed", { skip: chrome ? false : "no Chrome installed" }, async () => {
  const shown = await renderInChrome(fileURLToPath(new URL("./render/guardRefusal.entry.jsx", import.meta.url)));
  assert.equal(shown.crash, undefined, shown.crash);
  for (const [name, text] of Object.entries(shown)) {
    if (name === "raw text, 500") continue;   // its own words are unverified text, checked below
    assert.equal((text.match(OUTCOME) ?? []).length, 1, `${name}: one outcome, got: ${text}`);
  }
  for (const name of ["known code, 400", "known code, no status", "known code, 500"]) {
    assert.match(shown[name], /Nothing was changed\.$/, `${name}: ${shown[name]}`);
  }
  assert.match(shown["lost answer"], /couldn't confirm whether it was saved/);
  // the skip is only for the server's own words (NOT_RETRYABLE's detail), never for arbitrary raw text
  assert.match(shown["raw text, 500"], /^.*Upstream said: Nothing was saved, probably\. We couldn't confirm whether it was saved\./);
  assert.match(shown["words with their own outcome, 500"], /Nothing was saved: this run already finished\.$/);
});
