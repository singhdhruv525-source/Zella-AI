// The Spanish wording counsel approved beside the English one on the Recording policy panel (owner, 14 Dec 2026,
// "Yes spanish as well"; web/src/settings/panels/recordingWording.js, sql/zella_recording_per_plan.sql).
import { test } from "node:test";
import assert from "node:assert/strict";
import { disclosureFacts, legalDialog, legalPayload, hasSpanish } from "../src/settings/panels/recordingWording.js";

const both = { legal_approved: true, disclosure: "This call may be recorded.", disclosure_es: "Esta llamada puede ser grabada." };

test("both wordings are shown, each as saved", () => {
  assert.deepEqual(disclosureFacts(both), [
    ["What English callers hear when recording is on", "\"This call may be recorded.\""],
    ["What Spanish callers hear when recording is on", "\"Esta llamada puede ser grabada.\""],
  ]);
});

test("no Spanish wording says plainly what that means", () => {
  const [, es] = disclosureFacts({ ...both, disclosure_es: "" });
  assert.equal(es[1], "Not set yet. A business whose AI receptionist speaks Spanish doesn't record until legal provides it.");
});

test("before the database has the Spanish setting, only the English line is shown and nothing Spanish is sent", () => {
  const p = { legal_approved: false, disclosure: "" };
  assert.equal(hasSpanish(p), false);
  assert.deepEqual(disclosureFacts(p).map((r) => r[0]), ["What callers hear when recording is on"]);
  const d = legalDialog(p, true);
  assert.equal("disclosureEs" in legalPayload(d, p, "Counsel"), false);
});

test("approval sends both wordings with the same typed word", () => {
  const d = { ...legalDialog(both, true), disclosure: "Recorded.", disclosureEs: "Grabada." };
  assert.deepEqual(legalPayload(d, both, "Counsel"), { approved: true, disclosure: "Recorded.", disclosureEs: "Grabada.", reason: "Counsel", confirm: "APPROVED" });
});

test("a withdrawal keeps both saved wordings", () => {
  assert.deepEqual(legalPayload(legalDialog(both, false), both, "Withdrawn"),
    { approved: false, disclosure: both.disclosure, disclosureEs: both.disclosure_es, reason: "Withdrawn", confirm: "APPROVED" });
});

test("the phone assistant line says calls follow the policy once the database says so", async () => {
  const { phoneAssistantLine } = await import("../src/settings/panels/recordingWording.js");
  assert.equal(phoneAssistantLine({ live_call_path: true }),
    "Calls follow this policy. A call is recorded, and its transcript kept, only with legal approval, a plan that includes call recording, the business's own choice, and approved wording for every language its AI receptionist speaks. A caller who asks not to be recorded has nothing of that call kept by Zella Voice; the copy at the voice provider is deleted once provider deletion is switched on.");
  assert.match(phoneAssistantLine({ live_call_path: false }), /^Doesn't read this policy yet\./);
});
