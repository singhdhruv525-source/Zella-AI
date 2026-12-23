// How to turn on call forwarding (owner, 14 Dec 2026): the codes are each phone company's own, read on its help page
// that day (sources in src/wizard/forwardingCodes.js). A choice its page doesn't give a code for says to ask it.
import { test } from "node:test";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { CARRIERS, forwardingPlan, testStepWords } from "../src/wizard/forwardingCodes.js";

const N = "+14155550142";

test("the phone companies offered", () => {
  assert.deepEqual(CARRIERS.map(([k]) => k), ["verizon", "att", "tmobile", "other"]);
});

test("Verizon: *72 for all calls, *71 for unanswered, *73 to stop", () => {
  assert.deepEqual(forwardingPlan("verizon", "always", N).dial, ["*724155550142"]);
  assert.deepEqual(forwardingPlan("verizon", "no_answer", N).dial, ["*714155550142"]);
  // CodeAnt on #829: Verizon's page gives *71 for calls you don't answer only, so busy and unanswered asks Verizon
  const vb = forwardingPlan("verizon", "busy_or_no_answer", N);
  assert.deepEqual([vb.dial, vb.stop], [[], []]);
  assert.match(vb.ask, /^Ask Verizon to forward busy and unanswered calls to /);
  assert.deepEqual(forwardingPlan("verizon", "always", N).stop, ["*73"]);
});

test("T-Mobile: **21*1, **61*1 and **67*1 with #, each with its own stop code", () => {
  assert.deepEqual(forwardingPlan("tmobile", "always", N).dial, ["**21*14155550142#"]);
  assert.deepEqual(forwardingPlan("tmobile", "no_answer", N).dial, ["**61*14155550142#"]);
  assert.deepEqual(forwardingPlan("tmobile", "busy_or_no_answer", N).dial, ["**61*14155550142#", "**67*14155550142#"]);
  assert.deepEqual(forwardingPlan("tmobile", "busy_or_no_answer", N).stop, ["##61#", "##67#"]);
  assert.deepEqual(forwardingPlan("tmobile", "always", N).stop, ["##21#"]);
});

test("AT&T: *21* and # for all calls, #21# to stop; no code it doesn't publish", () => {
  assert.deepEqual(forwardingPlan("att", "always", N).dial, ["*21*4155550142#"]);
  assert.deepEqual(forwardingPlan("att", "always", N).stop, ["#21#"]);
  const na = forwardingPlan("att", "no_answer", N);
  assert.deepEqual(na.dial, []);
  assert.match(na.ask, /Ask AT&T to forward unanswered calls to \(415\) 555 0142/);
});

test("other or landline: ask the phone company; after hours: the all calls code at closing", () => {
  assert.match(forwardingPlan("other", "always", N).ask, /Ask their phone company to forward all calls to \(415\) 555 0142/);
  const ah = forwardingPlan("verizon", "after_hours", N);
  assert.deepEqual(ah.dial, ["*724155550142"]);
  assert.match(ah.note, /at closing time, and the stop code when they open/);
});

test("no code before the number is bought", () => {
  const p = forwardingPlan("verizon", "always", "");
  assert.deepEqual(p.dial, []);
  assert.equal(p.waiting, true);
});

test("the panel is shown on Call forwarding, with their number and when calls forward", async () => {
  const { readFileSync } = await import("node:fs");
  const panel = readFileSync(new URL("../src/wizard/NumberOrderPanel.jsx", import.meta.url), "utf8");
  assert.match(panel, /\{forwarding && \(\s*<Field label="How to turn on forwarding"/);
  const step = readFileSync(new URL("../src/wizard/IntegrationsStep.jsx", import.meta.url), "utf8");
  assert.match(step, /forwardWhen=\{value\.phone\.forwardWhen\} theirNumber=\{value\.phone\.existingNumber\}/);
});

// CodeAnt on #832: before the Zella Voice number is bought, the dial step never reads "Turn on forwarding" beside
// "Not yet"; it says the code to dial comes once the number is bought
test("the guide's dial step, before the number is bought, says when the code comes", () => {
  const guide = readFileSync(new URL("../src/wizard/ForwardingGuide.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(guide, /<span>Not yet<\/span>/);
  assert.match(guide, /\{plan\.waiting \? "Forwarding comes next"/);
  assert.match(guide, /\{plan\.waiting \? <span>The code to dial on \{theirNumber \? formatPhone\(theirNumber\) : "the business phone"\} shows here once the Zella Voice number is bought\.<\/span>/);
});

// CodeAnt (ForwardingGuide ~44): before the Zella Voice number is bought there is nothing to forward to, so the test
// step says it comes after forwarding is on, not to call now
test("the test call is asked for only once there is a number to forward to", () => {
  assert.equal(testStepWords(forwardingPlan("verizon", "always", ""), "(415) 555-0142"),
    "Not yet. Once the Zella Voice number is bought and forwarding is on, call (415) 555-0142 from another phone.");
  assert.equal(testStepWords(forwardingPlan("verizon", "always", N), "(415) 555-0142"), "Call (415) 555-0142 from another phone. The AI receptionist should answer.");
  assert.equal(testStepWords(forwardingPlan("verizon", "always", N), ""), "Call their number from another phone. The AI receptionist should answer.");
  const guide = readFileSync(new URL("../src/wizard/ForwardingGuide.jsx", import.meta.url), "utf8");
  assert.match(guide, /<span>\{testStepWords\(plan, theirNumber \? formatPhone\(theirNumber\) : ""\)\}<\/span>/);
});

// CodeAnt 4921430260: the guide started on Verizon before the owner chose a phone company, so it could show another
// company's codes. It starts with none chosen, and shows codes only after a choice.
test("no phone company chosen: no codes, it asks for the company first", () => {
  const p = forwardingPlan("", "always", N);
  assert.deepEqual(p.dial, []); assert.deepEqual(p.stop, []);
  assert.equal(p.choose, true);
  assert.equal(p.ask, "Choose their phone company to see the code.");
  assert.equal(forwardingPlan("verizon", "always", N).choose, false);
  const guide = readFileSync(new URL("../src/wizard/ForwardingGuide.jsx", import.meta.url), "utf8");
  assert.match(guide, /const \[carrier, setCarrier\] = useState\(""\);/);
  assert.match(guide, /<NativeSelectOption value="">Choose…<\/NativeSelectOption>/);
  assert.doesNotMatch(guide, /useState\("verizon"\)/);
});
