// Setup's Receptionist and Hours and services saves are built in one place (src/wizard/stepSaves.js), so the setup wizard
// and a live business's own edit screens (business/LiveSectionEdit.jsx) send the same body to the same database save.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { extraDetailsFromSaved, hoursProblem, operationsBody, receptionistBody, receptionistProblem } from "../src/wizard/stepSaves.js";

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

// CodeAnt on #857: what setup and the live page read back must survive the next save unchanged
import { areaDetail, detailsFromSaved, servicesFromSaved } from "../src/wizard/stepSaves.js";
import { onboardingFor } from "../src/onboardingConfig.js";

test("a saved select answer (its words) is read back to its choice, so the next save keeps it", () => {
  const config = onboardingFor("restaurant");
  const field = config.details.find((d) => d.type === "select");
  assert.ok(field, "the restaurant questions have a select");
  const [key, words] = field.options[field.options.length - 1];
  const read = detailsFromSaved([{ key: field.key, label: field.label, value: words }, { key: "other", value: "kept" }], config);
  assert.equal(read[field.key], key);
  assert.equal(read.other, "kept");
  assert.equal(detailsFromSaved([{ key: field.key, value: "Something else" }], config)[field.key], "Something else", "an unknown answer stays as saved");
  // and the next save keeps it too, never dropped (CodeAnt on #857, 4992266342)
  const unknown = detailsFromSaved([{ key: field.key, value: "Something else" }], config);
  const again = operationsBody("b1", { hours: {}, about: "", services: [], details: unknown, booking: {} }, config);
  assert.deepEqual(again.operations.details.find((d) => d.key === field.key), { key: field.key, label: field.label, value: "Something else" });
  const body = operationsBody("b1", { hours: {}, about: "", services: [], details: read, booking: {} }, config);
  assert.deepEqual(body.operations.details.find((d) => d.key === field.key), { key: field.key, label: field.label, value: words });
  assert.match(src("wizard/setupData.js"), /details: detailsFromSaved\(saved\.details, cfg\)/);
});

test("the area question is the industry's own: service_area or areas_covered", () => {
  assert.equal(areaDetail(onboardingFor("plumbing"))?.key, "service_area");
  const property = ["property-management", "real-estate"].map((s) => areaDetail(onboardingFor(s))).find(Boolean);
  assert.equal(property?.key, "areas_covered");
  assert.match(src("business/LiveSectionEdit.jsx"), /value=\{draft\.details\[area\.key\] \?\? ""\}/);
});

test("a service saved with only minutes shows them and keeps them on the next save", () => {
  const read = servicesFromSaved([{ name: "Cut", duration_minutes: 45 }, { name: "Color", duration: "2 hours", duration_minutes: 30 }, { name: "Trim" }]);
  assert.deepEqual(read.map((s) => s.duration), ["45 min", "2 hours", undefined]);
  assert.equal(read[0].duration_minutes, 45);
  assert.deepEqual(servicesFromSaved(null), []);
  assert.match(src("wizard/setupData.js"), /services: servicesFromSaved\(kb\.services\),/);
});

// CodeAnt on #857 (PRODUCT.md:642): a saved detail the industry no longer asks (its key isn't in today's questions) is
// sent back as saved, with its own label, so a save from setup or a live business's edit screen never drops it
test("a saved detail the industry no longer asks goes back as saved", () => {
  const config = { details: [{ key: "service_area", label: "Service area", type: "text" }], appointments: true };
  const saved = [{ key: "service_area", label: "Service area", value: "Austin" }, { key: "fleet_size", label: "Fleet size", value: "4 vans" }];
  const extra = extraDetailsFromSaved(saved, config);
  assert.deepEqual(extra, [{ key: "fleet_size", label: "Fleet size", value: "4 vans" }]);
  const body = operationsBody("b1", { hours: {}, about: "", services: [], details: { service_area: "Dallas", fleet_size: "4 vans" }, extraDetails: extra, booking: {} }, config);
  assert.deepEqual(body.operations.details, [{ key: "service_area", label: "Service area", value: "Dallas" }, { key: "fleet_size", label: "Fleet size", value: "4 vans" }]);
  assert.deepEqual(extraDetailsFromSaved(null, config), []);
  assert.match(src("wizard/setupData.js"), /extraDetails: extraDetailsFromSaved\(saved\.details, cfg\),/);
});
