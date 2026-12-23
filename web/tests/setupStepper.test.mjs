// Create a business: the steps across the top (owner-approved mock-up, 14 Dec 2026), the kit's Stepper with one item
// per setup group and the open group's own steps under it. Each group's state comes from the server's step states
// (railGroups), never from which step is on screen alone.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { groupView, groupNote } from "../src/wizard/setupStepper.js";

const item = (key, state, current = false, extra = {}) => ({ key, index: 0, label: key, state, current, word: "", ariaLabel: key, disabled: false, ...extra });

test("a group is current when its step is open, needs you when a step failed, done when every step is done or optional", () => {
  assert.equal(groupView({ name: "Before calls", items: [item("plan", "todo", true), item("review", "todo")] }).state, "current");
  assert.equal(groupView({ name: "Owner", items: [item("owner", "failed")] }).state, "attention");
  assert.equal(groupView({ name: "AI receptionist", items: [item("receptionist", "done"), item("team", "optional")] }).state, "done");
  assert.equal(groupView({ name: "Phone number", items: [item("integrations", "optional")] }).state, "todo", "nothing saved is never done");
  assert.equal(groupView({ name: "Business", items: [item("business", "todo")] }).state, "todo");
  // the open group that also has a failed step: where the admin is wins, the note still says it needs them
  const open = groupView({ name: "Owner", items: [item("owner", "failed", true)] });
  assert.equal(open.state, "current");
  assert.equal(groupNote(open), "Needs you");
});

test("each group says what is done in words, never only a color", () => {
  assert.equal(groupNote(groupView({ name: "Business", items: [item("business", "done")] })), "Done");
  assert.equal(groupNote(groupView({ name: "Business", items: [item("business", "todo")] })), "1 step");   // the approved mock-up (owner, 14 Dec 2026)
  assert.equal(groupNote(groupView({ name: "AI", items: [item("a", "done"), item("b", "todo"), item("c", "optional")] })), "1 of 3 done");
  assert.equal(groupNote(groupView({ name: "Owner", items: [item("owner", "failed")] })), "Needs you");
  // done with only optional steps left: the tick and the words agree
  assert.equal(groupNote(groupView({ name: "Before calls", items: [item("a", "done"), item("b", "optional"), item("c", "done")] })), "Done");
});

test("a group opens its first step to do, and a locked group can't be opened", () => {
  // an optional step counts as settled, so the first step to do opens before it (CodeAnt on #837; it was "the first not done")
  const g = groupView({ name: "Before calls", items: [item("automations", "done"), item("crm", "optional"), item("plan", "todo")] });
  assert.equal(g.target.key, "plan", "the first step to do");
  assert.equal(groupView({ name: "B", items: [item("a", "done"), item("b", "optional")] }).target.key, "b", "nothing to do: the first optional step");
  assert.equal(groupView({ name: "B", items: [item("a", "done"), item("b", "done")] }).target.key, "a", "all done: the first step");
  assert.equal(groupView({ name: "Owner", items: [item("owner", "todo", false, { disabled: true })] }).locked, true);
});

test("the setup screen draws the stepper with a nav named Setup steps, buttons with the server's words, and no dots without names", () => {
  const src = readFileSync(new URL("../src/wizard/SetupStepper.jsx", import.meta.url), "utf8");
  assert.match(src, /aria-label="Setup steps"/);
  assert.match(src, /aria-current=\{[^}]*"step"/);
  assert.match(src, /aria-label=\{s\.ariaLabel\}/, "each step button says its state");
  assert.match(src, /groupNote\(g\)/);
  const wiz = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(wiz, /<SetupStepper groups=\{groups\} disabled=\{saving\} onPick=\{\(it\) => request\(it\.index\)\} \/>/);
});

test("Setup steps: on a narrow screen each step stays in its column, so a long name never overlaps the next one (CodeAnt on #819)", () => {
  const s = readFileSync(new URL("../src/wizard/SetupStepper.jsx", import.meta.url), "utf8");
  // the button fills its column and no wider; a word longer than the column wraps inside it
  assert.match(s, /className="tw:relative tw:flex tw:w-full tw:min-w-0 tw:min-h-11 tw:flex-col/);
  assert.match(s, /tw:text-sm tw:leading-tight tw:\[overflow-wrap:anywhere\] tw:hyphens-auto/);
});

// CodeAnt on #829: a group that says "Needs you" opens the step that failed, not an earlier optional one
test("a group with a failed step opens that step", () => {
  const g = groupView({ name: "Before calls", items: [item("crm", "optional"), item("plan", "failed"), item("review", "todo")] });
  assert.equal(groupNote(g), "Needs you");
  assert.equal(g.target.key, "plan");
  // without a failed step, the first step to do opens, before an optional one (CodeAnt on #837)
  assert.equal(groupView({ name: "Before calls", items: [item("crm", "optional"), item("plan", "todo")] }).target.key, "plan");
});

// CodeAnt on #837 (SetupStepper ~24): the line after a group follows whether the group is complete, not whether it is
// open, so reopening a finished group keeps its line coloured as its note says Done
test("the connector follows completion, not which group is open", () => {
  const g = groupView({ name: "Owner", items: [{ key: "owner", state: "done", current: true }] });
  assert.equal(g.state, "current");
  assert.equal(g.settled, true);
  assert.equal(groupNote(g), "Done");
  const s = readFileSync(new URL("../src/wizard/SetupStepper.jsx", import.meta.url), "utf8");
  assert.match(s, /\$\{g\.settled \? "tw:bg-\[var\(--zella-primary\)\]" : "tw:bg-\[var\(--zella-border\)\]"\}/);
  assert.doesNotMatch(s, /g\.state === "done" \? "tw:bg-\[var\(--zella-primary\)\]"/);
});

// CodeAnt on #837 (setupStepper.js ~14): an optional step counts as settled, so a click on the group must open a step
// that still needs doing before an optional one
test("a group click opens a step to do before an optional one", async () => {
  const { groupView: gv } = await import("../src/wizard/setupStepper.js");
  const g = gv({ name: "Phone number", items: [
    { key: "integrations", state: "optional" }, { key: "texting", state: "todo" }, { key: "connections", state: "done" }] });
  assert.equal(g.target.key, "texting");
  assert.equal(gv({ name: "x", items: [{ key: "a", state: "done" }, { key: "b", state: "optional" }] }).target.key, "b");
  assert.equal(gv({ name: "x", items: [{ key: "a", state: "optional" }, { key: "b", state: "failed" }] }).target.key, "b");
});
