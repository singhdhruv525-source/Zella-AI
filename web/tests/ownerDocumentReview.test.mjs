// The setup wizard's owner step decides documents with the same checklist as the Verification desk: the server refuses
// a verify without all three checks (CHECKS_INCOMPLETE) and a reject without a 10 to 500 character reason
// (REASON_REQUIRED), and both carry the status the admin saw (expectedStatus, refused as STALE when it moved on).
//   cd web && node --test tests/ownerDocumentReview.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { reasonReady, reviewRequest } from "../src/wizard/documentReview.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const doc = { id: "doc-1", status: "pending_review" };
const all = { name_matches: true, current: true, readable: true };

test("a verify sends the status as shown and all three checks", () => {
  assert.deepEqual(reviewRequest(doc, "verified", all, "ignored"), {
    documentId: "doc-1", status: "verified", expectedStatus: "pending_review",
    checks: { name_matches: true, current: true, readable: true }, note: "",
  });
});

test("a verify without every check is not sent", () => {
  assert.equal(reviewRequest(doc, "verified", { name_matches: true, current: true }, ""), null);
  assert.equal(reviewRequest(doc, "verified", { ...all, readable: "yes" }, ""), null);
});

test("a reject needs a reason of 10 to 500 characters, trimmed", () => {
  assert.equal(reasonReady("too short"), false);
  assert.equal(reasonReady("   ten chars   ".padEnd(9)), false);
  assert.equal(reasonReady("Name doesn't match"), true);
  assert.equal(reasonReady("x".repeat(500)), true);
  assert.equal(reasonReady("x".repeat(501)), false);
  assert.equal(reviewRequest(doc, "rejected", {}, "short"), null);
  assert.deepEqual(reviewRequest(doc, "rejected", { current: true }, "  Name doesn't match  "), {
    documentId: "doc-1", status: "rejected", expectedStatus: "pending_review",
    checks: { name_matches: false, current: true, readable: false }, note: "Name doesn't match",
  });
});

test("the owner step shows the desk's checklist and says refusals in words", () => {
  const owner = src("wizard/OwnerStep.jsx");
  assert.match(owner, /import \{ CHECKS, checksComplete, decideError, listOutdated \} from "\.\.\/admin\/verification\.js";/);
  assert.match(owner, /CHECKS\.map\(/);
  assert.match(owner, /disabled=\{!checksComplete\(checks\) \|\| Boolean\(busy\)\}/);
  assert.match(owner, /disabled=\{!reasonReady\(note\) \|\| Boolean\(busy\)\}/);
  assert.match(owner, /callOwnerFunction\("document_review", body\)/);
  assert.match(owner, /setProblem\(decideError\(err\)\)/);
  assert.doesNotMatch(owner, /note: status === "rejected" \? note : ""/, "the old request without checks is gone");
});

test("the reject reason shows its length rule on screen, tied to the box", () => {
  const owner = src("wizard/OwnerStep.jsx");
  // the reason box is the kit Input since step 2 moved to the shadcn UI Kit (14 Dec 2026)
  const input = owner.match(/<Input value=\{note\}[\s\S]*?\/>/)?.[0] ?? "";
  assert.match(input, /aria-describedby=\{`reject-hint-\$\{doc\.id\}`\}/);
  assert.match(owner, /<p id=\{`reject-hint-\$\{doc\.id\}`\} className="wiz-hint wiz-doc-reject-hint">10 to 500 characters\. The owner sees it\.<\/p>/);
});

test("a review refused because someone decided first reloads the documents and closes the controls (#182 4794560474)", () => {
  const owner = src("wizard/OwnerStep.jsx");
  assert.match(owner, /import \{ CHECKS, checksComplete, decideError, listOutdated \} from "\.\.\/admin\/verification\.js";/);
  assert.match(owner, /if \(listOutdated\(err\)\) \{\n\s+setRejecting\(null\);\n\s+setVerifying\(null\);\n\s+setChecks\(\{\}\);\n\s+setNote\(""\);\n\s+await onRefresh\?\.\(\)/);
  const wiz = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(wiz, /<DocumentsSection [^>]*onRefresh=\{refreshDocuments\}/);
  assert.match(wiz, /async function refreshDocuments\(\) \{\n\s+const data = await callOwnerFunction\("setup_load", \{ businessId \}\);/);
});
