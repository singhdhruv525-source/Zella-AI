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
