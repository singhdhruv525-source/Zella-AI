// CodeAnt on #919, round 2: the voice-sample refusals each have their own words; the Teach step saves of one section run
// one after the other, so an older save never lands after a newer one; nothing typed while leaving is lost.
import { test } from "node:test";
import assert from "node:assert/strict";
import { sampleRefusal } from "../src/settings/voiceChoices.js";
import { answerToAction, noteText } from "../src/settings/voicePlayback.js";
import { saveQueue } from "../src/signup/signupModel.js";

test("refusals: the custom day limit, the custom minute limit and the other limits are told apart", () => {
  assert.equal(sampleRefusal({ error: "rate_limited", limit: "custom_day" }), "custom_limit");
  assert.equal(sampleRefusal({ error: "rate_limited", limit: "custom_minute" }), "custom_minute");
  assert.equal(sampleRefusal({ error: "rate_limited", limit: "samples" }), "too_many");
  assert.equal(sampleRefusal({ error: "rate_limited" }), "too_many");
  assert.equal(sampleRefusal({ error: "custom_limit" }), "custom_limit");
  assert.equal(sampleRefusal({ error: "try_again" }), null);
  assert.equal(sampleRefusal(null), null);
  for (const kind of ["custom_limit", "custom_minute", "too_many"]) {
    assert.equal(answerToAction("v1", { ok: false, error: kind }, null).kind, kind);
  }
  assert.match(noteText("custom_minute"), /a minute/);
  assert.match(noteText("too_many"), /Wait a minute/);
  assert.notEqual(noteText("too_many"), noteText("custom_limit"));
});

test("saves of one section run in order: the confirm save always lands after a pending debounced save", async () => {
  const q = saveQueue();
  const landed = [];
  const slow = (v, ms) => () => new Promise((r) => setTimeout(() => { landed.push(v); r(v); }, ms));
  const a = q.run("services", slow("draft", 30));     // the debounced save, slow
  const b = q.run("services", slow("confirmed", 1));  // the confirm save, fast, asked for later
  await Promise.all([a, b]);
  assert.deepEqual(landed, ["draft", "confirmed"]);
  // another section is not held up by this one
  const c = q.run("hours", slow("hours", 1));
  await c;
  assert.equal(await q.idle(), undefined);
});

test("a refused save is reported and the next one still runs", async () => {
  const q = saveQueue();
  const bad = q.run("services", () => Promise.reject(new Error("NO")));
  await assert.rejects(bad, /NO/);
  const good = await q.run("services", () => Promise.resolve("ok"));
  assert.equal(good, "ok");
});

test("leaving waits for every queued save, including one asked for while leaving", async () => {
  const q = saveQueue();
  const landed = [];
  q.run("services", () => new Promise((r) => setTimeout(() => { landed.push("first"); r(); }, 20)));
  const leaving = q.idle();
  q.run("services", () => new Promise((r) => setTimeout(() => { landed.push("typed while leaving"); r(); }, 5)));
  await leaving;
  assert.deepEqual(landed, ["first", "typed while leaving"]);
});

test("the Teach step queues its saves per section and locks the parts while leaving", async () => {
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/signup/SignupTeach.jsx", import.meta.url), "utf8");
  assert.match(src, /saveQueue\(\)/);
  assert.match(src, /queue\.current\.run\(section\.key/);
  assert.match(src, /await queue\.current\.idle\(\)/);
  assert.match(src, /<fieldset disabled=\{locked\}/);
  assert.match(src, /locked=\{busy\}/);
  assert.doesNotMatch(src, /Promise\.all\(\[\.\.\.pending\.current\]\)/);
});
