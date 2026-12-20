// The business page hero and the create wizard on the industry spaces language
// (docs/superpowers/plans/2026-12-01-admin-businesses-page.md, Task 4).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const fn = (f) => readFileSync(new URL(`../supabase/functions/owner-provision-business/${f}`, import.meta.url), "utf8");

test("the header shows the industry's icon in the shared palette (D-283), and Live only when honestly live", () => {
  const d = src("BusinessDetails.jsx");
  // the kit mock-up's circle holds the industry's own Material Symbol, drawn in the palette (displayIdentity)
  assert.match(d, /const identity = displayIdentity\(\{ identity: data\.industryIdentity \}\);/);
  // and the cover band shows the industry's picture in the same palette (owner-approved mock-up, 20 Dec 2026)
  assert.match(d, /icon=\{industryIcon\(identity\.art\)\} identity=\{identity\}/);
  assert.match(src("business/BusinessHeader.jsx"), /\{identity && <IndustryArt identity=\{identity\}/);
  // Live (the success badge) only for an honest Live (statusOf: every check done and the AI receptionist answering)
  assert.match(src("business/header.js"), /const TONE = \{ live: "success"/);
  // the vital tiles became the Overview's stat cards, and Manage sits in the header's more menu
  assert.match(src("business/OverviewTab.jsx"), /liveTiles\(data\) : setupTiles\(data\)/);
  assert.match(d, /const menu = \[\{ key: "refresh"[^\n]*\.\.\.manageItems\];/);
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

// Desk with preview (owner decision 1 Dec 2026), Task 5: the page's top says what the preview says. The kit mock-up
// (13 Dec 2026) replaced the journey bar and next step card with the Overview's Ready to go live card, read from the
// same server checks (checksOf) as the preview.
test("the business page reads the same go live checks as the desk's preview, in the Ready to go live card", () => {
  const d = src("BusinessDetails.jsx");
  assert.doesNotMatch(d, /JourneyBar|NextStep/);
  assert.match(d, /const checks = checksOf\(data\);/);
  assert.match(d, /emailsOffOpen, setEmailsOffOpen, checks, phase: view\.phase,/);
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /<ReadyCard data=\{data\} checks=\{checks\} \/>/);
  assert.match(ov, /firstChecks\(rows\)\.map/);
  // See all opens the full Go live readiness list
  assert.match(ov, /<GoLiveReadinessCard readiness=\{data\.readiness\} activation=\{data\.activation\} \/>/);
});

test("the page knows the business's state and setup (suspended: setup is off and says why)", () => {
  assert.match(src("business/header.js"), /title: off \? "Reactivate the business before finishing setup" : undefined,/);
  assert.match(src("BusinessDetails.jsx"), /Continue setup is off while this business is suspended\. Reactivate it first\./);
});
