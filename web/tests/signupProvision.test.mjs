// Setting up after approval (sql/zella_signup_provision.sql, D-351; ARCHITECTURE §10.21.6): a card in the signup page's
// side panel shows every step of the setting up with its state in words, and Try again on a failed step for admins with
// businesses.manage. The server gives the words; nothing here decides a step.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { STEP_TITLES, provisionRefusal, stepTone, settingUpSummary } from "../src/admin/signups/settingUp.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("every step the job has gets a title in words", () => {
  for (const k of ["payment", "draft", "number", "receptionist", "number_link", "texting", "automations", "welcome_email", "go_live_checks", "two_step_offer"]) {
    assert.ok(STEP_TITLES[k], k);
    assert.doesNotMatch(STEP_TITLES[k], /_/);
  }
});

test("a step's state is a tone, never a raw code", () => {
  assert.equal(stepTone("done"), "success");
  assert.equal(stepTone("failed"), "danger");
  assert.equal(stepTone("waiting"), "warning");
  assert.equal(stepTone("later"), "neutral");
  assert.equal(stepTone("optional"), "neutral");
  assert.equal(stepTone("something"), "neutral");
});

test("the card's summary counts what is done", () => {
  assert.equal(settingUpSummary(null), "");
  assert.equal(settingUpSummary({ steps: [] }), "");
  const steps = [{ state: "done" }, { state: "done" }, { state: "waiting" }, { state: "later" }, { state: "failed" }];
  assert.equal(settingUpSummary({ status: "failed", steps }), "2 of 5 done. One step stopped.");
  assert.equal(settingUpSummary({ status: "running", steps: steps.slice(0, 3) }), "2 of 3 done");
  assert.equal(settingUpSummary({ status: "done", steps: [{ state: "done" }] }), "Everything is set up");
});

test("refusals in words, with Try again", () => {
  assert.match(provisionRefusal({ code: "NOT_ALLOWED" }), /businesses|permission/i);
  assert.match(provisionRefusal({ code: "NOT_FAILED" }), /already/i);
  assert.match(provisionRefusal({ code: "X" }), /Try again/);
  for (const c of ["NOT_ALLOWED", "NOT_FAILED", "NOT_FOUND"]) assert.doesNotMatch(provisionRefusal({ code: c }), /[A-Z]{2,}_[A-Z]/);
});

test("the calls name the server's functions, and the side panel shows the card", () => {
  const api = src("admin/signups/draftsApi.js");
  assert.match(api, /call\("zella_admin_signup_provision", \{ p_app: id \}\)/);
  assert.match(api, /call\("zella_admin_signup_provision_retry", \{ p_app: id, p_step: step \}\)/);
  const page = src("admin/signups/SignupPage.jsx");
  assert.match(page, /<SettingUp id=\{id\} \/>/);
  const card = src("admin/signups/SettingUp.jsx");
  assert.match(card, /@\/components\/ui\/card/);
  assert.match(card, /Try again/);
  assert.match(card, /min-h-\[var\(--zella-tap-min\)\]/);
});

// D-356: the number worker's states on the card, and an automatic approval named as Zella Voice, never a person
test("a number search that found nothing offers Pick a number and Search again", async () => {
  const { retryWords, pickNumberPath } = await import("../src/admin/signups/settingUp.js");
  assert.equal(retryWords({ key: "number", state: "waiting" }), "Search again");
  assert.equal(retryWords({ key: "number", state: "failed" }), "Try again");
  assert.equal(retryWords({ key: "draft", state: "failed" }), "Try again");
  assert.equal(pickNumberPath({ business_id: "b1" }), "/businesses/b1/phone");
  assert.equal(pickNumberPath({}), null);
  const card = src("admin/signups/SettingUp.jsx");
  assert.match(card, /s\.action === "pick_number"/);
  assert.match(card, /data\?\.automatic/);
  assert.match(card, /approved_by_words/);
});

// D-356: every admin screen that names who did an audit row says Approved automatically for an automatic approval; the
// row itself keeps who switched it on
test("automatic approvals in the audit screens: Approved automatically on every list, person or no person on the row", async () => {
  const { entryWho } = await import("../src/adminAccess.js");
  const auto = { actor: "zella_voice_automatic_approval", enabled_by: "u1" };
  assert.equal(entryWho({ user_id: null, action: "signup.auto_approved", new_data: auto }).person, true, "shows the server's words, not a system change");
  assert.equal(entryWho({ user_id: null, action: "signup.auto_approved", new_data: {} }).person, false);
  const fn = (f) => readFileSync(new URL(`../supabase/functions/owner-provision-business/${f}`, import.meta.url), "utf8");
  assert.equal((fn("index.ts").match(/actor: actorName\(/g) ?? []).length, 2, "the audit log and the home page's recent activity");
  assert.equal((fn("detail.ts").match(/actor: actorName\(/g) ?? []).length, 1, "a business's Activity tab");
});
