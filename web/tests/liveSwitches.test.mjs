// Live switches are described to admins in words; the setting key is only a tooltip (UI-21).
import test from "node:test";
import assert from "node:assert/strict";
import { LIVE_SWITCHES, offAllowed, offNotice, offSentence, switchHint, switchText } from "../src/copy/liveSwitches.js";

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

// review 6182355085: OFF stays available while an activation request waits, so it can cancel it
test("Turn off shows for a switch that is on, or off with a request waiting to turn it on", () => {
  const waiting = new Set(["email_live:"]);
  assert.equal(offAllowed({ key: "sms_live", on: true }, true, waiting), true);
  assert.equal(offAllowed({ key: "email_live", on: false }, true, waiting), true);
  assert.equal(offAllowed({ key: "calls_live", on: false }, true, waiting), false);
  assert.equal(offAllowed({ key: "sms_live", on: true }, false, waiting), false);
});

test("what a switch off did, in words: a cancelled request is said, never \"nothing changed\"", () => {
  assert.equal(offNotice({ changed: false, requests_cancelled: 1 }, null, "email_live"), "It was already off. The waiting request to turn it on was cancelled.");
  assert.equal(offNotice({ changed: false, requests_cancelled: 0 }, null, "email_live"), "It was already off. Nothing changed.");
  assert.equal(offNotice({ changed: false, requests_cancelled: 1 }, "b1", "full_service"), "It was already in message only. The waiting request to return it to full service was cancelled.");
  assert.equal(offNotice({ changed: true, requests_cancelled: 0 }, "b1", "full_service"), "The business is in message only now.");
  assert.equal(offNotice({ changed: true, requests_cancelled: 1 }, null, "sms_live"), "Texts are in test mode now. The waiting request to turn it on was cancelled.");
});

// review 6182355085: the AI model page and the role editor (source checks: the screens use these rules)
import { readFileSync } from "node:fs";
const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
test("Live switches uses offAllowed and offNotice", () => {
  const ls = src("admin/LiveSwitches.jsx");
  assert.match(ls, /offAllowed\(s, d\.can_turn_off, waiting\)/);
  assert.match(ls, /done\(offNotice\(r, dialog\.businessId, dialog\.key\)\)/);
});
test("the AI model page: a missing requests list is unavailable, an unknown decision is not a rejection, a change refreshes the providers", () => {
  const ai = src("admin/AiModelGate.jsx");
  assert.match(ai, /listOrNull\(d, "requests"\)/);
  assert.match(ai, /done\(aiDecideOutcome\(r\)\)/);
  assert.match(ai, /onChanged\?\.\(\)/);
  assert.match(src("settings/AdminPanels.jsx"), /<AiModelGate onChanged=\{state\.reload\} \/>/);
});
test("the role editor never asks from a stale or empty form", () => {
  const ap = src("settings/AdminPanels.jsx");
  const confirm = ap.slice(ap.indexOf('title="Ask to change role permissions"'), ap.indexOf("for (const r of changed)"));
  assert.match(confirm, /if \(stale\) throw/);
  assert.match(confirm, /if \(!changed\.length\) throw/);
});
test("a long business name wraps in a switch row", () => {
  assert.match(src("admin/spaces/spaces.css"), /\.sp-switch-text strong[^{]*\{[^}]*overflow-wrap: anywhere/);
});
