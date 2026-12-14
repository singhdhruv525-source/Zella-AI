// Only the owner's photo ID is required, and the owner verifies it after the invitation (owner, 14 Dec 2026, D-296):
// Create Business needs no document to finish. The step shows every document as optional for the admin, says who
// verifies the photo ID and when, and Review never blocks on documents.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DOCUMENT_KINDS } from "../src/onboardingConfig.js";

test("no document is required in Create Business; the photo ID says the owner verifies it", () => {
  assert.deepEqual(DOCUMENT_KINDS.filter((k) => k.required).map((k) => k.kind), []);
  const id = DOCUMENT_KINDS.find((k) => k.kind === "owner_identity");
  assert.equal(id.byOwner, true);
  assert.match(id.hint, /The owner verifies their photo ID after the invitation, before the business goes live/);
});

test("the step says no document is needed to finish", () => {
  const src = readFileSync(new URL("../src/wizard/OwnerStep.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(src, /Both required documents must be uploaded/);
  assert.match(src, /None is needed to finish setup: the owner verifies their photo ID after the invitation\./);
  // the photo ID row says it isn't there yet and when it is needed (step 2 mock-up; tests/step2Mockup.test.mjs)
  assert.match(readFileSync(new URL("../src/wizard/ownerDocs.js", import.meta.url), "utf8"), /Required before the business goes live\. The owner verifies it after the invitation/);
});

test("Review lists documents without blocking on them", () => {
  // setupData.js can't be loaded in node (its imports have no extensions), so its words are read from the source
  const src = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(src, /title: "Verification documents", ok: !rejected, required: false,/);   // never required; done unless one was rejected (CodeAnt on #828)
  assert.match(src, /"None uploaded\. The owner verifies their photo ID after the invitation"/);
});
