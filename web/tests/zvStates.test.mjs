// StateView's state names (components/zv/states.js). A state it doesn't know is shown as an error, never as "nothing
// here", so a failed load can't read as an empty list (UX-1, review of PR #800).
import test from "node:test";
import assert from "node:assert/strict";
import { stateKind } from "../src/components/zv/states.js";

test("known states keep their own look", () => {
  for (const s of ["loading", "empty", "error", "stale", "denied"]) assert.equal(stateKind(s), s);
});
test("an unknown state is an error, never empty", () => {
  for (const s of ["failed", "refused", "eror", undefined, null, ""]) assert.equal(stateKind(s), "error", String(s));
});

// CodeAnt on PR #800: pages read load state from useServerPages / useRefreshable ("ok", "failed"). The table shows rows
// for ok and stale, an error for failed, never rows hidden or a failure drawn as empty.
import { rowsState, joinIds } from "../src/components/zv/states.js";
test("the table understands the app's own load states", () => {
  assert.equal(rowsState("ok"), "ready");
  assert.equal(rowsState("ready"), "ready");
  assert.equal(rowsState("stale"), "stale");
  assert.equal(rowsState("failed"), "error");
  assert.equal(rowsState("loading"), "loading");
  assert.equal(rowsState("whatever"), "error");
});
test("a field keeps the descriptions its control already had", () => {
  assert.equal(joinIds("outside-help", "f-hint", undefined, "f-error"), "outside-help f-hint f-error");
  assert.equal(joinIds(undefined, "", null), undefined);
  assert.equal(joinIds("a b", "b"), "a b", "no id twice");
});
