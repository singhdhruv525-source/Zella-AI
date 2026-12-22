// CodeAnt on #935 at 9c4e0e428 (threads 5006111172, 5006112940, 5006253054): one signup, the Signups list and the
// Businesses list. A failed Refresh of a signup already on screen is said (with Try again), so stale data never looks
// current; the Approved tab's rows can be opened from the keyboard; an approved self signup that is cancelling still
// shows "Cancels ...". Pure and source checks: nothing calls a server.
//   cd web && node --test tests/signupsThreads935.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { staleProblem } from "../src/admin/signups/signupsList.js";
import { stageCell } from "../src/businessList.js";

const PAGE = readFileSync(new URL("../src/admin/signups/SignupPage.jsx", import.meta.url), "utf8");
const LIST = readFileSync(new URL("../src/admin/signups/SignupsPage.jsx", import.meta.url), "utf8");

test("5006111172: a failed Refresh of a loaded signup is a problem to show; a first load or a clean refresh is not", () => {
  const err = Object.assign(new Error("x"), { code: "SERVER" });
  assert.equal(staleProblem({ draft: { id: 1 }, draftError: null, review: null, reviewError: null }), null);
  assert.match(staleProblem({ draft: { id: 1 }, draftError: err, review: null, reviewError: null }), /couldn't refresh/i);
  assert.match(staleProblem({ draft: null, draftError: null, review: { id: 1 }, reviewError: err }), /couldn't refresh/i);
  // nothing on screen yet: the page's own error view says it, not this
  assert.equal(staleProblem({ draft: null, draftError: err, review: null, reviewError: null }), null);
  assert.match(PAGE, /const stale = staleProblem\(\{ draft, draftError, review, reviewError \}\);/);
  assert.match(PAGE, /\{stale \? \(\s*<Alert variant="destructive" role="alert">/);
  assert.match(PAGE, /onClick=\{load\}>Try again<\/Button>/);
});

test("5006112940: the Approved tab's rows have a keyboard control that opens the signup", () => {
  const approved = LIST.slice(LIST.indexOf("if (approvedTab) {"), LIST.indexOf("return (", LIST.indexOf("if (approvedTab) {") + 200) + 2000);
  assert.match(approved, /aria-label=\{`Open the signup of \$\{r\.business_name \|\| "this business"\}`\} onClick=\{\(\) => open\(r\)\}/);
  assert.match(LIST, /<TableHead>Now in Businesses<\/TableHead><TableHead className="tw:w-14"><span className="tw:sr-only">Open<\/span><\/TableHead>/);
});

test("5006253054: an approved self signup that is cancelling still shows Cancels with its date", () => {
  const b = { status: "draft", onboarding_status: "draft", cameFrom: "self_signup", cancel_at: "2027-01-15T17:00:00Z", subscription_cancel_at: "2027-01-15T17:00:00Z" };
  const cell = stageCell({ ...b, cancelling: true });
  assert.equal(cell.label, "Setting up");
  assert.match(cell.note, /^Cancels /);
  assert.equal(stageCell({ status: "draft", onboarding_status: "draft", cameFrom: "self_signup" }).note, "");
});
