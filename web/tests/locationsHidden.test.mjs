// Owner decision E8: multi-location isn't sold until Locations is built, so no screen shows a locations count that
// nothing enforces (NN-11, BIZ-5). The Locations project brings it back.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("no screen shows a plan's locations count while Locations isn't built", () => {
  assert.doesNotMatch(src("onboarding/FinishScreens.jsx"), /\["Locations", allowance\(p\.locations/);
  assert.doesNotMatch(src("business/OverviewCards.jsx"), /\{p\.locations\} locations/);
  assert.doesNotMatch(src("settings/BillingPanels.jsx"), /\{p\.locations\} \{p\.locations === 1/);
  assert.doesNotMatch(src("settings/AdminPanels.jsx"), /\["locations", "Business locations"\]/);
});
