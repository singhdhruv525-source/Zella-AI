import { test } from "node:test";
import assert from "node:assert/strict";
import { eligibilityView, minimumText } from "./plan/planModel.js";

// The Custom minimum (owner, 4 Dec 2026; price list v11): at least 10 users AND (4 or more locations OR 3,000 or more
// minutes a month). The server decides (custom_below_minimum); these words and the screen's own check must say the same.
const E = { min_users: 10, min_locations: 4, min_minutes: 3000, rule: "min_users and (min_locations or min_minutes)" };
const size = (team_seats, locations, minutes) => ({ team_seats, locations, minutes });

test("the Custom card says users, with locations or minutes", () => {
  assert.equal(minimumText(E), "For 10+ users, with 4+ locations or 3,000+ minutes/month.");
});
test("12 users, 1 location and 3,500 minutes meet the minimum", () => {
  assert.deepEqual(eligibilityView(E, size(12, 1, 3500)), { below: false, text: "" });
});
test("5 users with 6 locations and 4,000 minutes are below the minimum", () => {
  assert.equal(eligibilityView(E, size(5, 6, 4000)).below, true);
});
test("10 users and 4 locations meet the minimum", () => {
  assert.deepEqual(eligibilityView(E, size(10, 4, 500)), { below: false, text: "" });
});
test("10 users with 3 locations and 2,999 minutes are below, and the words say why", () => {
  assert.deepEqual(eligibilityView(E, size(10, 3, 2999)), { below: true,
    text: "Below the Custom minimum. Custom is for 10+ users, with 4+ locations or 3,000+ minutes/month. This business has 10 users, 3 locations and 2,999 minutes/month." });
});
test("a missing or broken minimum shows nothing", () => {
  assert.equal(minimumText(null), "");
  assert.equal(minimumText({ ...E, min_users: "10" }), "");
  assert.equal(eligibilityView(null, size(1, 1, 1)), null);
});
