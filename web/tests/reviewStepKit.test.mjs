// Create a business, Review (owner, 16 Dec 2026: "a", layout A of mock-up create-review-kit): the checklist grouped as
// the rail, the Finish card with the database's list of what blocks finishing, and Finish in that card.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { finishItems, reviewGroups, shownStep } from "../src/wizard/reviewFinish.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("the database's list decides once it answers; this screen adds only what it alone knows", () => {
  const local = [{ text: "Add the owner's email.", step: "owner" }, { text: "Save or discard the changes on this step.", step: null }];
  const server = { available: true, ready: false, problems: [{ code: "PLAN_NOT_SAVED", step: "plan", text: "Save the plan." }] };
  assert.deepEqual(finishItems(server, local), [{ text: "Save the plan.", step: "plan" }, { text: "Save or discard the changes on this step.", step: null }]);
  assert.deepEqual(finishItems({ available: true, ready: true, problems: [] }, local), [{ text: "Save or discard the changes on this step.", step: null }]);
  // not installed or still checking: this screen's own list, as before
  assert.deepEqual(finishItems({ available: false }, local), local);
  assert.deepEqual(finishItems("loading", local), local);
});

// CodeAnt on #856: the server refuses Finish (503) while its check can't be read, so a failed check blocks Finish here
// too, even with nothing else left, instead of an enabled button that can only fail
test("a check that couldn't be read blocks Finish, with this screen's own list kept", () => {
  const local = [{ text: "Add the owner's email.", step: "owner" }];
  assert.deepEqual(finishItems(new Error("x"), local), [...local, { text: "What's left couldn't be checked. Choose Try again.", step: null }]);
  assert.deepEqual(finishItems(new Error("x"), []), [{ text: "What's left couldn't be checked. Choose Try again.", step: null }]);
});

// CodeAnt on #856 (reviewFinish.js:16): only "not installed" (available false) lets this screen's own list decide. An
// answer of any other shape is one the server's finish would refuse with 503 (readFinishCheck throws), so it blocks too.
test("an answer that is neither the list nor not installed blocks Finish, as the server's finish would", () => {
  const failed = { text: "What's left couldn't be checked. Choose Try again.", step: null };
  for (const odd of [null, undefined, {}, { available: true }, { available: true, ready: true }, { available: true, ready: false, problems: "x" }, { available: "no" }, 42]) {
    assert.deepEqual(finishItems(odd, []), [failed], JSON.stringify(odd));
  }
  assert.deepEqual(finishItems({ available: false }, []), []);
  assert.deepEqual(finishItems("loading", []), []);
});

test("the checklist is grouped as the rail groups the steps, empty groups left out", () => {
  const rows = [{ key: "business", title: "A" }, { key: "plan", title: "B" }, { key: "operations", title: "C" }, { key: "review", title: "D" }];
  assert.deepEqual(reviewGroups(rows).map((g) => [g.name, g.rows.map((r) => r.title)]), [["Business", ["A", "B"]], ["AI receptionist", ["C"]], ["Before calls", ["D"]]]);
});

test("built from the kit: checklist card, a Finish card beside it with the server's list and Finish", () => {
  const s = src("wizard/ReviewStep.jsx");
  for (const c of ['from "@/components/ui/card"', 'from "@/components/ui/item"', 'from "@/components/ui/button"', 'from "@/components/ui/alert"']) assert.ok(s.includes(c), c);
  assert.match(s, /tw:lg:grid-cols-\[minmax\(0,1fr\)_340px\]/);
  assert.match(s, /callOwnerFunction\("setup_finish_check", \{ businessId \}\)/);
  assert.match(s, /<Card className="tw:lg:sticky tw:lg:top-4">/);
  assert.doesNotMatch(s, /className="wiz-|owner-form-error|owner-secondary-button/);
  // an Open button names the step it opens
  assert.match(s, /Open \{railLabel\(WIZARD_STEPS\.find\(\(w\) => w\.key === b\.step\)\)\}/);
});

test("not yet is grey, red only for something that failed; each Open button sits under its line", async () => {
  const { ROW_TONE } = await import("../src/wizard/reviewFinish.js");
  assert.deepEqual(ROW_TONE, { done: "success", failed: "danger", notyet: "neutral", optional: "neutral" });
  assert.match(src("wizard/ReviewStep.jsx"), /<li key=\{b\.text\} className="tw:flex tw:flex-col tw:items-start tw:gap-2 tw:text-sm">/);
});

// CodeAnt on #856: the wizard moves by a step's place among the steps it shows (Texting registration and Locations come
// and go), so Review's Open and Edit buttons find their step there, never by its place in the full list
test("Open and Edit go to the step's place among the steps shown, or show no button when it isn't shown", () => {
  const steps = [{ key: "business" }, { key: "owner" }, { key: "integrations" }, { key: "connections" }, { key: "review" }];
  assert.equal(shownStep(steps, "connections"), 3);
  assert.equal(shownStep(steps, "texting"), null);
  assert.equal(shownStep(steps, undefined), null);
  const review = readFileSync(new URL("../src/wizard/ReviewStep.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(review, /goTo\(STEP\[/);
  assert.match(review, /onClick=\{\(\) => goTo\(shownStep\(steps, row\.key\)\)\}/);
  assert.match(review, /shownStep\(steps, b\.step\) !== null && <Button/);
  const wizard = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(wizard, /<ReviewStep [^>]*steps=\{STEPS\}/);
});

// CodeAnt on #856 (ReviewStep.jsx:142): Finish waits while the database's list is still being read, so it can't be
// pressed before anything that blocks it is known
test("Finish is off while the finish check is loading", () => {
  const s = readFileSync(new URL("../src/wizard/ReviewStep.jsx", import.meta.url), "utf8");
  assert.match(s, /const checking = check === "loading";/);
  assert.match(s, /disabled=\{finishing \|\| blocked \|\| checking\}/);
  assert.match(s, /\{checking \? "Checking what's left…" : finishing \? "Finishing…" : finishLabel\}/);
});
