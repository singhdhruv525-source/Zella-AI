// Admin number dialogs (Settings > Phone number management, Voice & numbers > Numbers): moving a number that belongs to
// another business needs a transfer reason of 10 to 300 characters, sent as transferReason (zella_admin_number_assign,
// TRANSFER_REASON_REQUIRED). PR #169 review of 3 Dec 2026.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("a transfer reason is asked for when the number belongs to another business", async () => {
  const { transferNeeded } = await import("../src/admin/numberTransfer.js");
  const initial = { id: "n1", e164: "+15555550100", businessId: "a" };
  assert.equal(transferNeeded(initial, { ...initial }), false);
  assert.equal(transferNeeded(initial, { ...initial, label: "Front" }), false);
  assert.equal(transferNeeded(initial, { ...initial, businessId: "b" }), true);
  assert.equal(transferNeeded(initial, { ...initial, businessId: "" }), false);
  const fresh = { e164: "", businessId: "" };
  const rows = [{ e164: "+15555550100", business_id: "a" }];
  assert.equal(transferNeeded(fresh, { e164: "+1 (555) 555-0100", businessId: "b" }, rows), true);
  assert.equal(transferNeeded(fresh, { e164: "+15555550100", businessId: "a" }, rows), false);
  assert.equal(transferNeeded(fresh, { e164: "+15555550199", businessId: "b" }, rows), false);
  // the server said so (a number this page didn't list)
  assert.equal(transferNeeded(fresh, { e164: "+15555550199", businessId: "b" }, [], true), true);
});

test("the transfer reason is 10 to 300 characters and goes out as transferReason only for a transfer", async () => {
  const { transferProblem, assignFields } = await import("../src/admin/numberTransfer.js");
  assert.match(transferProblem("too short"), /10 to 300 characters/);
  assert.match(transferProblem("x".repeat(301)), /10 to 300 characters/);
  assert.equal(transferProblem("  Both owners asked by email  "), "");
  const edit = { id: "n1", e164: "+15555550100", businessId: "b", vapiPhoneNumberId: "", label: "" };
  assert.deepEqual(assignFields(edit, "Owner asked", "  Both owners asked by email  ", true),
    { ...edit, reason: "Owner asked", transferReason: "Both owners asked by email", expectedBusinessId: null });   // owner decision 4 Dec 2026
  assert.deepEqual(assignFields(edit, "Owner asked", "ignored", false), { ...edit, reason: "Owner asked" });
});

test("both admin number dialogs show the transfer reason and send it", () => {
  for (const f of ["settings/AdminPanels.jsx", "admin/VoiceNumbersPage.jsx"]) {
    const s = src(f);
    assert.match(s, /from "\.\.\/admin\/numberTransfer(\.js)?"|from "\.\/numberTransfer(\.js)?"/, f);
    assert.match(s, /assignFields\(/, f);
    assert.match(s, /transferProblem\(/, f);
    assert.match(s, /Transfer reason/, f);
    assert.match(s, /TRANSFER_REASON_REQUIRED/, f);
    assert.doesNotMatch(s, /callOwnerFunction\("number_assign", \{ \.\.\.edit, e164: edit\.e164\.replace\(\/\[\\s\(\)-\]\/g, ""\), reason \}\)|call\("number_assign", \{ \.\.\.edit, reason \}\)/, f);
  }
});

// owner decision 4 Dec 2026: a transfer names the business the page showed as the current owner (STALE if it moved)
test("a transfer sends the owner the page showed; the admin dialogs find it from the row, the list, or a lookup", async () => {
  const { assignFields, expectedOwner } = await import("../src/admin/numberTransfer.js");
  const edit = { id: "n1", e164: "+15555550100", businessId: "b", vapiPhoneNumberId: "", label: "" };
  assert.deepEqual(assignFields(edit, "Owner asked", "Both owners asked by email", true, "a"),
    { ...edit, reason: "Owner asked", transferReason: "Both owners asked by email", expectedBusinessId: "a" });
  assert.deepEqual(assignFields(edit, "Owner asked", "x", false, "a"), { ...edit, reason: "Owner asked" });
  assert.equal(expectedOwner({ id: "n1", businessId: "a" }, edit, []), "a");                       // a reassign: the row's business
  assert.equal(expectedOwner({}, { e164: "+1 555 555 0100", businessId: "b" }, [{ e164: "+15555550100", business_id: "a" }]), "a");
  assert.equal(expectedOwner({}, { e164: "+15555550199", businessId: "b" }, [], { business_id: "c" }), "c");   // the lookup
  assert.equal(expectedOwner({}, { e164: "+15555550199", businessId: "b" }, []), null);
  for (const f of ["settings/AdminPanels.jsx", "admin/VoiceNumbersPage.jsx"]) assert.match(src(f), /expectedOwner\(/, f);
  assert.match(src("admin/VoiceNumbersPage.jsx"), /rpc\("zella_admin_numbers", \{ p_q: e164, p_status: null, p_business: null, p_limit: 5, p_offset: 0 \}\)/);
  assert.match(src("business/NumbersManage.jsx"), /expectedBusinessId: found\.business_id/);
});
