// CFG-05 / UI-28: the default automations seeded into industry_configurations.automation_defaults
// (sql/zella_industry_data.sql) must equal what the browser's automationDefaultsFor gives today, for every industry.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { automationDefaultsFor } from "../src/industryAutomations.js";

const sql = readFileSync(new URL("../../sql/zella_industry_data.sql", import.meta.url), "utf8");
const rows = [...sql.matchAll(/^\s+\('([a-z]+)', '(\{.*\})'\)/gm)].map(([, key, json]) => [key, JSON.parse(json)]);

// sql/zella_call_attempts_cap.sql (D-103, COM-4) then sets the call automations' tries above 2 to 2 in the same rows:
// the seed as production holds it after that file, which is what the browser must match.
const CALLS = ["missed_call_follow_up", "new_lead_callback"];
const afterCap = (seeded) => {
  const out = structuredClone(seeded);
  for (const t of CALLS) if (out[t]?.settings?.max_attempts > 2) out[t].settings.max_attempts = 2;
  return out;
};

test("the seed covers all 28 industries, each equal to automationDefaultsFor", () => {
  assert.equal(rows.length, 28);
  for (const [key, seeded] of rows) assert.deepEqual(afterCap(seeded), automationDefaultsFor(key), key);
});

test("only the call automations' tries change after the cap, and some industries seeded 3", () => {
  assert.ok(rows.some(([, seeded]) => CALLS.some((t) => seeded[t]?.settings?.max_attempts === 3)));
  for (const [key, seeded] of rows) {
    const capped = afterCap(seeded);
    for (const t of Object.keys(seeded)) if (!CALLS.includes(t)) assert.deepEqual(capped[t], seeded[t], `${key} ${t}`);
  }
});

test("the seed is keyed by the same normalised name the browser uses", () => {
  assert.ok(rows.some(([k]) => k === "beautysalon"));
  assert.deepEqual(automationDefaultsFor("Beauty & Salon"), rows.find(([k]) => k === "beautysalon")[1]);
});
