// A report whose requests answer out of order keeps the newest (review of PR #191, ReportsTab).
import test from "node:test";
import assert from "node:assert/strict";
import { latestOnly } from "../src/lib/latest.js";

const deferred = () => { let resolve; const promise = new Promise((r) => { resolve = r; }); return { promise, resolve }; };

test("the device-zone answer that arrives after the profile-zone answer is dropped", async () => {
  const seq = latestOnly();
  const shown = [];
  const load = async (p) => { const t = seq.ticket(); const v = await p; if (seq.isLatest(t)) shown.push(v); };
  const device = deferred(), profile = deferred();
  const a = load(device.promise), b = load(profile.promise);
  profile.resolve("profile zone");
  await b;
  device.resolve("device zone");
  await a;
  assert.deepEqual(shown, ["profile zone"]);
});

test("in order, each answer is shown", async () => {
  const seq = latestOnly();
  const t1 = seq.ticket();
  assert.equal(seq.isLatest(t1), true);
  const t2 = seq.ticket();
  assert.equal(seq.isLatest(t1), false);
  assert.equal(seq.isLatest(t2), true);
});
