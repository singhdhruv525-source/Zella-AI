import { test } from "node:test";
import assert from "node:assert/strict";
import { nextApproval, POPUP_KINDS } from "../src/admin/approvalPopup.js";

const item = (id, kind = "number_order", extra = {}) => ({ id, kind, can_decide: true, created_at: "2026-12-14T10:00:00Z", ...extra });

test("only requests this owner may decide pop up: never their own, never one they can't decide", () => {
  assert.equal(nextApproval([item("a", "number_order", { can_decide: false, mine: true })], []), null);
  assert.equal(nextApproval([item("a", "number_order", { can_decide: false })], []), null);
  assert.equal(nextApproval([item("a")], [])?.id, "a");
});

test("only kinds decided by a second owner pop up (number orders, number moves, switching on)", () => {
  assert.deepEqual([...POPUP_KINDS].sort(), ["number_move", "number_order", "switch_on"]);
  assert.equal(nextApproval([item("w", "wrong_fact"), item("s", "stop_ask"), item("r", "ai_rollout")], []), null);
  assert.equal(nextApproval([item("w", "wrong_fact"), item("m", "number_move")], [])?.id, "m");
});

test("Later keeps a request quiet for this sign in; the next one waiting pops up instead; oldest first", () => {
  const items = [item("new", "number_order", { created_at: "2026-12-14T12:00:00Z" }), item("old", "switch_on", { created_at: "2026-12-14T09:00:00Z" })];
  assert.equal(nextApproval(items, [])?.id, "old");
  assert.equal(nextApproval(items, ["old"])?.id, "new");
  assert.equal(nextApproval(items, ["old", "new"]), null);
});

test("nothing readable: nothing pops up", () => {
  assert.equal(nextApproval(null, []), null);
  assert.equal(nextApproval([null, {}, { kind: "number_order", can_decide: true }], []), null);   // no id: can't be decided
});
