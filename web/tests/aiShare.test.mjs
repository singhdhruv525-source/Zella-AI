// The AI receptionists' share of calls (admin/overview/aiShare.js), shown on the Overview's ring and its number card.
// CodeAnt on #802: calls and AI calls are separate reads, so an AI call between them can make the share pass 100%.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { aiSharePct } from "../src/admin/overview/aiShare.js";

test("the share is a whole percent, never over 100, and unknown without both counts", () => {
  assert.equal(aiSharePct(200, 50), 25);
  assert.equal(aiSharePct(100, 103), 100);
  assert.equal(aiSharePct(0, 0), null);
  assert.equal(aiSharePct(undefined, 5), null);
  assert.equal(aiSharePct(10, null), null);
  // CodeAnt on #802: calls read 0 while the separate AI read already counts some: every call counted was the AI's
  assert.equal(aiSharePct(0, 2), 100);
});

test("the ring and the number card both use it", () => {
  const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  assert.match(src("admin/overview/AiShareCard.jsx"), /aiSharePct\(calls, aiCalls\)/);
  assert.match(src("OwnerOverview.jsx"), /aiSharePct\(calls, aiCalls\)/);
  for (const f of ["admin/overview/AiShareCard.jsx", "OwnerOverview.jsx"]) assert.doesNotMatch(src(f), /Math\.round\(\(100 \* aiCalls\)/, f);
});
