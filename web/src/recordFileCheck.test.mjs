// checkOutcome: what the person adding a file is told after the content check.
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkOutcome } from "./recordFileCheck.js";

const refused = (status, body) => ({ error: { context: { status, json: async () => body } } });

test("over the check limit (429 rate_limited): told to wait a minute, not to check again now", async () => {
  const r = await checkOutcome(refused(429, { ok: false, error: "rate_limited", message: "x" }), "a.png");
  assert.equal(r.state, "waiting");
  assert.match(r.message, /wait a minute/i);
  assert.doesNotMatch(r.message, /[–—]/);
});
test("ready, rejected and removed answers keep their meaning", async () => {
  assert.equal((await checkOutcome({ data: { ok: true, status: "ready" } }, "a.png")).state, "ready");
  assert.equal((await checkOutcome({ data: { ok: false, status: "removed" } }, "a.png")).state, "rejected");
  assert.equal((await checkOutcome(refused(422, { ok: false, status: "rejected", reason: "not a real image" }), "a.png")).state, "rejected");
});
