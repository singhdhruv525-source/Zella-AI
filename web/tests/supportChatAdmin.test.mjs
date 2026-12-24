// Support, Live chat (D-341, D-342, D-345): the words and rules the team's screens follow.
import test from "node:test";
import assert from "node:assert/strict";
import { adminChatError, businessChips, freshWaiting, idWords, money, reasonChip, stateChip, statusChip, stepWords, tierWords, waitWords, zoneWords } from "../src/admin/supportChat/chatAdmin.js";
import { RECEPTIONIST } from "../src/receptionistName.js";

test("the reason chip: critical in the danger tone, abuse and asked a heads up", () => {
  assert.deepEqual(reasonChip({ reason: "critical_billing", critical: true, reason_words: "Critical: billing" }), { tone: "danger", text: "Critical: billing" });
  assert.deepEqual(reasonChip({ reason: "asked_for_person", critical: false, reason_words: "Asked for a person" }), { tone: "warning", text: "Asked for a person" });
  assert.deepEqual(reasonChip({ reason: "abusive_language", critical: false, reason_words: "Abusive language" }), { tone: "warning", text: "Abusive language" });
  assert.equal(reasonChip({}), null);
});

test("status, wait and step words", () => {
  assert.equal(statusChip({ status: "waiting" }).text, "Waiting for a person");
  assert.equal(statusChip({ status: "team" }).text, "With our team");
  const now = Date.parse("2026-12-21T15:00:00Z");
  assert.equal(waitWords({ status: "waiting", escalated_at: "2026-12-21T14:54:00Z" }, now), "Waiting 6 min");
  assert.equal(waitWords({ status: "assistant", last_message_at: "2026-12-21T14:56:00Z" }, now), "Last message 4 min ago");
  assert.equal(stepWords("teach"), `Step 4 of 9, Teach ${RECEPTIONIST}`);
  assert.equal(stepWords("nonsense"), null);
});

test("the business chips: live with its plan, or the step; the hold", () => {
  assert.deepEqual(businessChips({ live: true, plan: "nova" }).map((c) => c.text), ["Live, Nova"]);
  const held = businessChips({ step: "setup", card_held: true, hold_ends: "2026-12-27T18:00:00Z" }).map((c) => c.text);
  assert.deepEqual(held, ["Step 9 of 9, Setup", "Card held", "Hold ends Dec 27"]);
});

test("the panel's words", () => {
  assert.equal(money(49900), "$499.00");
  assert.equal(money(null), "\u2013");
  assert.equal(tierWords({ tier: "nova", interval: "monthly" }), "Nova, monthly");
  assert.equal(tierWords(null), "Plan not picked yet");
  assert.equal(stateChip("live").text, "Live");
  assert.equal(idWords("pending_review"), "Uploaded, to check");
  assert.equal(idWords(null), "Not uploaded");
  assert.match(zoneWords("America/Chicago", new Date("2026-12-21T20:52:00Z")), /Central time, 2:52 PM there/);
});

test("errors in words; TAKEN names who has the chat", () => {
  assert.equal(adminChatError({ message: "TAKEN: Priya S." }), "Priya S. is in this chat. Take over to reply.");
  assert.equal(adminChatError({ message: "NOT_IN_CHAT" }), "Join the chat to reply.");
  assert.match(adminChatError({ message: "Could not find the function" }), /latest database update/);
});

test("the toast: new waiting chats only, critical first", () => {
  const rows = [{ id: "a", status: "waiting", critical: false }, { id: "b", status: "waiting", critical: true }, { id: "c", status: "team" }];
  assert.deepEqual(freshWaiting(rows, new Set(["x"])).map((r) => r.id), ["b", "a"]);
  assert.deepEqual(freshWaiting(rows, new Set(["a", "b"])), []);
});
