import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/admin/ApprovalPopup.jsx", import.meta.url), "utf8");

// CodeAnt on #822: a reread every 2 minutes or on focus can't change which request an open confirm decides
test("the confirm keeps the request it was opened for, and decides that one", () => {
  assert.match(src, /setConfirm\(\{ approve: false, card \}\)/);
  // Approve keeps the same request, with a number order's full number added (orderConfirm.js)
  assert.match(src, /setConfirm\(\{ approve: true, card: await withOrderNumber\(card, callOwnerFunction\) \}\)/);
  assert.match(src, /onConfirm=\{\(v\) => decide\(confirm\.card, confirm\.approve, v\)\}/);
  assert.match(src, /const decide = async \(c, approve, \{ reason, word \}\) => \{/);
  assert.match(src, /const body = \{ id: c\.id, approve, reason \};/);
  assert.match(src, /callOwnerFunction\(c\.decide, body\)/);
  assert.doesNotMatch(src, /title=\{confirm\.approve \? `Approve: \$\{card\.title\}`/);
  // the confirm stays open even if a reread no longer lists the request
  assert.match(src, /if \(!item && !confirm\) return toastNode;/);
});

// CodeAnt on #822: a decided request doesn't pop up again while the reread runs, or if it fails
test("a decided request leaves the popup at once", () => {
  assert.match(src, /setItems\(\(xs\) => \(xs \?\? \[\]\)\.filter\(\(x\) => x\?\.id !== c\.id\)\);/);
});

// CodeAnt on #822: on a short screen or with large text, Approve, Decline and Later stay reachable
test("the popup fits the screen's height and scrolls, as the Overview tab's dialog does", () => {
  assert.match(src, /<DialogContent className="tw:max-h-\[90vh\] tw:overflow-y-auto" aria-describedby="approval-popup-why">/);
});

// CodeAnt on #822 (20 Dec): the popup's confirm says what approving does, with the same rows as Today's confirm
test("the confirm states the consequence: a switch stays off until the other owner approves; a move waits 24 hours", async () => {
  const { confirmRows } = await import("../src/admin/approvalPopup.js");
  const sw = { asked: "Asked by Sam.", decide: "live_switch_decide" };
  assert.deepEqual(confirmRows(sw, true), [["person", "Asked by Sam."],
    ["group", "Switching on needs the two Zella Voice owners. If the other owner hasn't approved yet, yours is recorded and it stays off until they do"]]);
  const mv = { asked: "Asked by Sam.", decide: "number_move_decide", e164: "+15550100000" };
  assert.deepEqual(confirmRows(mv, true), [["person", "Asked by Sam."], ["call", "The number: +15550100000"],
    ["schedule", "After approval the move waits for the 24 hour hold before anyone can complete it"]]);
  // declining has no consequence row
  assert.deepEqual(confirmRows(mv, false), [["person", "Asked by Sam."], ["call", "The number: +15550100000"]]);
  // the popup and Today use the one list
  assert.match(src, /what=\{confirmRows\(confirm\.card, confirm\.approve\)\}/);
  const today = readFileSync(new URL("../src/admin/aiphone/TodayView.jsx", import.meta.url), "utf8");
  assert.match(today, /what=\{confirmRows\(dialog\.card, dialog\.approve\)\}/);
});
