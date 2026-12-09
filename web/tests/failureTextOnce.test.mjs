// CodeAnt on #681 (fourth round): every failure message states one outcome. The admin pages that add the
// "couldn't confirm" note to an edge function's words themselves (cancel an access request, ask for role changes,
// cancel an AI change request) use failureText, the same one-outcome rule as GuardConfirm's guardErrorText: words the
// edge function answered (it gave a status) that already say nothing was changed get nothing added.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { failureText } from "../src/copy/secondPerson.js";
import { cancelFailWords } from "../src/admin/aiPhone.js";

const OUTCOME = /Nothing was (?:saved|changed|asked)|nothing was changed|couldn't confirm/gi;
const once = (t) => (t.match(OUTCOME) ?? []).length === 1;

test("the edge's own words that say nothing changed (a 503 'needs an update') get no second outcome", () => {
  const e = Object.assign(new Error("Admin access changes need a database update that isn't applied yet. Nothing was changed."), { status: 503 });
  assert.equal(failureText(e), e.message);
  assert.ok(once(cancelFailWords(e)), cancelFailWords(e));
});
test("a refusal without its own outcome says Nothing was changed; a lost answer says it couldn't confirm", () => {
  assert.equal(failureText(Object.assign(new Error("Only an owner can do that."), { status: 403 })), "Only an owner can do that. Nothing was changed.");
  assert.match(failureText(new Error("Failed to fetch")), /^Failed to fetch\. We couldn't confirm whether it was saved/);
  // raw text with no answer from the edge proves nothing, whatever it says: the note stays
  assert.match(failureText(new Error("Nothing was changed, probably")), /couldn't confirm/);
});
test("the three admin paths use failureText, never words plus failureNote by hand", () => {
  for (const f of ["../src/admin/AccessRequests.jsx", "../src/settings/AdminPanels.jsx", "../src/admin/aiPhone.js"]) {
    const src = readFileSync(new URL(f, import.meta.url), "utf8");
    assert.doesNotMatch(src, /\$\{e(?:\?)?\.message[^}]*\} \$\{failureNote\(e\)\}/, f);
    assert.match(src, /failureText\(e/, f);
  }
});
