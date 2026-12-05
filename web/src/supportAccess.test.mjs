import { test } from "node:test";
import assert from "node:assert/strict";
import { canEndSupportAccess, endedMessage, loadProblem, sortGrants, stateLabel, supportAccessError } from "./supportAccess.js";

// M14 "End it now" (D-93): owners and admins end Zella Voice support access. The words must never say it ended unless
// the server said it changed, and a failed load must never read as "no access".
test("owners and admins may end support access; nobody else is offered the button", () => {
  assert.equal(canEndSupportAccess("owner"), true);
  assert.equal(canEndSupportAccess("admin"), true);
  for (const r of ["manager", "staff", "viewer", "", null, undefined, "superuser"]) assert.equal(canEndSupportAccess(r), false);
});
test("open grants come first, then the newest", () => {
  const rows = [
    { id: "a", state: "closed", opened_at: "2026-12-04T10:00:00Z" },
    { id: "b", state: "open", opened_at: "2026-12-03T10:00:00Z" },
    { id: "c", state: "expired", opened_at: "2026-12-05T10:00:00Z" },
    { id: "d", state: "open", opened_at: "2026-12-04T12:00:00Z" },
  ];
  assert.deepEqual(sortGrants(rows).map((r) => r.id), ["d", "b", "c", "a"]);
  assert.deepEqual(sortGrants(null), []);
});
test("every state has a word (UX-14); an unknown state is never shown as open", () => {
  assert.equal(stateLabel("open"), "Open now");
  assert.equal(stateLabel("closed"), "Ended");
  assert.equal(stateLabel("expired"), "Ended by itself");
  assert.equal(stateLabel("weird"), "Unknown");
});
test("success words follow what the server changed (UX-2, NN-11)", () => {
  assert.equal(endedMessage({ changed: true }), "Support access ended. Zella Voice support can't see your account now.");
  assert.equal(endedMessage({ changed: false }), "Support access had already ended. Nothing changed.");
  assert.throws(() => endedMessage(null));
  assert.throws(() => endedMessage({}));
});
test("refusals say what happened and that nothing changed (UX-10)", () => {
  assert.match(supportAccessError({ message: "NOT_ALLOWED" }), /owner or admin.*Nothing changed/);
  assert.match(supportAccessError({ message: "MFA_REQUIRED" }), /authenticator app.*Nothing changed/);
  assert.match(supportAccessError({ message: "NOT_FOUND" }), /couldn't find.*Nothing changed/);
  assert.match(supportAccessError({ message: "Failed to fetch" }), /couldn't reach Zella Voice.*don't know whether support access ended/i);
});
test("a failed load is never an empty list", () => {
  assert.equal(loadProblem({ code: "PGRST202", message: "Could not find the function public.zella_support_access_list" }).kind, "not_applied");
  assert.equal(loadProblem({ message: "MFA_REQUIRED" }).kind, "mfa");
  assert.equal(loadProblem({ message: "NOT_ALLOWED" }).kind, "not_allowed");
  assert.equal(loadProblem({ message: "Failed to fetch" }).kind, "error");
  for (const p of [loadProblem({ code: "PGRST202" }), loadProblem({ message: "MFA_REQUIRED" }), loadProblem({ message: "x" })]) assert.ok(p.text.length > 10);
});
