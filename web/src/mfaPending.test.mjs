import { test } from "node:test";
import assert from "node:assert/strict";
import { pendingFactorAction } from "./mfaPending.js";

// An admin's new authenticator waits in this browser's list until the server confirms its audit entry. Only a
// verified authenticator can be confirmed (owner-provision-business me_mfa_added answers 404 otherwise), so an id
// whose authenticator was never verified, or is gone, must leave the list instead of being retried for ever.
const F = "11111111-1111-1111-1111-111111111111";
test("a verified authenticator whose confirmation was lost is recorded", () => {
  assert.equal(pendingFactorAction(F, [{ id: F, status: "verified" }]), "record");
});
test("an abandoned authenticator that was never verified leaves the list", () => {
  assert.equal(pendingFactorAction(F, [{ id: F, status: "unverified" }]), "drop");
});
test("an authenticator that is gone (removed when set up started again) leaves the list", () => {
  assert.equal(pendingFactorAction(F, [{ id: "22222222-2222-2222-2222-222222222222", status: "verified" }]), "drop");
  assert.equal(pendingFactorAction(F, []), "drop");
});
test("when the account's authenticators can't be read, the id stays listed", () => {
  for (const list of [null, undefined, "x", {}]) assert.equal(pendingFactorAction(F, list), "keep");
});
