import { test } from "node:test";
import assert from "node:assert/strict";
import { textingProfileView } from "../src/business/textingProfile.js";

test("no profile yet: says so, and offers to create it only to telephony.manage", () => {
  const v = textingProfileView({ status: "none" }, { manage: true });
  assert.equal(v.tone, "neutral"); assert.equal(v.word, "Not made yet"); assert.equal(v.action, "Create messaging profile");
  assert.equal(textingProfileView({ status: "none" }, { manage: false }).action, null);
});

test("ready: its own profile, US only, STOP and START replies naming the business; nothing to do", () => {
  const v = textingProfileView({ status: "ready" }, { manage: true });
  assert.equal(v.tone, "success"); assert.equal(v.word, "Ready"); assert.equal(v.action, null);
  assert.match(v.detail, /STOP/); assert.match(v.detail, /United States/);
});

test("failed: the reason in words and Try again; being made: no button (no double action)", () => {
  const f = textingProfileView({ status: "failed", error: "Telnyx refused the profile (422: bad request)" }, { manage: true });
  assert.equal(f.tone, "danger"); assert.equal(f.action, "Try again"); assert.match(f.detail, /Telnyx refused/);
  const c = textingProfileView({ status: "creating" }, { manage: true });
  assert.equal(c.word, "Being made"); assert.equal(c.action, null);
});

test("nothing readable is never shown as not made: it says it couldn't be checked", () => {
  const v = textingProfileView(null, { manage: true });
  assert.equal(v.word, "Couldn't check"); assert.equal(v.action, null); assert.equal(v.retry, true);
});

test("ready with numbers not on it yet: says how many, and offers to put them on (telephony.manage only)", () => {
  const v = textingProfileView({ status: "ready", numbers_on_profile: 0, numbers_active: 1 }, { manage: true });
  assert.equal(v.word, "Ready"); assert.match(v.numbers, /0 of 1/); assert.equal(v.action, "Put numbers on the profile");
  assert.equal(textingProfileView({ status: "ready", numbers_on_profile: 0, numbers_active: 1 }, { manage: false }).action, null);
  const all = textingProfileView({ status: "ready", numbers_on_profile: 1, numbers_active: 1 }, { manage: true });
  assert.match(all.numbers, /1 of 1/); assert.equal(all.action, null);
  assert.match(textingProfileView({ status: "ready", numbers_on_profile: 0, numbers_active: 0 }, { manage: true }).numbers, /No active number/);
});

test("a failed action says nothing was changed only when the server refused before sending (CodeAnt on #823)", async () => {
  const { failedText } = await import("../src/business/textingProfile.js");
  for (const status of [400, 403, 409]) assert.match(failedText(Object.assign(new Error("Number orders are switched off."), { status })), /Nothing was changed/);
  for (const e of [Object.assign(new Error("boom"), { status: 500 }), Object.assign(new Error("lost"), { status: 502 }), new Error("no status")]) {
    const t = failedText(e);
    assert.doesNotMatch(t, /Nothing was changed/); assert.match(t, /isn't known/); assert.match(t, /read again/);
  }
});

test("a profile stuck being made for over 5 minutes can be tried again; a younger one offers Check again (CodeAnt on #823)", () => {
  const now = Date.parse("2026-12-14T12:00:00Z");
  const old = textingProfileView({ status: "creating", updated_at: "2026-12-14T11:54:00Z" }, { manage: true, now });
  assert.equal(old.word, "Stopped"); assert.equal(old.action, "Try again");
  assert.equal(textingProfileView({ status: "creating", updated_at: "2026-12-14T11:54:00Z" }, { manage: false, now }).action, null);
  for (const p of [{ status: "creating", updated_at: "2026-12-14T11:57:00Z" }, { status: "creating" }]) {
    const v = textingProfileView(p, { manage: true, now });
    assert.equal(v.word, "Being made"); assert.equal(v.action, null); assert.equal(v.refresh, true);
  }
});
