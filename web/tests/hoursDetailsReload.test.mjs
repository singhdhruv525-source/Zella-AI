// CodeAnt on #852: the step saves a select answer as its words ("Both", stepSaves/operations body), so reading it back
// must turn those words into the option's key ("both"); otherwise the control shows Not set and the next save drops it.
// And each time range's closing time has its own name for screen readers, as its opening time does.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { detailsFromSaved, rangeWords } from "../src/wizard/hoursSummary.js";

const FIELDS = [
  { key: "takeaway_delivery", label: "Takeout or delivery", type: "select", options: [["none", "Neither"], ["takeaway", "Takeout"], ["delivery", "Delivery"], ["both", "Both"]] },
  { key: "seats", label: "Seats", type: "number" },
];

test("a saved select answer reads back as its option's key; other answers stay as saved", () => {
  assert.deepEqual(detailsFromSaved([{ key: "takeaway_delivery", label: "Takeout or delivery", value: "Both" }, { key: "seats", label: "Seats", value: 40 }], FIELDS),
    { takeaway_delivery: "both", seats: 40 });
  assert.deepEqual(detailsFromSaved([{ key: "takeaway_delivery", value: "delivery" }], FIELDS), { takeaway_delivery: "delivery" }, "a key saved as a key stays");
  assert.deepEqual(detailsFromSaved([{ key: "takeaway_delivery", value: "Sometimes" }], FIELDS), { takeaway_delivery: "Sometimes" }, "unknown words are kept, never dropped");
  assert.deepEqual(detailsFromSaved(undefined, FIELDS), {});
});

test("each range's opening and closing time is named apart", () => {
  assert.deepEqual([0, 1, 2].map((i) => rangeWords("Monday", i)),
    [["Monday opens", "Monday closes"], ["Monday opens after the break", "Monday closes after the break"], ["Monday opens after the second break", "Monday closes after the second break"]]);
  const step = readFileSync(new URL("../src/wizard/OperationsStep.jsx", import.meta.url), "utf8");
  assert.match(step, /label=\{rangeWords\(label, i\)\[0\]\}/);
  assert.match(step, /label=\{rangeWords\(label, i\)\[1\]\}/);
  const data = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(data, /details: detailsFromSaved\(saved\.details, cfg\.details\)/);
});
