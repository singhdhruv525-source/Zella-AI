// CodeAnt on #930 (21 Dec 2026): the waiting toast shows every new waiting chat, not only the first; a failed check
// keeps polling (with a capped backoff); the help chat window is a real dialog.
// node --test web/tests/supportChatReviewFixes930.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { TOAST_POLL_MS, TOAST_POLL_MAX_MS, toastDelay, toastQueue, toastWords } from "../src/admin/supportChat/chatAdmin.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("every new waiting chat is kept, urgent first, none twice", () => {
  const a = { id: "a", critical: false }, b = { id: "b", critical: true }, c = { id: "c", critical: false };
  assert.deepEqual(toastQueue([], [a, b]).map((r) => r.id), ["b", "a"]);
  assert.deepEqual(toastQueue([b, a], [c, a]).map((r) => r.id), ["b", "a", "c"]);
  assert.deepEqual(toastQueue(null, []), []);
});

test("the toast's words count them all", () => {
  assert.equal(toastWords([{ id: "a", critical: true }]).title, "A business needs our team in chat");
  assert.equal(toastWords([{ id: "a", critical: false }]).title, "A business asked for a person in chat");
  const many = toastWords([{ id: "b", critical: true }, { id: "a" }, { id: "c" }]);
  assert.equal(many.title, "3 businesses are waiting for our team in chat");
  assert.equal(many.urgent, true);
  assert.equal(toastWords([{ id: "a" }, { id: "c" }]).urgent, false);
});

test("a failed check waits longer each time, up to a cap, and never stops", () => {
  assert.equal(toastDelay(0), TOAST_POLL_MS);
  assert.equal(toastDelay(1), TOAST_POLL_MS * 2);
  assert.equal(toastDelay(2), TOAST_POLL_MS * 4);
  assert.equal(toastDelay(50), TOAST_POLL_MAX_MS);
  const toast = src("admin/supportChat/ChatWaitingToast.jsx");
  assert.match(toast, /catch \{[^}]*timer = setTimeout\(tick, toastDelay\(/s);
  assert.doesNotMatch(toast, /fresh\[0\]/);
});

test("the help chat window is a dialog: label, modal, focus in and back, Escape, a focus trap", () => {
  const chat = src("signup/HelpChat.jsx");
  assert.match(chat, /role="dialog"/);
  assert.match(chat, /aria-modal=\{phone \? "true" : "false"\}/);   // modal on a phone, where it fills the screen
  assert.match(chat, /aria-label="Zella Voice Help"/);
  assert.match(chat, /e\.key === "Escape"/);
  assert.match(chat, /if \(phone\) trapFocus\(e, dialogRef\.current\)/);
  assert.match(chat, /bubbleRef\.current\?\.focus/);
});

test("the focus trap moves round from the last control to the first and back, and ignores other keys", async () => {
  const { trapFocus } = await import("../src/signup/helpChat.js");
  const doc = { activeElement: null };
  const mk = (name) => ({ name, focus() { doc.activeElement = this; } });
  const a = mk("close"), b = mk("input"), c = mk("send");
  const box = { ownerDocument: doc, querySelectorAll: () => [a, b, c] };
  let prevented = 0; const ev = (key, shiftKey = false) => ({ key, shiftKey, preventDefault() { prevented += 1; } });
  doc.activeElement = c; assert.equal(trapFocus(ev("Tab"), box), true); assert.equal(doc.activeElement, a);
  doc.activeElement = a; assert.equal(trapFocus(ev("Tab", true), box), true); assert.equal(doc.activeElement, c);
  doc.activeElement = b; assert.equal(trapFocus(ev("Tab"), box), false); assert.equal(doc.activeElement, b);
  assert.equal(trapFocus(ev("Enter"), box), false);
  assert.equal(prevented, 2);
});
