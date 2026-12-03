// Live switches are described to admins in words; the setting key is only a tooltip (UI-21).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { LIVE_SWITCHES, offSentence, switchHint, switchText } from "../src/copy/liveSwitches.js";

test("each live switch reads as words, on and off", () => {
  assert.equal(switchText("sms_live", false), "Texts are in test mode");
  assert.equal(switchText("email_live", true), "Emails are live");
  assert.equal(switchText("calls_live", false), "Outbound AI calls are off");
  assert.equal(switchText("provider_checks_live", false), "Provider checks are off");
  for (const key of Object.keys(LIVE_SWITCHES)) {
    for (const on of [true, false]) {
      const text = switchText(key, on);
      assert.doesNotMatch(text, /_|[A-Za-z]-[A-Za-z]|[—–]/, `${key} ${on} has no key or dash`);
    }
  }
});

test("an unknown switch still reads as words", () => {
  assert.equal(switchText("calendar_sync_live", true), "Calendar sync is on");
});

test("switches that are off, as one sentence", () => {
  assert.equal(offSentence(["sms_live"]), "Texts are in test mode.");
  assert.equal(offSentence(["sms_live", "email_live"]), "Texts and emails are in test mode.");
  assert.equal(offSentence([]), "");
});

test("the tooltip names the setting", () => {
  assert.equal(switchHint("sms_live"), "Setting sms_live");
});

test("the invitation email switch reads as words", () => {
  assert.equal(switchText("auth_invite_emails_live", false), "Invitation emails are in test mode");
  assert.equal(switchText("auth_invite_emails_live", true), "Invitation emails are live");
});

// owner decision 3 Dec 2026 (PR #169 review): a Zella Voice owner switches invitation emails on or off in Settings,
// Email; it starts off and turning it on is confirmed by typing ON
test("Settings, Email: the invitation email switch is shown, owner only, and turning it on is confirmed", () => {
  const panels = readFileSync(new URL("../src/settings/AdminPanels.jsx", import.meta.url), "utf8");
  assert.match(panels, /function InviteEmailsSwitch\(\{ me \}\)/);
  assert.match(panels, /call\("platform_setting_save", \{ key: "auth_invite_emails_live", value: next \}\)/);
  assert.match(panels, /word=\{next \? "ON" : undefined\}/);
  assert.match(panels, /disabled=\{!owner\}/);
  assert.match(panels, /<InviteEmailsSwitch me=\{me\} \/>/);
});

test("the invitation email switch is only shown on or off from a real true or false; anything else is not available", async () => {
  const { switchValue } = await import("../src/copy/liveSwitches.js");
  assert.equal(switchValue({ value: true }), true);
  assert.equal(switchValue({ value: false }), false);
  for (const bad of [undefined, null, {}, { value: "true" }, { value: 1 }, { value: null }]) assert.equal(switchValue(bad), null, JSON.stringify(bad));
  const panels = readFileSync(new URL("../src/settings/AdminPanels.jsx", import.meta.url), "utf8");
  assert.match(panels, /const on = switchValue\(row\);/);
  assert.match(panels, /on === null \? <NotAvailable|on === null &&/);
  assert.match(panels, /disabled=\{!owner \|\| on === null\}/);
});
