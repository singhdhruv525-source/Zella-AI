// What each business role is shown, against the approved role table (ARCHITECTURE section 27; audit R1-2 and R1-3). The database
// refuses the same things: tests/permission_matrix/run.sh.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { buildNavigation, flatten } from "../src/navigation/navConfig.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const pages = (role) => {
  const nav = buildNavigation({ role, modules: new Set(["calls", "calendar", "ai-receptionist", "automations"]), recordTypes: [], capabilities: undefined }, (k) => k);
  return new Set(flatten(nav).map((p) => p.page).filter(Boolean));
};

test("integrations and lead sources are shown to an owner or admin only; reports to a manager too", () => {
  for (const role of ["owner", "admin"]) for (const p of ["integrations", "lead-sources", "reports"]) assert.ok(pages(role).has(p), `${role} ${p}`);
  assert.deepEqual(["integrations", "lead-sources", "reports"].filter((p) => pages("manager").has(p)), ["reports"]);
  for (const role of ["staff", "viewer"]) assert.deepEqual(["integrations", "lead-sources", "reports"].filter((p) => pages(role).has(p)), [], role);
});

test("each role's menu has the approved pages (D-352): transcripts, the receptionist, automations, team and settings", () => {
  const gated = ["transcripts", "receptionist", "automations", "team", "settings"];
  const shown = (role) => gated.filter((p) => pages(role).has(p));
  assert.deepEqual(shown("owner"), gated);
  assert.deepEqual(shown("admin"), gated);
  assert.deepEqual(shown("manager"), ["transcripts", "receptionist", "automations", "team"]);   // D-383: hours and time off
  assert.deepEqual(shown("staff"), ["transcripts", "team"]);   // the schedule and their own time off
  assert.deepEqual(shown("viewer"), []);
});

test("Settings opens by its address for every role: their own profile and sign in are there", () => {
  assert.match(src("BusinessApp.jsx"), /page === "settings" && nav\.status === "ready" \? \{ page, label: "Settings" \}/);
  assert.match(src("navigation/CrmHeader.jsx"), /settings\/me\/profile/);
});

test("a manager still sees automations, the receptionist and knowledge", () => {
  for (const p of ["automations", "receptionist", "knowledge", "failed", "spam"]) assert.ok(pages("manager").has(p), p);
});

test("the receptionist's settings are read only below admin, with one line saying who changes them", () => {
  // who may change it is the database's answer (can_change), and every control on the page's tabs follows it
  for (const f of ["Overview", "CallRules", "Versions", "BookingRules"]) assert.match(src(`siva/${f}.jsx`), /off = !page\.can_change/, f);
  for (const f of ["Overview", "CallRules"]) {
    const s = src(`siva/${f}.jsx`), controls = [...s.matchAll(/<(Input|Textarea|Checkbox|RadioGroup|Voices|Switch) [^\n]*?(?=<\/|\/>| \/>)/g)].map((m) => m[0]).filter((c) => !/autoFocus|autoComplete="tel"/.test(c));
    assert.ok(controls.length >= 4, `${f}: ${controls.length}`);
    for (const c of controls) assert.match(c, /disabled=\{(off|!page\.can_change)/, `${f}: ${c.slice(0, 80)}`);
    assert.match(s, /Only an owner or admin can change these settings\./);
  }
  assert.match(src("siva/SivaHub.jsx"), /\{seen\.can_change && n > 0 && <Button[^\n]*onClick=\{publish\}/);
  assert.match(src("siva/Versions.jsx"), /\{!off && <Button[^\n]*Restore version/);
});

test("a manager retries a failed run but has no switches or options for automations", () => {
  const s = src("BusinessControls.jsx");
  assert.match(s, /const canChange = \(workspace\) => \["owner", "admin"\]\.includes\(workspace\.role\)/);
  assert.match(s, /\{canEdit && <Switch/); assert.match(s, /\{canEdit && fields\.length > 0/); assert.match(s, /<RunsPanel[^>]*canManage=\{canManage\}/);
});

test("settings: integrations are left out below admin; website forms, lead management and exports are for an owner or admin", () => {
  const s = src("BusinessSettings.jsx");
  assert.match(s, /manage && \{ key: "integrations"/); assert.match(s, /\]\.filter\(Boolean\);\n\}/);
  assert.match(src("settings/crm/LeadsTab.jsx"), /\{ctx\.manage && <Sources ctx=\{ctx\} \/>\}\{ctx\.manage && <Forms ctx=\{ctx\} \/>\}/); assert.match(s, /only\(manage, <LeadSourcesPage/); assert.match(s, /only\(lead, <ReportsPage/);
  assert.match(s, /const allowed = roleIn\(w, MANAGE\);/);
  assert.match(s, /\["Change automations, hours, services, AI receptionist", \["owner", "admin"\]\]/);
  assert.match(src("BusinessDataRights.jsx"), /DATA_RIGHTS_ROLES = \["owner", "admin"\]/);
});

test("no screen tells a manager they can change what the server refuses", () => {
  for (const f of ["settings/crm/SettingsHub.jsx", "settings/crm/HoursTab.jsx", "settings/crm/ServicesTab.jsx", "settings/crm/CommunicationTab.jsx", "settings/crm/LeadsTab.jsx", "settings/crm/SecurityTab.jsx", "BusinessControls.jsx", "staff/StaffHub.jsx", "staff/OnCall.jsx", "staff/Panels.jsx", "staff/staffModel.js", "siva/Overview.jsx", "siva/CallRules.jsx", "siva/Versions.jsx", "siva/BookingRules.jsx", "siva/sivaModel.js", "settings/VoicePanel.jsx", "settings/CrossSellPanel.jsx", "settings/voiceChoices.js"])
    assert.doesNotMatch(src(f), /(owners?, admins? (and|or) managers?|owner or manager) can change/i, f);
});

// CodeAnt on #969: a manager's fieldset is disabled, so what they may still press must be outside it; and the Google card loads
// again when the person's role changes
test("emergencies have no switch on the receptionist's page (AI-4); the Google card has no branch nobody can reach", () => {
  for (const f of ["Overview", "CallRules", "sivaModel"]) assert.doesNotMatch(src(`siva/${f}.${f === "sivaModel" ? "js" : "jsx"}`), /emergency_enabled/, f);
  assert.match(src("siva/CallRules.jsx"), /title="Emergencies"[^\n]*Always on/);
  const m = src("BusinessMore.jsx");
  const card = m.slice(m.indexOf("function GoogleLeadsCard"), m.indexOf("export function IntegrationsPage"));
  assert.match(card, /\}, \[workspace\.id, canManage, version\]\);/);
  assert.match(card, /if \(!canManage \|\| status\.data\?\.missing\) return null;/);
  assert.doesNotMatch(card, /An owner or admin can set this up/);
});

// CodeAnt on #992: Settings opens by address for every role, so what it holds must fit the role
test("Settings by role: staff and viewers open only their profile, notifications and help; the rest is refused in words", async () => {
  const { hasBusinessSettings, refusedFor, settingsFor } = await import("../src/settings/settingsAccess.js");
  const real = [...src("BusinessSettings.jsx").matchAll(/\{ key: "([a-z]+)", label: "[^"]+", icon: "[a-z_]+", items: \[\n([\s\S]*?)\n    \] \}/g)]
    .map(([, key, body]) => ({ key, items: [...body.matchAll(/^      page\("([a-z-]+)"/gm)].map(([, k]) => ({ key: k })) }));
  assert.ok(real.length >= 14 && real.every((c) => c.items.length), "every category of the real page is read");
  const open = (role) => settingsFor(role, real).flatMap((c) => c.items.map((i) => `${c.key}/${i.key}`));
  const every = real.flatMap((c) => c.items.map((i) => `${c.key}/${i.key}`));
  for (const role of ["owner", "admin", "manager"]) { assert.deepEqual(open(role), every, role); assert.equal(hasBusinessSettings(role), true); }
  for (const role of ["staff", "viewer", undefined, "someone"]) {
    assert.deepEqual(open(role), ["me/profile", "me/security", "me/appearance", "me/logout", "notifications/history", "help/center", "help/tickets", "help/status", "help/feedback"], String(role));
    for (const [c, i] of [["billing", "plan"], ["billing", null], ["profile", "info"], ["receptionist", "calls"], ["notifications", "team"]]) assert.equal(refusedFor(role, real, c, i), true, `${role} ${c}/${i}`);
    assert.equal(refusedFor(role, real, "me", "profile"), false); assert.equal(refusedFor(role, real, "nothing", null), false, "an address that isn't one");
  }
  assert.match(src("BusinessSettings.jsx"), /registry=\{settingsFor\(workspace\.role, all\)\}/);
});
