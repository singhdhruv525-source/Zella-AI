// CodeAnt on #852: the step saves a select answer as its words ("Both", stepSaves/operations body), so reading it back
// must turn those words into the option's key ("both"); otherwise the control shows Not set and the next save drops it.
// And each time range's closing time has its own name for screen readers, as its opening time does.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { rangeWords } from "../src/wizard/hoursSummary.js";
// the read and the save are the shared ones since #857 (stepSaves.js: setup and a live business's edit screen alike)
import { detailsFromSaved, operationsBody } from "../src/wizard/stepSaves.js";

const FIELDS = [
  { key: "takeaway_delivery", label: "Takeout or delivery", type: "select", options: [["none", "Neither"], ["takeaway", "Takeout"], ["delivery", "Delivery"], ["both", "Both"]] },
  { key: "seats", label: "Seats", type: "number" },
];

test("a saved select answer reads back as its option's key; other answers stay as saved", () => {
  assert.deepEqual(detailsFromSaved([{ key: "takeaway_delivery", label: "Takeout or delivery", value: "Both" }, { key: "seats", label: "Seats", value: 40 }], { details: FIELDS }),
    { takeaway_delivery: "both", seats: 40 });
  assert.deepEqual(detailsFromSaved([{ key: "takeaway_delivery", value: "delivery" }], { details: FIELDS }), { takeaway_delivery: "delivery" }, "a key saved as a key stays");
  assert.deepEqual(detailsFromSaved([{ key: "takeaway_delivery", value: "Sometimes" }], { details: FIELDS }), { takeaway_delivery: "Sometimes" }, "unknown words are kept, never dropped");
  assert.deepEqual(detailsFromSaved(undefined, { details: FIELDS }), {});
});

test("each range's opening and closing time is named apart", () => {
  assert.deepEqual([0, 1, 2].map((i) => rangeWords("Monday", i)),
    [["Monday opens", "Monday closes"], ["Monday opens after the break", "Monday closes after the break"], ["Monday opens after the second break", "Monday closes after the second break"]]);
  const step = readFileSync(new URL("../src/wizard/OperationsStep.jsx", import.meta.url), "utf8");
  assert.match(step, /label=\{rangeWords\(label, i\)\[0\]\}/);
  assert.match(step, /label=\{rangeWords\(label, i\)\[1\]\}/);
  const data = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(data, /details: detailsFromSaved\(saved\.details, cfg\),/);
});

// CodeAnt on #852 (Impeccable): a saved select answer no current option has stays visible in the select and is saved
// again as it was, never shown as Not set and silently cleared by the next save
import { selectChoices } from "../src/wizard/hoursSummary.js";
const detailsForSave = (fields, values) => operationsBody("b1", { details: values }, { details: fields }).operations.details;
test("a saved answer no option has stays in the select and survives the next save", () => {
  const field = { key: "callout", label: "Call out area", type: "select", options: [["local", "Local only"], ["both", "Both"]] };
  assert.deepEqual(selectChoices(field, "Old wording").map(([k]) => k), ["local", "both", "Old wording"]);
  assert.match(selectChoices(field, "Old wording").at(-1)[1], /Old wording.*saved earlier/);
  assert.deepEqual(selectChoices(field, "both").map(([k]) => k), ["local", "both"]);
  assert.deepEqual(selectChoices(field, "").map(([k]) => k), ["local", "both"]);
  const saved = detailsForSave([field, { key: "years", label: "Years", type: "number" }], { callout: "Old wording", years: 12 });
  assert.deepEqual(saved, [{ key: "callout", label: "Call out area", value: "Old wording" }, { key: "years", label: "Years", value: 12 }]);
  assert.deepEqual(detailsForSave([field], { callout: "both" }), [{ key: "callout", label: "Call out area", value: "Both" }]);
  assert.deepEqual(detailsForSave([field], { callout: "" }), []);
});
test("the wizard builds the save and the select from those helpers", () => {
  const wiz = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  const step = readFileSync(new URL("../src/wizard/OperationsStep.jsx", import.meta.url), "utf8");
  assert.match(wiz, /operationsBody\(businessId, setup\.operations, config\)/);
  assert.match(step, /selectChoices\(field, value\)/);
});
