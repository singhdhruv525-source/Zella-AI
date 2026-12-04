// Plan allowances in Settings (PR 177 review): the form no longer shows Locations (E8, not built yet), but saving
// must not erase a stored locations limit. plan_entitlements_save replaces the whole limits value, and treats an
// empty field as cleared, so a limit the form doesn't show is sent back exactly as stored.
//   cd web && node --test tests/planLimits.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { HIDDEN_LIMITS, planLimitsBody } from "../src/settings/planLimits.js";

test("a limit the form doesn't show is sent back as stored; a shown field cleared stays cleared", () => {
  assert.deepEqual(HIDDEN_LIMITS, ["locations"]);
  const shown = ["voice_minutes", "team_members"];
  assert.deepEqual(planLimitsBody({ voice_minutes: "500", team_members: "" }, shown, { locations: 3, team_members: 5 }),
    { voice_minutes: "500", team_members: "", locations: 3 });
  // nothing stored: nothing invented
  assert.deepEqual(planLimitsBody({ voice_minutes: "" }, ["voice_minutes"], {}), { voice_minutes: "" });
  assert.deepEqual(planLimitsBody({ voice_minutes: "" }, ["voice_minutes"], null), { voice_minutes: "" });
  const s = readFileSync(new URL("../src/settings/AdminPanels.jsx", import.meta.url), "utf8");
  assert.match(s, /limits: planLimitsBody\(x, \[\.\.\.NUMBER_LIMITS, \.\.\.CHOICE_LIMITS\]\.map\(\(\[k\]\) => k\), plan\.limits\)/);
});
