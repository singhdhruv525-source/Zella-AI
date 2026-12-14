// CodeAnt nitpick on #837 (wizardProgress.js ~14): Connections and Texting registration had no review rows or saved-step
// rule, so they stayed Optional after a save that worked. Each is done from its own saved marker (the database records
// connections, sql/zella_setup_parts.sql, and texting, sql/zella_texting_details.sql); Texting also from its saved
// details (a request status from the server).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { WIZARD_STEPS, stepProgress } from "../src/wizardProgress.js";
import { textingRow } from "../src/wizard/textingSteps.js";

const steps = WIZARD_STEPS.filter((s) => ["connections", "texting"].includes(s.key));
const run = (rows, savedKeys = new Set(), savedSteps = {}) => stepProgress(steps, rows, "business_info", savedKeys, savedSteps);

test("Connections and Texting registration are done from their saved markers", () => {
  assert.deepEqual(run([]), { connections: "optional", texting: "optional" });
  assert.deepEqual(run([], new Set(), { business: "t", connections: "t", texting: "t" }), { connections: "done", texting: "done" });
  assert.deepEqual(run([], new Set(["connections", "texting"])), { connections: "done", texting: "done" });
});

test("Texting registration is done from its saved details, and its Review row says where it stands", () => {
  assert.equal(textingRow(null), null);   // not available on this server: no row
  assert.equal(textingRow({ readFailed: true }).ok, false);
  assert.equal(textingRow({ details: null }).ok, false);
  const saved = textingRow({ details: { request_status: "draft" } });
  assert.deepEqual([saved.key, saved.ok, saved.required], ["texting", true, false]);
  assert.equal(saved.detail, "Details saved, not asked to submit yet");
  assert.equal(textingRow({ details: { request_status: "waiting_approval" } }).detail, "Waiting for a second Zella Voice owner");
  assert.deepEqual(run([saved]), { connections: "optional", texting: "done" });
  const src = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(src, /\.\.\.\(setup\.integrations\.textsCustomers === true && textingRow\(setup\.textingInfo\) \? \[textingRow\(setup\.textingInfo\)\] : \[\]\),/);
});
