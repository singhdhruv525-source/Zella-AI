// The Knowledge base page never offers staff or a viewer an approval (owner, 9 Dec 2026, D-276).
// Run: node --test web/src/knowledgeRoles.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { gapActions, itemActions, knowledgeAccess } from "./knowledgeRoles.js";

const item = (status) => ({ id: "x", status });

test("only an owner, admin or manager approves", () => {
  for (const r of ["owner", "admin", "manager"]) assert.deepEqual(knowledgeAccess(r), { approve: true, suggest: true }, r);
  assert.deepEqual(knowledgeAccess("staff"), { approve: false, suggest: true });
  for (const r of ["viewer", undefined, "", "Owner"]) assert.deepEqual(knowledgeAccess(r), { approve: false, suggest: false }, String(r));
});

test("an approver sees approve on a draft, retry on a failed check, edit and remove on all", () => {
  assert.deepEqual(itemActions("manager", item("draft")), ["edit", "approve", "remove"]);
  assert.deepEqual(itemActions("owner", item("failed")), ["edit", "retry", "remove"]);
  assert.deepEqual(itemActions("admin", item("ready")), ["edit", "remove"]);
});

test("staff are never offered approve, retry, remove, or an edit of an approved answer", () => {
  assert.deepEqual(itemActions("staff", item("draft")), ["edit"]);
  for (const s of ["ready", "processing", "failed"]) assert.deepEqual(itemActions("staff", item(s)), [], s);
});

test("a viewer is offered nothing", () => {
  for (const s of ["draft", "ready", "processing", "failed"]) assert.deepEqual(itemActions("viewer", item(s)), [], s);
  assert.deepEqual(gapActions("viewer"), []);
});

test("unanswered questions: approvers answer or dismiss; staff only suggest a draft", () => {
  assert.deepEqual(gapActions("manager"), ["answer", "dismiss"]);
  assert.deepEqual(gapActions("staff"), ["suggest"]);
});
