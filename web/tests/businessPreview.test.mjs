// The Businesses desk's preview (docs/superpowers/plans/2026-12-01-admin-businesses-desk.md, Task 3): one business,
// alive on the right of the list, from the same business_detail answer as its full page.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const p = () => readFileSync(new URL("../src/admin/spaces/BusinessPreview.jsx", import.meta.url), "utf8");

test("reads business_detail for the chosen business, and drops an answer for one no longer chosen", () => {
  const s = p();
  assert.match(s, /callOwnerFunction\("business_detail", \{ businessId \}\)/);
  assert.match(s, /if \(mine !== request\.current\) return;/);
});

test("journey, next step, vitals and activity from the server's answer", () => {
  const s = p();
  assert.match(s, /checksOf\(data\)/);
  assert.match(s, /journeyOf\(checks\.rows, checks\.live\)/);
  assert.match(s, /nextStepOf\(checks\.rows, checks\.live, checks\)/);
  assert.match(s, /vitalTiles\(data\)\.slice\(0, 4\)/);
  assert.match(s, /export function JourneyBar/);
  assert.match(s, /export function NextStep/);
});

test("a labeled region with its own failure and loading words (the page announces the choice)", () => {
  const s = p();
  assert.match(s, /role="region"/);
  // a live region that arrives already filled isn't read out: the page keeps one status that changes (Task 5 review)
  assert.doesNotMatch(s, /aria-live/);
  assert.match(s, /didn't load/);
  assert.match(s, /Try again/);
  assert.match(s, /Loading /);
});

test("the next step's button: setup only for admins who may manage businesses", () => {
  const s = p();
  assert.match(s, /step\.action\.setup && !canManage/);
});

test("the preview loads only once the choice settles, so passing over a row with the arrow keys records no view", () => {
  // business_detail records 'business.viewed' (BIZ-22): moving through the list must not log every row passed over
  const s = p();
  assert.match(s, /const SETTLE_MS = 400;/);
  assert.match(s, /const t = setTimeout\(load, SETTLE_MS\);\s*return \(\) => clearTimeout\(t\);/);
});

// Final review fixes (1 Dec 2026)
test("the preview passes the business's state and setup to the next step, and words errors for people", () => {
  const s = p();
  assert.match(s, /nextStepOf\(checks\.rows, checks\.live, checks\)/);
  assert.match(s, /friendlyError\(e\)/);
  // setup on a live business goes through its page, where editing a live business asks first (COM-04)
  assert.match(s, /step\.action\.setup \? \(checks\.live \? onOpen\(b\.id\) : onSetup\(b\.id\)\)/);
});
