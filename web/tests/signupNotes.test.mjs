// Staff notes on a signup (owner, 21 Dec 2026, "finish this"; sql/zella_signup_drafts.sql): a card in the signup page's
// side panel, never shown to the business. Reading needs businesses.view, adding support.manage; card numbers are
// masked and keys refused by the server, and the page says so in words.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { NOTE_LIMIT, noteProblem, noteRefusal } from "../src/admin/signups/signupNotes.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("a note is 1 to 2000 characters, like the server", () => {
  assert.equal(NOTE_LIMIT, 2000);
  assert.ok(noteProblem("   "));
  assert.equal(noteProblem("Called the owner"), null);
  assert.ok(noteProblem("x".repeat(2001)));
  assert.equal(noteProblem("x".repeat(2000)), null);
});

test("the server's refusals in words, with no codes on screen", () => {
  assert.match(noteRefusal({ code: "NO_KEYS" }), /key/i);
  assert.match(noteRefusal({ code: "NOT_ALLOWED" }), /owners and support staff/);
  assert.match(noteRefusal({ code: "RATE_LIMITED" }), /Try again/);
  assert.match(noteRefusal({ code: "SOMETHING" }), /Try again/);
  for (const c of ["NO_KEYS", "NOT_ALLOWED", "RATE_LIMITED", "INVALID_INPUT", "NOT_FOUND"]) assert.doesNotMatch(noteRefusal({ code: c }), /[A-Z]{2,}_[A-Z]/);
});

test("the calls name the server's functions", () => {
  const api = src("admin/signups/draftsApi.js");
  assert.match(api, /call\("zella_admin_signup_notes", \{ p_id: id \}\)/);
  assert.match(api, /call\("zella_admin_signup_note_add", \{ p_id: id, p_body: body \}\)/);
});

test("the notes card sits in the signup page's side panel, with the author and a US time", () => {
  const page = src("admin/signups/SignupPage.jsx");
  assert.match(page, /<StaffNotes id=\{id\}/);
  const card = src("admin/signups/SignupNotes.jsx");
  assert.match(card, /<CardTitle>Staff notes<\/CardTitle>/);
  assert.match(card, /Only the Zella Voice team sees these/);
  assert.match(card, /usTime\(n\.created_at, zone\)/);
  assert.match(card, /n\.author/);
  assert.match(card, /<Textarea id="staff-note"/);
});
