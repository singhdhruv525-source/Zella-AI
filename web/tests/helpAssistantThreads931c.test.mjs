// #931 CodeAnt, third round: the address decides which chat Live chat opens (a toast's old choice never comes back), a
// cleared quick question list stays cleared, and an article's title is checked for card numbers and keys like its words.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as ha from "../src/admin/helpAssistant/helpAssistant.js";
import * as nav from "../src/admin/helpAssistant/helpAssistantNav.js";

const dash = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
const ID = "0f6e1c1a-2b3c-4d5e-8f90-123456789abc";
const ID2 = "1f6e1c1a-2b3c-4d5e-8f90-123456789abd";

test("the chat Live chat opens comes from the address only (5005700269)", () => {
  assert.equal(typeof nav.chatPath, "function");
  assert.equal(typeof nav.openChatOf, "function");
  assert.equal(nav.chatPath(ID), `/help-assistant/chat/${ID}`);
  assert.equal(nav.chatPath(), "/help-assistant/chat");
  assert.equal(nav.chatPath("not-an-id"), "/help-assistant/chat");
  assert.deepEqual(nav.openChatOf("chat", ID), { id: ID, key: ID });
  assert.deepEqual(nav.openChatOf("chat", ID2), { id: ID2, key: ID2 }, "a later chat address opens that chat");
  assert.deepEqual(nav.openChatOf("chat", null), { list: true, key: "list" });
  assert.equal(nav.openChatOf("knowledge", null), null);
  assert.equal(nav.openChatOf(undefined, null), null);
  // the dashboard keeps no toast choice of its own: Join and Open Live chat go to the address
  assert.doesNotMatch(dash, /chatToOpen/);
  assert.match(dash, /onJoin=\{\(id\) => navigate\(chatPath\(id\)\)\}/);
  assert.match(dash, /onOpenList=\{\(\) => navigate\(chatPath\(\)\)\}/);
});

test("a cleared quick question list round trips as empty (5005700283)", () => {
  const form = ha.settingsForm({ chips: [] });
  assert.deepEqual(form.chips, [], "saved [] shows as no quick questions, as the chat shows none");
  assert.deepEqual(ha.settingsChanges({ chips: [] }, form), {});
  assert.deepEqual(ha.settingsChanges({ chips: ["A"] }, { ...ha.settingsForm({ chips: ["A"] }), chips: [] }).chips, []);
  assert.deepEqual(ha.settingsForm({}).chips, ha.DEFAULT_CHIPS, "never saved: the defaults");
});

test("an article's title is checked for card numbers and keys too (5005766042)", () => {
  const base = { topic: "plans", audience: "everyone", body: "Plain words" };
  assert.equal(ha.articleProblem({ ...base, title: "Pay with 4242 4242 4242 4242" }, true), "Take out the long number or key: the library is public.");
  assert.equal(ha.articleProblem({ ...base, title: "Use sk_live_abc123" }, true), "Take out the long number or key: the library is public.");
  assert.equal(ha.articleProblem({ ...base, title: "Plans for 2027" }, true), null);
});
