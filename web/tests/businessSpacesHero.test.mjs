// The business page hero and the create wizard on the industry spaces language
// (docs/superpowers/plans/2026-12-01-admin-businesses-page.md, Task 4).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const fn = (f) => readFileSync(new URL(`../supabase/functions/owner-provision-business/${f}`, import.meta.url), "utf8");

test("the hero shows the industry's picture in the shared palette (D-283), and the live light when live", () => {
  const d = src("BusinessDetails.jsx");
  assert.match(d, /<IndustryArt identity=\{displayIdentity\(\{ identity: data\.industryIdentity \}\)\}/);
  // the live light only for an honest Live (statusOf: every check done and the AI receptionist answering)
  assert.match(d, /status\?\.tone === "live" \? <LiveLight (key="status" )?live label=\{status\.label\} \/>/);
  // the vitals tiles and the Manage menu stay as they are (Manage now in the top tabs header band, owner decision MA6)
  assert.match(d, /vitalTiles\(/);
  assert.match(d, /menu=\{\{ items: manageItems, disabled: busy \}\}/);
  assert.match(src("ui/TopTabs.jsx"), /<ManageMenu items=\{menuItems\}/);
});

test("the wizard previews the business in the shared palette (D-283)", () => {
  const w = src("wizard/BusinessStep.jsx");
  // a preview of how the business will show in lists: its own initials in the industry's colors, its name and industry
  assert.match(w, /<IndustryBadge identity=\{displayIdentity\(chosen\)\} name=\{shownName\}/);
  assert.match(w, /const shownName = String\(value\.name \?\? ""\)\.trim\(\) \|\| "New business";/);
});

test("the server sends the identity with the business's industry and with the wizard's industry list", () => {
  assert.match(fn("detail.ts"), /from\("industries"\)\.select\("id, name, identity"\)/);
  assert.match(fn("detail.ts"), /industryIdentity: industryResult\.data\?\.identity \?\? null/);
  assert.match(fn("index.ts"), /\.select\("id, name, slug, is_active, identity"\)/);
});

// Desk with preview (owner decision 1 Dec 2026), Task 5: the page's top says what the preview says
test("the business page's top: the same journey bar and next step as the desk's preview", () => {
  const d = src("BusinessDetails.jsx");
  assert.match(d, /import \{ JourneyBar, NextStep \} from "\.\/admin\/spaces\/BusinessPreview\.jsx";/);
  assert.match(d, /const checks = checksOf\(data\);/);
  assert.match(d, /<JourneyBar steps=\{journeyOf\(checks\.rows, checks\.live\)\} \/>/);
  assert.match(d, /<NextStep step=\{nextStep\} canManage=\{canManage\}/);
  // its button opens the tab on this page, or setup, or stays (already on the full page)
  assert.match(d, /nextStep\.action\.tab \? setTab\(nextStep\.action\.tab\) : nextStep\.action\.setup \? openSetup\(\)/);
});

test("the page's next step knows the business's state and setup (suspended: no fix offered)", () => {
  assert.match(src("BusinessDetails.jsx"), /const nextStep = nextStepOf\(checks\.rows, checks\.live, checks\);/);
});
