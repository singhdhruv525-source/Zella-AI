// Setup's Receptionist and Hours and services saves are built in one place (src/wizard/stepSaves.js), so the setup wizard
// and a live business's own edit screens (business/LiveSectionEdit.jsx) send the same body to the same database save.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { hoursProblem, operationsBody, receptionistBody, receptionistProblem } from "../src/wizard/stepSaves.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const R = {
  name: "Ava", greeting: "", language: "en-US", voiceId: "v1", personality: "friendly", instructions: "", about: "x", serviceArea: "y",
  hours: {}, services: [{ name: "a" }], faqs: [{ question: "Q?", answer: "A." }, { question: " ", answer: "" }], policies: {},
  capabilities: ["answer_calls"], escalation: { triggers: [], transferTo: { type: "owner", name: "", phone: "" } }, bookingNotes: "", restrictions: " one \n\n two ",
};
const open = (o, c) => ({ closed: false, open: o, close: c, extra: [] });
const closed = { closed: true, open: "", close: "", extra: [] };
const week = (mon) => ({ mon, tue: closed, wed: closed, thu: closed, fri: closed, sat: closed, sun: closed });

test("the receptionist save leaves out what Hours and services saves, and sends the voice only when it changed", () => {
  const same = receptionistBody("b1", R, "v1");
  assert.equal(same.businessId, "b1");
  for (const k of ["hours", "services", "about", "serviceArea", "voiceId"]) assert.ok(!(k in same.receptionist), k);
  assert.deepEqual(same.receptionist.faqs, [{ question: "Q?", answer: "A." }]);
  assert.deepEqual(same.receptionist.restrictions, ["one", "two"]);
  assert.equal(receptionistBody("b1", R, "v0").receptionist.voiceId, "v1");
});

test("the hours and services save carries the industry's details with their labels, and its appointments", () => {
  const config = { details: [{ key: "service_area", label: "Service area" }, { key: "kind", label: "Kind", type: "select", options: [["h", "Homes"]] }, { key: "empty", label: "Empty" }], appointments: true };
  const body = operationsBody("b1", { hours: week(open("09:00", "17:00")), about: "A", services: [], details: { service_area: "Austin", kind: "h" }, booking: { defaultMinutes: 30 } }, config);
  assert.deepEqual(body.operations.details, [{ key: "service_area", label: "Service area", value: "Austin" }, { key: "kind", label: "Kind", value: "Homes" }]);
  assert.equal(body.operations.appointments, true);
  assert.deepEqual(body.operations.booking, { defaultMinutes: 30 });
});

test("the steps' own checks", () => {
  assert.equal(receptionistProblem(R), "");
  assert.match(receptionistProblem({ ...R, name: "x".repeat(81) }), /up to 80 characters/);
  assert.match(receptionistProblem({ ...R, faqs: [{ question: "Q?", answer: " " }] }), /Answer every FAQ/);
  assert.equal(hoursProblem(week(open("09:00", "17:00"))), "");
  assert.match(hoursProblem(week(open("17:00", "09:00"))), /^Monday: /);
  assert.match(hoursProblem(week(closed)), /at least one day/);
});

test("the setup wizard sends what stepSaves builds, with no second copy", () => {
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /write\("setup_save_operations", operationsBody\(businessId, setup\.operations, config\)\)/);
  assert.match(w, /write\("setup_save_receptionist", receptionistBody\(businessId, setup\.receptionist, saved\?\.receptionist\?\.voiceId\)\)/);
  assert.doesNotMatch(w, /restrictions\.split/);
});
