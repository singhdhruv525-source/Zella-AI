import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fallbackSaved } from "../src/wizard/fallback.js";
import { finishBlockers } from "../src/wizard/groups.js";

// CodeAnt on #828: finishing needs the fallback number (REQ-BIL-34; finishSetup refuses without it), but Review and
// Finish didn't say so, so Finish could be pressed and then refused. Phone and integrations stays optional otherwise.
const withFallback = (fallbackNumber, phone = {}) => ({ integrations: { fallbackNumber, phone: { mode: "new_number", existingNumber: "", ...phone } } });

test("a fallback number counts as saved only in E.164, and never as the line that forwards", () => {
  assert.equal(fallbackSaved(withFallback("+14155550142").integrations), true);
  assert.equal(fallbackSaved(withFallback("").integrations), false);
  assert.equal(fallbackSaved(withFallback("?415555").integrations), false);
  assert.equal(fallbackSaved(withFallback("+14155550142", { mode: "call_forwarding", existingNumber: "+14155550142" }).integrations), false);
  assert.equal(fallbackSaved(withFallback("+14155550142", { mode: "call_forwarding", existingNumber: "+14155550199" }).integrations), true);
});

test("Review lists the fallback number as required, with the step's own words", () => {
  const src = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(src, /import \{ fallbackSaved \} from "\.\/fallback\.js";/);
  assert.match(src, /\{ key: "integrations", title: "Fallback number", ok: fallbackSaved\(setup\.integrations\), required: true,/);
  assert.match(src, /Not saved\. Where calls go when the AI receptionist can't take them \(Phone and integrations\)/);
});

test("Finish says to save the fallback number, and takes the admin to Phone and integrations", () => {
  const ok = { ownerEmail: "owner@example.com", docsReady: true, dirty: false, planStatus: { state: "ok", saved: true }, fallback: true };
  assert.deepEqual(finishBlockers(ok), []);
  assert.deepEqual(finishBlockers({ ...ok, fallback: false }), [{ text: "Save the fallback number.", step: "integrations" }]);
  const wiz = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(wiz, /import \{ fallbackSaved \} from "\.\/wizard\/fallback\.js";/);
  assert.match(wiz, /finishBlockers\(\{ ownerEmail: persisted\.owner\.email, docsReady, dirty, planStatus, fallback: fallbackSaved\(persisted\.integrations\) \}\)/);
});

// CodeAnt on #828: a rejected document is never shown as done (agreedRows puts ok before failed), even though no
// document is needed to finish (D-296)
test("Review's documents row isn't done while an uploaded document is rejected", () => {
  const src = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(src, /const rejected = docs\.some\(\(d\) => d\.doc\?\.status === "rejected"\);/);
  assert.match(src, /\{ key: "owner", title: "Verification documents", ok: !rejected, required: false,\s+failed: rejected,/);
});

// CodeAnt nitpick on #837 (setupData.js ~264): a rejected document made Review say the documents wait for review. Review
// says which: rejected, waiting for review, or verified
test("Review says a rejected document is rejected, not waiting for review", async () => {
  const { documentState } = await import("../src/wizard/ownerDocs.js");
  const doc = (status) => ({ doc: { status } });
  assert.equal(documentState([]), "verified");
  assert.equal(documentState([doc("verified")]), "verified");
  assert.equal(documentState([doc("pending_review"), doc("verified")]), "waiting");
  assert.equal(documentState([doc("pending_review"), doc("rejected")]), "rejected");
  const review = readFileSync(new URL("../src/wizard/ReviewStep.jsx", import.meta.url), "utf8");
  assert.match(review, /const \{ documents: docState \} = reviewRows\(/);
  assert.match(review, /docState === "rejected" && <>A document was <strong>rejected<\/strong>: upload a new one on the Owner step\. <\/>/);
  assert.match(review, /docState === "waiting" && <>The documents stay <strong>waiting for review<\/strong> until an admin marks them verified\. <\/>/);
  assert.doesNotMatch(review, /!verified &&/);
});
