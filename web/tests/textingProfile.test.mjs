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
