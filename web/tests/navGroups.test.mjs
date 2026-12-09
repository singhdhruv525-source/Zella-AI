// The new menu model (redesign phase 1): five groups, built with the same four checks as today's menu (module, role,
// capability, industry records), run for every one of the 28 industries.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { NEW_GROUPS, buildGroupedNavigation } from "../src/navigation/navGroups.js";
import { makeTerm } from "../src/businessWorkspace.js";

const INDUSTRIES = JSON.parse(readFileSync(new URL("./fixtures/industries.json", import.meta.url), "utf8"));
const CATALOG = ["scheduling", "checkins", "waitlist", "dispatch", "classes", "orders", "money", "access_vault", "tables"];
const MODULES = new Set(["ai-receptionist", "automations", "calendar", "calls", "sms", "email"]);
const ROLES = ["owner", "admin", "manager", "staff", "viewer"];

function access(ind, role = "owner", extra = {}) {
  const capabilities = Object.fromEntries(CATALOG.map((k) => [k, { enabled: ind.on.includes(k) }]));
  return { role, modules: MODULES, recordTypes: [], operationsLabel: null, configured: true, capabilities, ...extra };
}
const ids = (groups) => groups.flatMap((g) => g.items.map((i) => i.id));
const term = makeTerm({});

test("five groups in order with their labels", () => {
  assert.deepEqual(NEW_GROUPS.map((g) => [g.id, g.label]), [
    ["today", "Today"], ["customers", "Customers"], ["inbox", "Inbox"],
    ["receptionist", "Receptionist and growth"], ["team", "Team and settings"],
  ]);
});

for (const ind of INDUSTRIES) {
  test(`${ind.slug}: only its own pages, for every role`, () => {
    for (const role of ROLES) {
      const all = ids(buildGroupedNavigation(access(ind, role), term));
      assert.equal(all.includes("tables"), ind.on.includes("tables"), `${ind.slug} ${role} tables`);
      assert.equal(all.includes("dispatch"), ind.on.includes("dispatch"), `${ind.slug} ${role} dispatch`);
      assert.equal(all.includes("checkins"), ind.on.includes("checkins"), `${ind.slug} ${role} checkins`);
      assert.equal(all.includes("waitlist"), ind.on.includes("waitlist"), `${ind.slug} ${role} waitlist`);
      for (const gone of ["attention", "messages", "transcripts", "failed", "access", "approvals", "security",
        "notifications", "call-rules", "lead-sources", "scorecards", "follow", "record-settings"]) {
        assert.ok(!all.includes(gone), `${ind.slug} ${role} still shows ${gone}`);
      }
      if (role === "viewer") for (const lead of ["spam", "reviews", "money", "drafts"]) assert.ok(!all.includes(lead), `viewer sees ${lead}`);
      for (const g of buildGroupedNavigation(access(ind, role), term)) assert.ok(g.items.length > 0, `${ind.slug} ${role} empty ${g.id}`);
    }
  });
}

test("labels use the industry's words; Calendar stays Calendar", () => {
  const dental = makeTerm({ terminology: { customers: "Patients", leads: "New patients", jobs: "Treatments", staff_plural: "Providers" } });
  const ind = INDUSTRIES.find((i) => i.slug === "hvac");
  const t = makeTerm({ terminology: { jobs: "HVAC jobs", plans: "Service agreements" } });
  const hvac = buildGroupedNavigation(access(ind), t).flatMap((g) => g.items);
  assert.equal(hvac.find((i) => i.id === "dispatch").label, "HVAC jobs");
  assert.equal(hvac.find((i) => i.id === "recurring").label, "Service agreements");
  assert.equal(hvac.find((i) => i.id === "calendar").label, "Calendar");
  const den = buildGroupedNavigation(access(INDUSTRIES.find((i) => i.slug === "dental")), dental).flatMap((g) => g.items);
  assert.equal(den.find((i) => i.id === "customers").label, "Patients");
  assert.equal(den.find((i) => i.id === "leads").label, "New patients");
  assert.equal(den.find((i) => i.id === "team").label, "Providers");
  assert.equal(den.find((i) => i.id === "tasks").label, "Follow ups");
  assert.equal(den.find((i) => i.id === "money").label, "Payments and invoices");
  assert.equal(den.find((i) => i.id === "drafts").label, "To approve");
  assert.equal(den.find((i) => i.id === "knowledge").label, "Questions to answer");
});

test("industry records join the Customers group", () => {
  const ind = INDUSTRIES.find((i) => i.slug === "dental");
  const rec = [{ key: "recalls", plural: "Recalls", enabled: true }, { key: "old", plural: "Old", enabled: false }];
  const groups = buildGroupedNavigation(access(ind, "owner", { recordTypes: rec }), term);
  const customers = groups.find((g) => g.id === "customers").items.map((i) => i.id);
  assert.ok(customers.includes("rec:recalls"));
  assert.ok(!customers.includes("rec:old"));
});

test("no configuration and no capability data: generic words and today's default (all on)", () => {
  const groups = buildGroupedNavigation({ role: "owner", modules: MODULES, recordTypes: [], configured: false }, makeTerm({}));
  const items = groups.flatMap((g) => g.items);
  assert.equal(items.find((i) => i.id === "customers").label, "Customers");
  assert.equal(items.find((i) => i.id === "leads").label, "Leads");
});

// CodeAnt design review on #747 (navGroups.js:50): a page that is a child in today's menu keeps its parent's checks.
// "AI receptionist" (receptionist) sits under the ai-receptionist module there, so without that module it is not in the
// grouped menu either; with it, it is.
test("a child page keeps its parent's module gate in the grouped menu", () => {
  const ind = INDUSTRIES[0];
  const without = new Set([...MODULES].filter((m) => m !== "ai-receptionist"));
  assert.ok(!ids(buildGroupedNavigation(access(ind, "owner", { modules: without }), term)).includes("receptionist"), "no module: no page");
  assert.ok(ids(buildGroupedNavigation(access(ind), term)).includes("receptionist"), "with the module: the page is there");
});

// CRM batch 1 (owner, 9 Dec 2026): with the new menu the phone's work tab says the industry's job word, not "Dispatch".
test("new menu: the phone's work tab uses the job word", async () => {
  const { crmTabs } = await import("../src/navigation/phoneTabs.js");
  const ind = INDUSTRIES.find((i) => i.slug === "hvac");
  const a = access(ind);
  const groups = buildGroupedNavigation(a, makeTerm({ terminology: { jobs: "HVAC jobs" } }));
  const tabs = crmTabs({ groups, capabilities: a.capabilities, industry: "hvac", recordTypes: [] });
  assert.equal(tabs.find((t) => t.page === "dispatch").label, "HVAC jobs");
});

// Owner, 9 Dec 2026 (D-274): calls have their own page, in the Inbox group after the Inbox, behind the calls module.
test("Calls is its own page: Inbox, Calls, Callbacks; only with the calls module", () => {
  const ind = INDUSTRIES.find((i) => i.slug === "dental");
  const inbox = buildGroupedNavigation(access(ind), term).find((g) => g.id === "inbox").items.map((i) => i.id);
  assert.deepEqual(inbox.slice(0, 3), ["inbox", "calls", "callbacks"]);
  const noCalls = buildGroupedNavigation(access(ind, "owner", { modules: new Set(["ai-receptionist", "calendar", "sms", "email"]) }), term)
    .flatMap((g) => g.items.map((i) => i.id));
  assert.ok(!noCalls.includes("calls"));
  for (const role of ROLES) assert.ok(buildGroupedNavigation(access(ind, role), term).flatMap((g) => g.items.map((i) => i.id)).includes("calls"), role);
});
