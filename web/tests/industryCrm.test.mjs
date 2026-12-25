// The CRM tab of an industry's page (web/src/admin/industries/crmTab.js, IndustryCrm.jsx, navigation/dashboards.js),
// owner approved mock-up of 23 Dec 2026 (D-366): the nine dashboards, the parts, who loses what, and the example business.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { CRM_DASHBOARDS, dashboardOf } from "../src/navigation/dashboards.js";
import { PARTS, aName, changeLines, partRows, previewHome, previewMenu, readCrmAnswer, wordLine } from "../src/admin/industries/crmTab.js";
import { startsWith } from "../src/admin/industries/industries.js";
const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const sql = read("../../sql/zella_industry_crm_dashboard.sql");

const part = (key, on, needs = null, change = {}) => ({ key, on, needs, businesses: 0, change });
const CRM = { industry_id: "i", dashboard: "logistics", version: "v", businesses: 3, can_edit: true, operations_label: "Plumbing operations", parts: [
  part("scheduling", true, null, { scheduling: 2 }), part("dispatch", true, null, { dispatch: 14 }), part("checkins", false, "scheduling"), part("waitlist", false, "scheduling"),
  part("tables", false, "scheduling"), part("classes", false), part("orders", false), part("money", true), part("access_vault", true)] };
const PLUMBING = { name: "Plumbing", slug: "plumbing", terminology: { customer: "Customer", customers: "Customers", staff: "Technician", staff_plural: "Technicians", appointment: "Job", appointments: "Jobs" },
  modules: ["ai-receptionist", "automations", "calendar", "calls", "sms", "email"].map((slug) => ({ slug, is_active: true })) };
const RECORDS = [{ key: "properties", plural: "Properties", icon: "home_work" }, { key: "plans", plural: "Maintenance plans", icon: "event_repeat" }];

test("the nine dashboards are the database check's list and the server's, and every one an industry starts with is one of them", () => {
  const keys = CRM_DASHBOARDS.map((d) => d.key);
  const check = sql.match(/check \(crm_dashboard in \(([^)]+)\)\)/)[1].match(/'([^']+)'/g).map((x) => x.slice(1, -1));
  assert.deepEqual(check, keys);
  const server = read("../supabase/functions/owner-provision-business/industry_controls.ts").match(/CRM_DASHBOARDS = new Set\(\[([^\]]+)\]/)[1].match(/"([^"]+)"/g).map((x) => x.slice(1, -1));
  assert.deepEqual(server, keys);
  const filled = [...sql.matchAll(/\('([a-z-]+)', '([a-z-]+)'\)/g)].map((m) => [m[1], m[2]]);
  assert.equal(new Set(filled.map(([slug]) => slug)).size, 28);
  for (const [, d] of filled) assert.ok(keys.includes(d), d);
  assert.equal(dashboardOf("warehouse"), null);
  assert.equal(dashboardOf(null), null);
});

test("no dashboard says it's built while the CRM has no page of its own for it", () => {
  assert.deepEqual(CRM_DASHBOARDS.filter((d) => d.built), []);
});

test("every kind of work the menu asks about has its words", () => {
  const used = [...read("../src/navigation/navConfig.js").matchAll(/capability: "([a-z_]+)"/g)].map((m) => m[1]);
  for (const k of used) assert.ok(PARTS[k], k);
  assert.equal(Object.keys(PARTS).length, 9);
});

test("the answer is checked: anything missing reads as not loaded, never as everything off", () => {
  assert.equal(readCrmAnswer(CRM).parts.length, 9);
  for (const bad of [null, {}, { ...CRM, parts: undefined }, { ...CRM, dashboard: null }, { ...CRM, businesses: null }, { ...CRM, parts: [{ key: "money" }] }]) assert.equal(readCrmAnswer(bad), null);
});

test("parts keep one order; one whose own part is off shows off and says why", () => {
  assert.deepEqual(partRows(CRM.parts).map((p) => p.name), ["Calendar", "Dispatch", "Check ins", "Waitlist", "Tables", "Classes", "Orders", "Money", "Access codes"]);
  const off = partRows([part("scheduling", false), part("waitlist", true, "scheduling"), part("classes", true)]);
  assert.deepEqual(off.map((p) => [p.key, p.on, p.waits]), [["scheduling", false, null], ["waitlist", false, "Calendar"], ["classes", true, null]]);
  assert.equal(off[1].words, "Needs Calendar, which is off");
});

test("who loses or gets what, in words, the most first", () => {
  assert.deepEqual(changeLines(part("scheduling", true, null, { waitlist: 1, scheduling: 14 })).map((l) => `${l.count} ${l.verb} ${l.name}`), ["14 businesses lose Calendar", "1 business loses Waitlist"]);
  assert.deepEqual(changeLines(part("waitlist", false, "scheduling", { waitlist: 1 })).map((l) => `${l.count} ${l.verb} ${l.name}`), ["1 business gets Waitlist"]);
  assert.deepEqual(changeLines(part("money", true, null, {})), []);
});

test("the example menu is the CRM's own: the industry's words, records and parts, and Siva", () => {
  const labels = (crm) => previewMenu(PLUMBING, crm, RECORDS).flatMap((g) => [g.label, ...g.items.map((i) => i.label)]).filter(Boolean);
  const on = labels(CRM);
  for (const x of ["Home", "Customers", "Calendar", "Dispatch", "Properties", "Maintenance plans", "Siva", "Billing", "Plumbing operations", "Siva and growth"]) assert.ok(on.includes(x), x);
  assert.ok(!on.includes("Tables"));
  const without = labels({ ...CRM, parts: CRM.parts.map((p) => (p.key === "dispatch" ? { ...p, on: false } : p)) });
  assert.ok(!without.includes("Dispatch") && without.includes("Calendar"));
});

test("Home in outline is today's Home: its cards are the ones the CRM really draws", () => {
  const home = previewHome(PLUMBING, CRM);
  assert.deepEqual(home.figures, ["Calls answered by Siva", "Missed calls", "Jobs booked", "Messages waiting", "Tasks due today"]);
  const src = read("../src/BusinessToday.jsx") + read("../src/home/HomeCards.jsx");
  for (const words of ["Calls answered by ${name}", "Missed calls", "${bookingWord} booked", "Open work", "Messages waiting", "Tasks due today", "Needs attention", "${name}, your receptionist", "Calls this week", "Recent activity", "Today's ${bookingWord.toLowerCase()}", "Tasks and follow ups"]) assert.ok(src.includes(words), words);
  const shop = previewHome(PLUMBING, { ...CRM, parts: CRM.parts.map((p) => ({ ...p, on: false })) });
  assert.equal(shop.figures[2], "Open work");
  assert.ok(!shop.blocks.some(([t]) => t === "Today's jobs"));
});

test("words: an or a, the industry's own words, and Overview names the dashboard or says it isn't known", () => {
  assert.equal(aName("Automotive"), "an Automotive"); assert.equal(aName("HVAC"), "an HVAC"); assert.equal(aName("Plumbing"), "a Plumbing");
  assert.equal(wordLine(PLUMBING), "Customer, Technician, Job");
  assert.equal(wordLine({}), "");
  assert.equal(Object.fromEntries(startsWith({ crmDashboard: "logistics" }))["CRM dashboard"], "Logistics");
  assert.equal(Object.fromEntries(startsWith({}))["CRM dashboard"], null);
});

test("the page sends what it showed, says a layout isn't built, and only offers changes to those who may make them", () => {
  const src = read("../src/admin/industries/IndustryCrm.jsx");
  assert.match(src, /"industry_dashboard_set", \{ industryId: industry\.id, dashboard: to, expectedDashboard: crm\.dashboard, reason \}/);
  assert.match(src, /"industry_part_set", \{ industryId: industry\.id, part: partKey, enabled: turnOn, expectedVersion: crm\.version, losing: turnOn \? \{\} : part\.change, reason \}/);
  assert.match(src, /canConfigure && crm\.can_edit === true/);
  assert.match(src, /Not built yet/);
});
