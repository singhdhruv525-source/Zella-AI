// CodeAnt on PR 935 at 2f32da4e0 (threads 5006592365, 5006595729): when the steps the Zella Voice team filled in
// can't be loaded, the business sees why with Try again (never a hidden banner while Submit is refused), a refused
// Submit loads them again, and the compact chat history only jumps to the newest message when the reader is
// already near the bottom. Pure and source checks: nothing calls a server.
//   cd web && node --test tests/signupsThreads935c.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { marksNote, marksNeedReload } from "../src/signup/signupModel.js";
import { nearBottom } from "../src/admin/supportChat/chatScroll.js";

const FILLED = readFileSync(new URL("../src/signup/TeamFilled.jsx", import.meta.url), "utf8");
const CHECK = readFileSync(new URL("../src/signup/SignupChecklist.jsx", import.meta.url), "utf8");
const CHAT = readFileSync(new URL("../src/admin/supportChat/LiveChat.jsx", import.meta.url), "utf8");

test("5006592365: a failed load of the team's steps is shown with Try again, never hidden", () => {
  assert.deepEqual(marksNote({ rows: [], loadError: false }), { kind: "none" });
  assert.equal(marksNote({ rows: [{ key: "voice" }], loadError: false }).kind, "marks");
  const failed = marksNote({ rows: [], loadError: true });
  assert.equal(failed.kind, "error");
  assert.match(failed.title, /couldn't load/i);
  assert.match(failed.text, /Try again/);
  // the old code turned a failure into an empty list and showed nothing
  assert.doesNotMatch(FILLED, /\(\) => \{ if \(live\) setMarks\(\{\}\); \}/);
  assert.match(FILLED, /Try again/);
  assert.match(FILLED, /role="alert"/);
});

test("5006592365: a Submit refused for unchecked team steps loads them again so the banner shows", () => {
  assert.equal(marksNeedReload(new Error("CONFIRM_ZELLA_VOICE_STEPS")), true);
  assert.equal(marksNeedReload(new Error("NOT_PAID")), false);
  assert.equal(marksNeedReload(null), false);
  assert.match(CHECK, /marksNeedReload\(e\)/);
  assert.match(CHECK, /reload\(\)/);
});

test("5006595729: the compact chat history scrolls to the newest message only when the reader is near the bottom", () => {
  assert.equal(nearBottom({ scrollHeight: 1000, scrollTop: 600, clientHeight: 400 }), true);
  assert.equal(nearBottom({ scrollHeight: 1000, scrollTop: 560, clientHeight: 400 }), true);
  assert.equal(nearBottom({ scrollHeight: 1000, scrollTop: 300, clientHeight: 400 }), false);
  assert.equal(nearBottom(null), true);
  const thread = CHAT.slice(CHAT.indexOf("export function ChatThread"));
  assert.match(thread, /nearBottom\(/);
  assert.doesNotMatch(thread, /useEffect\(\(\) => \{ if \(box\.current\) box\.current\.scrollTop = box\.current\.scrollHeight; \}, \[count\]\);/);
});
