import { test } from "node:test";
import assert from "node:assert/strict";
import { emergencyCheckNotice } from "./emergencyPolicy.js";

// Settings > AI receptionist (UX-1, UX-10): when the server can't say how emergencies are handled, a notice box says what
// happened, that nothing changed, and offers Try again, which asks the server again. While it asks, the button says so
// and can't be pressed twice. Nothing is shown while the first answer is awaited or once the server has answered.

test("no notice while the server is first asked, or once it answered", () => {
  for (const policy of [null, "always", "setting"]) assert.equal(emergencyCheckNotice(policy, { checking: false, tries: 0 }), null, String(policy));
});

test("couldn't check: what happened, nothing changed, Try again", () => {
  const n = emergencyCheckNotice("unknown", { checking: false, tries: 0 });
  assert.equal(n.title, "Couldn't check how emergencies are handled");
  assert.match(n.text, /couldn't be checked right now/);
  assert.match(n.text, /Nothing was changed\./);
  assert.equal(n.button, "Try again");
  assert.equal(n.busy, false);
});

test("while asking again: the button says Checking and is busy", () => {
  const n = emergencyCheckNotice("unknown", { checking: true, tries: 1 });
  assert.equal(n.button, "Checking…");
  assert.equal(n.busy, true);
});

test("asked again and still unknown: says it was tried, and still offers Try again", () => {
  const n = emergencyCheckNotice("unknown", { checking: false, tries: 1 });
  assert.match(n.text, /Tried again just now/);
  assert.equal(n.button, "Try again");
  assert.equal(n.busy, false);
});

test("the words keep to the voice: no exclamation marks, no long dashes, no codes", () => {
  for (const s of [{ checking: false, tries: 0 }, { checking: true, tries: 1 }, { checking: false, tries: 2 }]) {
    const n = emergencyCheckNotice("unknown", s);
    for (const t of [n.title, n.text, n.button]) assert.doesNotMatch(t, /[!—–_]/, t);
  }
});
