// Two way AI texting in the automations step (owner, 15 Dec 2026): what the card says and what the save sends come from
// the database's answer (contract v1), never from a price typed here.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { blockedLine, canSwitchOn, canUseSwitch, draftFrom, textingInput, textingTag, waitingFor } from "../src/wizard/aiTexting.js";

const base = { offer: "included", enabled: false, bookingsByText: true, regulated: false, platformLive: false, textingReady: { registrationApproved: false, numberActive: false } };

test("the badge: included, the add-on's price on the plan, added on, or not offered", () => {
  assert.deepEqual(textingTag(base, "Apex"), { tone: "success", text: "Included in Apex" });
  assert.deepEqual(textingTag({ ...base, offer: "addon", addonPriceMinor: 1900, addonActive: false }, "Core"), { tone: "neutral", text: "$19 a month on Core" });
  assert.deepEqual(textingTag({ ...base, offer: "addon", addonPriceMinor: 1900, addonActive: true }, "Nova"), { tone: "success", text: "Added on" });
  assert.equal(textingTag({ ...base, offer: "not_offered" }, "Core").text, "Not available on this plan");
  // Custom is set business by business (owner, 15 Dec 2026, contract v2)
  assert.deepEqual(textingTag(base, "Custom"), { tone: "success", text: "Included in this Custom plan" });
  assert.deepEqual(textingTag({ ...base, offer: "custom_not_included" }, "Custom"), { tone: "neutral", text: "Not in this Custom plan" });
  assert.equal(canSwitchOn({ ...base, offer: "custom_not_included" }), false);
  assert.equal(blockedLine({ ...base, offer: "custom_not_included" }, "Custom"), "Not in this business's Custom plan. Change the Custom plan to include it.");
});

test("it can be switched on only when the plan includes it or its add-on is active, and never for a regulated industry", () => {
  const live = { ...base, platformLive: true };
  assert.equal(canSwitchOn(live), true);
  assert.equal(canSwitchOn({ ...live, offer: "addon", addonActive: false }), false);
  assert.equal(canSwitchOn({ ...live, offer: "addon", addonActive: true }), true);
  assert.equal(canSwitchOn({ ...live, regulated: true }), false);
  assert.equal(canSwitchOn(null), false);
  assert.equal(blockedLine({ ...base, offer: "addon", addonPriceMinor: 1900, addonActive: false }, "Core"), "Not in Core. Add it for $19 a month on the Add ons step, or choose Apex, to switch it on.");
  assert.match(blockedLine({ ...base, regulated: true }, "Apex"), /Every text goes to the business's team/);
  assert.equal(blockedLine(base, "Apex"), null);
});

test("it says what it waits for: texting going live, then the registration and the number", () => {
  assert.equal(waitingFor(base), "live");
  assert.equal(waitingFor({ ...base, platformLive: true }), "ready");
  assert.equal(waitingFor({ ...base, platformLive: true, textingReady: { registrationApproved: true, numberActive: true } }), null);
});

test("the save sends only the three fields, only when something changed, and never on when it can't be", () => {
  assert.equal(textingInput(base, draftFrom(base)), null);
  assert.equal(textingInput(null, { enabled: true }), null);
  const live = { ...base, platformLive: true };
  assert.deepEqual(textingInput(live, { ...draftFrom(live), enabled: true, extra: 1 }), { enabled: true, bookingsByText: true });
  const core = { ...base, offer: "addon", addonActive: false };
  assert.equal(textingInput(core, { ...draftFrom(core), enabled: true }), null);
  assert.deepEqual(draftFrom({}), { enabled: false, bookingsByText: true });
  // no hourly reply limit (owner, 20 Dec 2026, D-32): never in the draft or the save, even if an old answer has it
  assert.equal("maxRepliesPerHour" in draftFrom({ maxRepliesPerHour: 3 }), false);
});

// CodeAnt on #846 (CreateBusinessWizard.jsx:579): a retry that saves clears the earlier refusal too, so the card never
// keeps saying it failed after the setting was saved
test("a texting save that works clears the card's earlier refusal", () => {
  const wizard = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(wizard, /aiTextingInfo\.current = await write\("setup_save_ai_texting", \{ businessId, input \}\);\s*setAiTexting\(null\);\s*setAiTextingRefused\(""\);/);
});

// CodeAnt on #846 (aiTexting.js:29): two way AI texting is never switched on and saved while Zella Voice texting isn't
// live, but a setting already saved on can still be switched off
test("not live: it can't be switched on or saved on; a setting already on can be switched off", () => {
  assert.equal(canSwitchOn(base), false);
  assert.equal(canUseSwitch(base, draftFrom(base)), false);
  assert.equal(textingInput(base, { ...draftFrom(base), enabled: true }), null);
  const on = { ...base, enabled: true };
  assert.equal(canUseSwitch(on, draftFrom(on)), true);
  assert.deepEqual(textingInput(on, { ...draftFrom(on), enabled: false }), { enabled: false, bookingsByText: true });
  // left on, nothing changes and nothing is sent
  assert.equal(textingInput(on, draftFrom(on)), null);
  const card = readFileSync(new URL("../src/wizard/AiTextingCard.jsx", import.meta.url), "utf8");
  assert.match(card, /disabled=\{!canUseSwitch\(info, value\)\}/);
  assert.match(card, /set\(\{ enabled: on && \(usable \|\| info\.enabled === true\) \}\)/);
});

test("the AI texting card has no hourly reply limit (owner, 20 Dec 2026, D-32)", async () => {
  const { readFileSync } = await import("node:fs");
  for (const f of ["../src/wizard/AiTextingCard.jsx", "../src/dev/KitAutomationsStep.jsx"]) {
    assert.doesNotMatch(readFileSync(new URL(f, import.meta.url), "utf8"), /replies an hour/, f);
  }
});

// CodeAnt on #846 (CreateBusinessWizard.jsx:159): Discard changes also throws away an unsaved AI texting change, so the
// step it opens isn't left with unsaved changes
test("discarding the step's changes also discards the AI texting draft", () => {
  const wizard = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  const discard = wizard.slice(wizard.indexOf("const discardAndLeave = () => {"), wizard.indexOf("const saveAndLeave = () => {"));
  assert.match(discard, /setSetup\(saved\);\s*setAiTexting\(null\);\s*setAiTextingRefused\(""\);/);
  // with no draft there is nothing left to save
  assert.equal(textingInput({ ...base, enabled: true }, null), null);
});
