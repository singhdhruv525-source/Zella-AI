// Zella Voice Help on the person's side (D-341, D-345): the words and rules the chat window follows.
import test from "node:test";
import assert from "node:assert/strict";
import { CHIPS, GREETING, SAFETY, WAIT, actionButtons, chatError, createFailureCounter, headerLine, mergeMessages, messageTime, unreadCount } from "../src/signup/helpChat.js";
import { RECEPTIONIST } from "../src/receptionistName.js";

test("the greeting and chips never offer a person (owner, 21 Dec 2026)", () => {
  assert.equal(GREETING, "Hi, I'm the Zella Voice assistant. Ask me anything about Zella Voice.");
  for (const c of CHIPS) assert.ok(!/person|human|team|agent/i.test(c), c);
  assert.equal(WAIT, "Usually 5 to 10 minutes.");
  assert.equal(SAFETY, "Never send card numbers or passwords here.");
});

test("the header says who is there", () => {
  assert.equal(headerLine(null), "AI assistant");
  assert.equal(headerLine({ status: "assistant" }), "AI assistant");
  assert.equal(headerLine({ status: "waiting" }), "Connecting to the Zella Voice team");
  assert.equal(headerLine({ status: "team", with: "Priya S." }), "Priya S. from Zella Voice is here");
  assert.equal(headerLine({ status: "closed" }), "Closed");
});

test("messages: each once, in order", () => {
  const a = { id: "a", seq: 2 }, b = { id: "b", seq: 1 }, a2 = { id: "a", seq: 2, body: "new" };
  assert.deepEqual(mergeMessages([a], [b, a2]).map((m) => m.id), ["b", "a"]);
  assert.equal(mergeMessages([a], [a2])[0].body, "new");
});

test("unread: the assistant's and team's messages after the last seen", () => {
  const list = [{ kind: "assistant", seq: 1 }, { kind: "customer", seq: 2 }, { kind: "team", seq: 3 }, { kind: "system", seq: 4 }];
  assert.equal(unreadCount(list, 1), 2);
  assert.equal(unreadCount(list, 4), 0);
});

test("buttons: Connect only while the assistant has the chat; steps by name; unknown kinds dropped", () => {
  const b = actionButtons([{ kind: "connect_team" }, { kind: "go_step", step: "teach" }, { kind: "open_plans" }, { kind: "go_step", step: "admin" }, { kind: "run" }], { chatStatus: "assistant" });
  assert.deepEqual(b.map((x) => x.label), ["Connect me to the Zella Voice team", `Go to Teach ${RECEPTIONIST}`, "Compare the plans"]);
  assert.deepEqual(actionButtons([{ kind: "connect_team" }], { chatStatus: "waiting" }), []);
});

test("errors in words", () => {
  assert.match(chatError({ message: "RATE_LIMITED" }), /Wait a minute and try again/);
  assert.match(chatError({ message: "NO_CHAT" }), /Start a new chat/);
  assert.match(chatError({ message: "anything" }), /try again/);
});

test("US times, in the person's zone", () => {
  const now = new Date("2026-12-21T21:00:00Z");
  assert.equal(messageTime("2026-12-21T20:39:00Z", now, "America/Chicago"), "2:39 PM");
  assert.equal(messageTime("2026-12-20T15:05:00Z", now, "America/Chicago"), "Dec 20, 9:05 AM");
});

test("the same request failing 3 times in a row calls the team; a success starts again", () => {
  const c = createFailureCounter(3);
  assert.equal(c.fail("pay"), false); assert.equal(c.fail("pay"), false); c.ok("pay");
  assert.equal(c.fail("pay"), false); assert.equal(c.fail("pay"), false); assert.equal(c.fail("pay"), true);
  assert.equal(c.fail("other"), false);
});
