// CodeAnt on #871 (20 Dec): a sender change needs a reason (owner-provision-business senderSettingSave), so Settings'
// old SMS and Email configuration pages no longer edit the sender without one: they open the Providers page's
// sender card, which asks for the reason.
//   cd web && node --test tests/senderLegacyEditors.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const panels = readFileSync(new URL("../src/settings/AdminPanels.jsx", import.meta.url), "utf8");

test("no Settings editor saves a sender key without a reason", () => {
  assert.doesNotMatch(panels, /keyName="sms_from_number"/);
  assert.doesNotMatch(panels, /keyName="email_from_address"/);
  // both pages point to the sender card on the Providers page instead
  assert.match(panels, /navigate\(providerPath\("telnyx"\)\)/);
  assert.match(panels, /navigate\(providerPath\("resend"\)\)/);
});
