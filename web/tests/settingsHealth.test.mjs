// The settings home's "Needs your attention" rows and the section cards' status, only from data the CRM already
// loads: the workspace (AI receptionist status, phone connected, industry) and zella_integration_summary.
import test from "node:test";
import assert from "node:assert/strict";
import { attentionRows, pageStatus, sectionStatus } from "../src/settings/settingsHealth.js";

const healthy = { industry: "Dental clinic", receptionist: { status: "active" }, phone_connected: true };
const item = (key, ok, detail, label = key) => ({ key, ok, detail, label });
const allOk = { items: [item("phone", true, "1 active"), item("calendar", false, "Not connected"), item("social", false, "Not connected"), item("texts", true, "No failures"), item("emails", true, "No failures")] };

test("a healthy workspace needs nothing", () => {
  assert.deepEqual(attentionRows(healthy, allOk), []);
  assert.deepEqual(attentionRows(healthy, null), []);
});

test("phone not connected and AI receptionist not live", () => {
  const rows = attentionRows({ ...healthy, phone_connected: false, receptionist: { status: "draft" } }, allOk);
  assert.deepEqual(rows.map((r) => [r.key, r.title, r.to]), [
    ["phone", "Your phone number isn't connected", "settings/phone/setup"],
    ["receptionist", "Your AI receptionist isn't live yet", "settings/receptionist/overview"],
  ]);
  assert.equal(attentionRows({ ...healthy, receptionist: { status: "paused" } }, allOk)[0].title, "Your AI receptionist is paused");
  assert.equal(attentionRows({ ...healthy, receptionist: null }, allOk)[0].key, "receptionist");
});

test("only a calendar or social connection that broke needs attention, not one never connected", () => {
  const summary = { items: [item("calendar", false, "Needs attention: token expired"), item("social", false, "2 need to be reconnected"), item("texts", true, "No failures")] };
  const rows = attentionRows(healthy, summary);
  assert.deepEqual(rows.map((r) => [r.key, r.to]), [["calendar", "integrations"], ["social", "integrations"]]);
  for (const r of rows) assert.doesNotMatch(r.detail, /token expired/, "never the server's raw error");
});

test("failed texts and emails in the last day", () => {
  const rows = attentionRows(healthy, { items: [item("texts", false, "3 failed"), item("emails", false, "1 failed")] });
  assert.deepEqual(rows.map((r) => [r.title, r.to]), [["3 texts failed in the last day", "settings/messages/history"], ["1 email failed in the last day", "settings/messages/history"]]);
});

test("at most four rows", () => {
  const bad = { items: [item("calendar", false, "Needs attention: x"), item("social", false, "1 need to be reconnected"), item("texts", false, "2 failed"), item("emails", false, "2 failed")] };
  assert.equal(attentionRows({ ...healthy, phone_connected: false, receptionist: { status: "draft" } }, bad).length, 4);
});

test("a summary that didn't load, or came back empty, adds no rows", () => {
  assert.deepEqual(attentionRows(healthy, undefined), []);
  assert.deepEqual(attentionRows(healthy, {}), []);
  assert.deepEqual(attentionRows(healthy, { items: "nope" }), []);
});

// Tones follow the badge tones table (docs/DESIGN_SYSTEM.md): success for live and working, warning for not yet and
// paused, neutral ("") for everything else; coral is never a status colour here.
test("section status only where the data exists", () => {
  assert.deepEqual(sectionStatus(healthy, "industry"), { text: "Dental clinic", tone: "" });
  assert.equal(sectionStatus({ ...healthy, industry: null }, "industry"), null);
  assert.deepEqual(sectionStatus(healthy, "receptionist"), { text: "Online", tone: "success" });
  assert.deepEqual(sectionStatus({ ...healthy, receptionist: { status: "paused" } }, "receptionist"), { text: "Paused", tone: "warning" });
  assert.deepEqual(sectionStatus({ ...healthy, phone_connected: false }, "receptionist"), { text: "Not live yet", tone: "warning" });
  assert.deepEqual(sectionStatus(healthy, "phone"), { text: "Connected", tone: "success" });
  assert.deepEqual(sectionStatus({ ...healthy, phone_connected: false }, "phone"), { text: "Not connected", tone: "warning" });
  for (const key of ["profile", "team", "billing", "security", "help", "me"]) assert.equal(sectionStatus(healthy, key), null, key);
});

test("a page row shows its status only where the CRM has it", () => {
  assert.deepEqual(pageStatus(healthy, "receptionist", "overview"), { text: "Online", tone: "success" });
  assert.deepEqual(pageStatus({ ...healthy, phone_connected: false }, "phone", "numbers"), { text: "Not connected", tone: "warning" });
  assert.deepEqual(pageStatus(healthy, "industry", "profile"), { text: "Dental clinic", tone: "" });
  assert.equal(pageStatus(healthy, "billing", "plan"), null);
  assert.equal(pageStatus(healthy, "phone", "setup"), null);
});
