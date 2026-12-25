// The CRM's six menu groups (D-352, D-353, REQ-CRM-IND-02): every page that was in the old seven group menu is still
// reachable, with exactly the gates it had, for every role, plan and mix of kinds of work; old addresses still work.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { CALL_PAGES } from "../src/calls/callsHub.js";
import { SIVA_PAGES } from "../src/siva/sivaModel.js";
import { STAFF_PAGES } from "../src/staff/staffModel.js";
import { TASK_PAGES } from "../src/tasks/tasksModel.js";
import { NAV_ITEMS, buildNavigation, flatten, itemOf } from "../src/navigation/navConfig.js";
import { RECEPTIONIST } from "../src/receptionistName.js";

// The old menu's gates, written down from navConfig.js as it was before the change (22 Dec 2026), with the role rules of
// #969 that main has since 23 Dec 2026 (integrations and lead sources for an owner or Admin, reports for a manager up):
// Since the role follow up of 23 Dec 2026 transcripts, the receptionist, call handling rules, automations, team and settings
// have the approved roles too (ARCHITECTURE section 27, D-352).
// page: [modules, capability, capability required, roles]
const AI = "ai-receptionist", LEAD = ["owner", "admin", "manager"], MANAGE = ["owner", "admin"], WORK = ["owner", "admin", "manager", "staff"];
// team: owners and admins until D-383; a manager runs hours and time off there, a team member sees the schedule and their own time off
const BEFORE = {
  today: [], calendar: [[], "scheduling"], tables: [[], "tables"], dispatch: [[], "dispatch", true], resources: [[], "scheduling"], recurring: [[], "scheduling"],
  checkins: [[], "checkins"], waitlist: [["calendar"], "waitlist"], tasks: [], follow: [], leads: [], customers: [], money: [[], "money", true, WORK],
  // D-379 (25 Dec 2026): what the business pays Zella Voice is its owner's alone (TEN-9); new with the Billing page, beside the old Money page's address
  billing: [[], null, false, ["owner"]],
  attention: [], inbox: [], messages: [], calls: [["calls"]], callbacks: [], drafts: [[], null, false, WORK], failed: [[], null, false, LEAD], spam: [[], null, false, LEAD],
  receptionist: [[AI], null, false, LEAD], transcripts: [[AI, "calls"], null, false, WORK], knowledge: [[AI]], automations: [["automations"], null, false, LEAD],
  "lead-sources": [[], null, false, MANAGE], reviews: [[], null, false, LEAD], reports: [[], null, false, LEAD], team: [[], null, false, WORK], scorecards: [], access: [[], null, false, MANAGE], approvals: [[], null, false, MANAGE],
  security: [[], null, false, MANAGE], integrations: [[], null, false, MANAGE], "settings/notifications/history": [], settings: [[], null, false, MANAGE],
};
const ROLES = ["owner", "admin", "manager", "staff", "viewer"];
const CAPS = ["scheduling", "tables", "dispatch", "checkins", "waitlist", "money"];
const MODULES = [["ai-receptionist", "automations", "calendar", "calls", "sms", "email"], ["calendar", "calls"], ["ai-receptionist"], []];
const CAP_SETS = [undefined, {}, ...[0b111111, 0b000001, 0b111110, 0b010101, 0b101010, 0].map((bits) => Object.fromEntries(CAPS.map((c, n) => [c, { enabled: Boolean(bits & (1 << n)) }])))];
const term = (k) => ({ customers: "Clients", staff_plural: "Stylists" }[k] ?? k);
const build = (over = {}) => buildNavigation({ role: "owner", modules: new Set(MODULES[0]), recordTypes: [], operationsLabel: "Salon", configured: true, capabilities: undefined, receptionist: undefined, ...over }, term);
const key = (p) => p.page ?? `settings/${p.settings}`;

test("every page keeps exactly the gates it had, for every role, plan and kind of work", () => {
  let checked = 0;
  for (const role of ROLES) for (const modules of MODULES) for (const capabilities of CAP_SETS) {
    const got = new Set(flatten(build({ role, modules: new Set(modules), capabilities })).map(key));
    for (const [page, [mods = [], cap, required, roles]] of Object.entries(BEFORE)) {
      const on = !cap || !capabilities?.[cap] || capabilities[cap].enabled;
      const want = mods.every((m) => modules.includes(m)) && on && (!required || Boolean(capabilities?.[cap])) && (!roles || roles.includes(role));
      assert.equal(got.has(page), want, `${page} for ${role}, modules ${modules}, ${JSON.stringify(capabilities)}`);
      checked++;
    }
    assert.deepEqual([...got].filter((p) => !(p in BEFORE) && p !== "record-settings"), [], "no page the old menu didn't have");
  }
  assert.equal(checked, 5 * 4 * 8 * 37);
});

test("each page is in the menu once, and leads back to its item", () => {
  const pages = NAV_ITEMS.flatMap((i) => i.pages.map(key));
  assert.equal(new Set(pages).size, pages.length);
  assert.deepEqual(pages.filter((p) => p !== "record-settings").sort(), Object.keys(BEFORE).sort());
  const groups = build();
  assert.equal(itemOf(groups, flatten(groups).find((p) => p.page === "callbacks")).id, "calls");
  assert.equal(itemOf(groups, null), null);
});

test("the six groups, in order, with the business's own words", () => {
  const types = [{ key: "cards", plural: "Client cards", icon: "palette", enabled: true }, { key: "old", plural: "Old", enabled: false }];
  const caps = { money: { enabled: true }, tables: { enabled: false }, dispatch: { enabled: false }, scheduling: { enabled: true } };
  const groups = build({ recordTypes: types, capabilities: caps });
  assert.deepEqual(groups.map((g) => [g.label, g.items.map((i) => i.label)]), [
    [null, ["Home"]],
    ["Customers", ["Calls", "Messages", "Clients", "Tasks"]],
    ["Schedule", ["Calendar"]],
    ["Salon", ["Client cards"]],
    [`${RECEPTIONIST} and growth`, [RECEPTIONIST, "Automations", "Reports"]],
    ["Business", ["Billing", "Team", "Settings"]],
  ]);
  assert.equal(build({ receptionist: "Sophie" }).find((g) => g.id === "ai").label, "Sophie and growth", "the receptionist's own name");
  assert.equal(groups[0].items[0].page, "today", "Home is the renamed Today, at the same address");
});

test("an item whose own page is off opens, and is named after, the next page this person has", () => {
  const calls = build({ modules: new Set() }).flatMap((g) => g.items).find((i) => i.id === "calls");
  assert.deepEqual([calls.label, calls.page], ["Needs attention", "attention"]);
  const off = { scheduling: { enabled: false }, checkins: { enabled: false }, waitlist: { enabled: false }, tables: { enabled: false }, dispatch: { enabled: false } };
  assert.equal(build({ capabilities: off }).some((g) => g.id === "schedule"), false, "no bookings, no Schedule group");
});

test("Customize records is a page of Settings with the gate it had: leads, and a business with something to customize", () => {
  const has = (over) => flatten(build(over)).some((p) => p.page === "record-settings");
  const types = [{ key: "cards", plural: "Client cards", enabled: true }];
  for (const role of ROLES) assert.equal(has({ role }), LEAD.includes(role), role);
  assert.equal(has({ configured: false }), false);
  assert.equal(has({ configured: false, recordTypes: types }), true);
  const groups = build();
  assert.equal(itemOf(groups, flatten(groups).find((p) => p.page === "record-settings")).id, "settings", "not a daily item of its own");
});

test("a business whose industry isn't set up says so", () => {
  const ops = build({ configured: false, capabilities: { tables: { enabled: false } } }).find((g) => g.id === "operations");
  assert.match(ops.notice, /aren't set up yet/);
});

test("old addresses still work: every page key the app knew is still known and drawn", () => {
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  const known = new Set([...app.match(/const KNOWN_PAGES = new Set\(\[([\s\S]*?)\]\)/)[1].matchAll(/"([^"]+)"/g)].map((m) => m[1]));
  const messages = app.match(/\{(\[[^\]]*\])\.includes\(key\) && \(\s*<MessagesPage /)[1];   // one page, four addresses
  for (const page of Object.keys(BEFORE).filter((p) => !p.startsWith("settings/"))) {
    assert.ok(known.has(page), `${page} is a known address`);
    // the four pages of Calls are one page (tests/callsHub.test.mjs)
    if (CALL_PAGES.includes(page)) assert.match(app, /\{CALL_PAGES\.includes\(key\) && \(\s*<CallsSection page=\{key\}/, `${page} is drawn`);
    else if (TASK_PAGES.includes(page)) assert.match(app, /\{TASK_PAGES\.includes\(key\) && \(\s*<TasksSection page=\{key\}/, `${page} is drawn`);   // tests/tasksHub.test.mjs
    else if (SIVA_PAGES.includes(page)) assert.match(app, /\{SIVA_PAGES\.includes\(key\) && \(\s*<SivaSection key=\{workspace\.id\} page=\{key\}/, `${page} is drawn`);   // tests/sivaPage.test.mjs
    else if (STAFF_PAGES.includes(page)) assert.match(app, /\{STAFF_PAGES\.includes\(key\) && <StaffSection key=\{workspace\.id\}/, `${page} is drawn`);   // tests/staffPage.test.mjs
    else if (["billing", "money"].includes(page)) assert.match(app, /\{BILLING_PAGES\.includes\(key\) && <BillingSection key=\{workspace\.id\} page=\{key\}/, `${page} is drawn`);   // one page, two addresses (tests/billingPage.test.mjs)
    else if (["integrations", "approvals", "security"].includes(page)) { assert.match(app, new RegExp(`const IN_SETTINGS = \\{[^}]*${page}: "`)); assert.match(app, /\{\(IN_SETTINGS\[key\] \|\| \(key === "settings"[^)]*\)\) && <BusinessSettingsPage /, `${page} is drawn`); }   // a tab of Settings (tests/settingsPage.test.mjs)
    else assert.ok(app.includes(`key === "${page}"`) || JSON.parse(messages).includes(page), `${page} is drawn`);
  }
  assert.match(app, /if \(!rest\.length\) return \{ key: "today"/, "/app opens Home");
});

test("the menu badges: Home counts only what is urgent, Calls its To do list, Messages what waits for a reply", () => {
  const badges = Object.fromEntries(NAV_ITEMS.filter((i) => i.badge).map((i) => [i.id, i.badge]));
  assert.deepEqual(badges, { home: "urgent", calls: "calls", messages: "messages" });
});
