// D-273 (owner, 9 Dec 2026): "Keep my account" never fails. When an old phone number conflict means the freeze can't
// be lifted, zella_business_deletion_cancel answers kept_paused: true and the owner is told the account is kept but
// stays paused until the conflict is fixed, and that the Zella Voice team was alerted (the database raised the alert).
// Nothing more is promised (NN-11); the Keep my account dialog itself is unchanged.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { keptPausedNote, KEPT_PAUSED } from "../src/settings/deletionCancel.js";

test("kept_paused true: the owner's banner words", () => {
  assert.equal(KEPT_PAUSED, "Your account is kept, but it stays paused until a phone number conflict is fixed. The Zella Voice team has been alerted.");
  assert.equal(keptPausedNote({ id: "r1", status: "cancelled", kept_paused: true }), KEPT_PAUSED);
});

test("no banner otherwise (lifted, an older server without the field, or no answer)", () => {
  for (const r of [{ status: "cancelled", kept_paused: false }, { status: "cancelled" }, null, undefined, { kept_paused: "true" }]) {
    assert.equal(keptPausedNote(r), null, JSON.stringify(r));
  }
});

test("DeleteAccount shows it after the cancel, and the dialog keeps its words", () => {
  const src = readFileSync(new URL("../src/settings/DeleteAccount.jsx", import.meta.url), "utf8");
  assert.match(src, /keptPausedNote\(await rpc\("zella_business_deletion_cancel"/);
  assert.match(src, /\{kept && <Banner tone="warn">\{kept\}<\/Banner>\}/);
  assert.match(src, /The account stays, and if it was frozen it starts working again\./);
});
