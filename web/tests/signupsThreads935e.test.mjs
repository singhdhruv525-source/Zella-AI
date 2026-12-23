// CodeAnt on PR 935 at 90a2e538d.
// 5006910420: a failed re-read of a signup that is under review keeps the review already on screen (like the draft
// branch does), so the decision panels stay and the "Not up to date" alert can flag it; NOT_FOUND still means "not sent
// for review yet".
// 5006907828: in the narrow icon rail (601 to 900px) the Businesses sub pages (All businesses, Signups, Verification)
// stay reachable as named icon links instead of being hidden.
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/signupsThreads935e.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { reviewAfterRead, staleProblem } from "../src/admin/signups/signupsList.js";
import { ADMIN_SECTIONS as SECTIONS, subNavOf } from "../src/navigation/adminSections.js";

const PAGE = readFileSync(new URL("../src/admin/signups/SignupPage.jsx", import.meta.url), "utf8");
const DASH = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
const CSS = readFileSync(new URL("../src/OwnerDashboard.css", import.meta.url), "utf8");

const ok = (value) => ({ status: "fulfilled", value });
const no = (code) => ({ status: "rejected", reason: { code } });

test("5006910420: a failed refresh keeps the review on screen and the stale alert shows", () => {
  const prev = { application: { id: "a1", status: "submitted" } };
  const after = reviewAfterRead(prev, no("NETWORK"));
  assert.equal(after.review, prev, "the loaded review stays");
  assert.ok(after.error, "the error is kept");
  assert.ok(staleProblem({ draft: null, draftError: null, review: after.review, reviewError: after.error }), "Not up to date shows");
});

test("5006910420: a good read replaces it, NOT_FOUND means not sent for review yet", () => {
  const next = { application: { id: "a1", status: "approved" } };
  assert.deepEqual(reviewAfterRead({ old: true }, ok(next)), { review: next, error: null });
  assert.deepEqual(reviewAfterRead(null, no("NOT_FOUND")), { review: null, error: null });
  assert.deepEqual(reviewAfterRead(null, no("NETWORK")).review, null, "nothing loaded yet stays nothing");
});

test("5006910420: the page reads through reviewAfterRead and never drops the review on a failure", () => {
  assert.match(PAGE, /reviewAfterRead\(/);
  assert.doesNotMatch(PAGE, /else \{ setReview\(null\)/);
});

test("5006907828: every Businesses sub page has an icon for the rail", () => {
  const businesses = SECTIONS.find((s) => s.key === "Businesses");
  const subs = subNavOf(businesses);
  assert.deepEqual(subs.map((x) => x.page), ["Businesses", "Signups", "Verification"]);
  for (const x of subs) assert.ok(x.icon, `${x.page} has an icon`);
});

test("5006907828: the rail shows the sub pages as named icon links, not hidden", () => {
  const rail = CSS.match(/@media \(max-width: 900px\) \{\s*\.owner-nav-sub[\s\S]*?\n\}/)?.[0] ?? "";
  assert.doesNotMatch(rail, /\.owner-nav-sub \{ display: none; \}/, "sub items are not hidden in the rail");
  assert.match(CSS, /\.owner-nav-subtext/);
  assert.match(DASH, /owner-nav-subicon/);
  assert.match(DASH, /aria-label=\{subLabel/, "each sub link carries its own name");
});
