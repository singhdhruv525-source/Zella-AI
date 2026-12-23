// "Keep my plan" (in-app): the screen says the plan continues only when the database did it (UX-2), and an ended plan
// gets plain words (sql/zella_owner_continue_plan_ended.sql, PLAN_ENDED).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
const shared = readFileSync(new URL("../src/BusinessShared.jsx", import.meta.url), "utf8");

test("the app's Keep my plan shows success only when the database continued the plan", () => {
  assert.match(app, /const \{ data: kept, error: rpcError \} = await supabase\.rpc\("zella_owner_continue_plan", \{ p_business_id: workspace\.id \}\);/);
  assert.match(app, /if \(kept !== true\) \{\n\s+setError\("Nothing changed: your plan has no scheduled end any more\."\);/);
});

test("an ended plan is explained in plain words", () => {
  assert.match(shared, /PLAN_ENDED: "Your plan's end date has passed, so it can't be continued here\. Nothing was changed\.",/);
});

test("Settings' Keep my plan says the same when nothing was continued", () => {
  const settings = readFileSync(new URL("../src/BusinessSettings.jsx", import.meta.url), "utf8");
  assert.match(settings, /if \(kept !== true\) setKeepError\("Nothing changed: your plan has no scheduled end any more\."\);/);
});

test("the app's error banner is announced to screen readers", () => {
  assert.match(app, /\{error && <div className="ba-banner error" role="alert">\{error\}<\/div>\}/);
});

test("Settings keeps the Keep my plan message on screen after the reload removes the scheduled-end card", () => {
  const settings = readFileSync(new URL("../src/BusinessSettings.jsx", import.meta.url), "utf8");
  assert.match(settings, /\n\s+<\/Card>\n\s+\)\}\n\s+<Banner tone="error">\{keepError\}<\/Banner>\n\s+<BillingPlanPanel w=\{w\} \/>/);
});
