// Plan allowances in Settings (PR 177 review): the form no longer shows Locations (E8, not built yet), but saving
// must not erase a stored locations limit. plan_entitlements_save replaces the whole limits value, and treats an
// empty field as cleared, so a limit the form doesn't show is sent back exactly as stored.
//   cd web && node --test tests/planLimits.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { HIDDEN_LIMITS, planLimitsBody } from "../src/settings/planLimits.js";

test("a limit the form doesn't show is sent back as stored; a shown field cleared stays cleared", () => {
  assert.deepEqual(HIDDEN_LIMITS, ["locations"]);
  const shown = ["voice_minutes", "team_members"];
  assert.deepEqual(planLimitsBody({ voice_minutes: "500", team_members: "" }, shown, { locations: 3, team_members: 5 }),
    { voice_minutes: "500", team_members: "", locations: 3 });
  // nothing stored: nothing invented
  assert.deepEqual(planLimitsBody({ voice_minutes: "" }, ["voice_minutes"], {}), { voice_minutes: "" });
  assert.deepEqual(planLimitsBody({ voice_minutes: "" }, ["voice_minutes"], null), { voice_minutes: "" });
  // The shared plan editor left Settings (owner, 20 Dec 2026: plans come only from the published price list), so no
  // screen saves a plan's limits now; any screen that does again must send them through planLimitsBody.
  const files = [];
  const walk = (d) => { for (const f of readdirSync(d)) { const p = `${d}/${f}`; if (statSync(p).isDirectory()) walk(p); else if (/\.(jsx?|mjs)$/.test(f)) files.push(p); } };
  walk(new URL("../src", import.meta.url).pathname);
  for (const f of files) {
    const s = readFileSync(f, "utf8");
    if (s.includes('"plan_entitlements_save"')) assert.match(s, /limits: planLimitsBody\(/, f);
  }
});
