// Owner decision, 4 Dec 2026: a business's export is its own. Zella Voice staff never open or download it, so the
// admin Data lifecycle panel offers no download and says so; the server has no download action (lifecycle_test.ts).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const panel = readFileSync(new URL("../src/settings/panels/BusinessExport.jsx", import.meta.url), "utf8");

test("Whole business export panel: no download, no links, and it says Zella Voice can't open the export", () => {
  assert.doesNotMatch(panel, /export_download/);
  assert.doesNotMatch(panel, />Download</);
  assert.doesNotMatch(panel, /href=\{l\.url\}/);
  assert.doesNotMatch(panel, /can be downloaded/i);
  assert.match(panel, /Zella Voice can't open or download it/);
});

test("a ready export is labelled Ready, never Ready to download (nobody here can download it)", async () => {
  const { exportState } = await import("../src/businessLifecycle.js");
  assert.deepEqual(exportState({ status: "ready" }), ["Ready", "success"]);
});

// What an export leaves out is said exactly as the worker does it today (sql/zella_business_export.sql drops
// transcript and summary in sensitive industries), and not as a permanent rule: the owner decided a business gets
// its own transcripts and summaries when its plan includes them, which is not built yet (CodeAnt, PR #258).
test("the card names both transcripts and summaries as left out for now, never as a permanent rule", () => {
  assert.match(panel, /in sensitive industries, call transcripts and call summaries are left out for now/);
  assert.doesNotMatch(panel, /call transcripts are never included/);
});

// D-88, D-175: nobody at Zella Voice asks for or approves an export, and the card doesn't promise the owner a screen that
// isn't there yet (UX-1)
test("the card has no request, approve or reject, and says asking isn't available yet", () => {
  assert.doesNotMatch(panel, /export_request|export_decide|>Approve<|>Reject<|Request export/);
  assert.match(panel, /Only the business's owner can ask for it, and it goes only to them\./);
  assert.match(panel, /Asking for one from the business's app isn't available yet\./);
});
