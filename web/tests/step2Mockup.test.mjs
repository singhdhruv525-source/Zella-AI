// Create a business, step 2 (Owner and verification) matches its approved mock-up (/dev/mockups/create-owner; owner,
// 14 Dec 2026: "yes build step 2"): label-left rows from the kit, one plain US phone box, the invitation as a row with
// its status in words, and each document as a row (the photo ID first) with its status and one upload button.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { DOC_ROWS, docRowStatus } from "../src/wizard/ownerDocs.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("the owner rows have the mock-up's words, no asterisks, and the phone is the plain US box", () => {
  const s = src("wizard/OwnerStep.jsx");
  assert.match(s, /<Field label="Owner full name" hint="As on their photo ID">/);
  assert.match(s, /They sign in with this; the invitation goes here/);
  assert.match(s, /<UsPhone label="Owner phone" placeholder="\(555\) 555-0141"/);
  assert.doesNotMatch(s, /PhoneField/);
  assert.doesNotMatch(s, /<Field[^>]*\brequired\b/);
  // one plain US box, shared with step 1 (ARC-7)
  assert.match(src("wizard/BusinessStep.jsx"), /import \{ UsPhone \} from "\.\/UsPhone\.jsx";/);
});

test("the invitation is a row with its status in words", () => {
  const s = src("wizard/OwnerStep.jsx");
  assert.match(s, /<Field label="Invitation" hint=\{sent \? "Sent to the owner's email" : "Sent when you finish setup on the Review step, not now"\} bare>/);
  assert.match(s, /<StatusBadge tone=\{inviteTone\}>\{INVITATION_WORDS\[invitation\?\.status \?\? "pending"\] \?\? "Status unknown"\}<\/StatusBadge>/);
});

test("documents are rows, the photo ID first, each saying where it stands and what to press", () => {
  assert.deepEqual(DOC_ROWS.map((r) => r.kind), ["owner_identity", "business_registration", "tax_registration", "professional_license"]);
  const photo = DOC_ROWS[0];
  assert.equal(photo.label, "Owner's photo ID");
  assert.equal(photo.hint, "Required before the business goes live. The owner verifies it after the invitation; you can upload it for them now.");
  assert.equal(photo.upload, "Upload photo ID");
  assert.equal(DOC_ROWS[1].hint, "Optional. Not every small business has one.");
  assert.equal(DOC_ROWS[1].upload, "Upload registration");
  assert.deepEqual(docRowStatus(photo, null), ["warning", "Not uploaded yet"]);
  assert.deepEqual(docRowStatus(DOC_ROWS[1], null), ["neutral", "Not uploaded"]);
  assert.deepEqual(docRowStatus(photo, { status: "pending_review" }), ["neutral", "Waiting for review"]);
  assert.deepEqual(docRowStatus(photo, { status: "verified" }), ["success", "Verified"]);
  assert.deepEqual(docRowStatus(photo, { status: "rejected" }), ["danger", "Rejected"]);
  const s = src("wizard/OwnerStep.jsx");
  assert.match(s, /\{DOC_ROWS\.map\(\(k\) => \{/);
  assert.match(s, /<Field key=\{k\.kind\} label=\{k\.label\} hint=\{k\.hint\} bare>/);
  assert.doesNotMatch(s, /title="Verification documents"/);
});

test("the step's intro and the line between the owner rows and the documents follow the mock-up", () => {
  assert.match(src("CreateBusinessWizard.jsx"), /owner: "Who owns the business\. They get the invitation when you finish setup, then verify their photo ID\.",/);
  assert.match(src("CreateBusinessWizard.css"), /\.wiz-builder \.wiz-docs-rows > \[data-slot="wiz-row"\]:first-child \{ border-top: 1px solid var\(--zella-border\); padding-top: 16px; \}/);
});
