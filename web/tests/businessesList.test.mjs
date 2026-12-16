// The admin Businesses list (UI-03, UI-04, BIZ-15, BIZ-16, BIZ-23, BIZ-24, BIZ-27, BIZ-29): stage labels from the
// wizard's resume step, setup done for suspended businesses, the cell wording, the fallback for an older server, and
// that the web app and the server put each business in the same stage.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";
import { STAGE_LABELS, businessState, stageLabel } from "../src/ownerFormat.js";
import { RESUME_AT, WIZARD_STEPS, resumeStep } from "../src/wizardProgress.js";
import {
  EMPTY_FILTERS, withResume, hasFilters, isUnknownAction, formatRelative, lastCallLabel, legacyList, planCell, shortDate, stageCell, listRequest, ownerCell, planLabel, problemSummary,
  legacyFilters, legacyIgnores, readList, rowActions, subscriptionLabel, unavailableNote,
} from "../src/businessList.js";

const fn = (name) => new URL(`../supabase/functions/owner-provision-business/${name}`, import.meta.url);
const toUrl = (src) => "data:text/javascript;base64," + Buffer.from(src).toString("base64");
const settingsUrl = toUrl(stripTypeScriptTypes(readFileSync(fn("settings.ts"), "utf8")));
const usersUrl = toUrl(stripTypeScriptTypes(readFileSync(fn("users.ts"), "utf8")));
const server = await import(toUrl(stripTypeScriptTypes(readFileSync(fn("businesses.ts"), "utf8"))
  .replace('"./settings.ts"', JSON.stringify(settingsUrl)).replace('"./users.ts"', JSON.stringify(usersUrl))));
const { PERMISSIONS } = await import(settingsUrl);

test("a draft's stage label names the step the wizard reopens at (BIZ-27)", () => {
  for (const [status, key] of Object.entries(RESUME_AT)) {
    if (key === "review") continue;
    const step = WIZARD_STEPS.find((s) => s.key === key);
    assert.ok(step, `${status} reopens at a real step`);
    assert.equal(STAGE_LABELS[status], `Draft, next step: ${step.label}`);
  }
  // journey order (owner decision, 1 Dec 2026): Phone comes after the owner
  // step 3 in parts (D-302): its first part is called Phone number
  assert.equal(stageLabel("owner_setup"), "Draft, next step: Phone number");
  assert.equal(stageLabel("industry_setup"), "Draft, next step: Phone number");
  assert.equal(stageLabel("automation_setup"), "Draft, next step: CRM setup");
  // an older status the wizard doesn't know reopens at the first step, and says so (never the raw value)
  assert.equal(resumeStep("plan_setup").key, "business");
  assert.equal(stageLabel("plan_setup"), "Draft, next step: Business");
  assert.equal(stageLabel(null), "Draft");
  for (const [status, label] of [["testing", "Setup complete"], ["ready", "Ready to go live"], ["active", "Live"], ["paused", "Paused"], ["failed", "Failed"], ["suspended", "Suspended"], ["cancelled", "Canceled"]]) {
    assert.equal(stageLabel(status), label);
  }
});

test("the wizard reads its steps and resume points from wizardProgress.js", () => {
  // the step list moved to wizard/options.js when the wizard was split into one file per step (29 Nov 2026)
  const options = readFileSync(new URL("../src/wizard/options.js", import.meta.url), "utf8");
  assert.match(options, /export const STEPS = WIZARD_STEPS;/);
  assert.match(options, /Object\.entries\(RESUME_AT\)/);
  const wizard = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  // the steps shown are worked out in the wizard from the same list (Locations only when the plan allows more, 2 Dec 2026)
  assert.match(wizard, /import \{ DAYS, STEPS as ALL_STEPS \} from "\.\/wizard\/options";/);
  assert.match(wizard, /visibleSteps\(ALL_STEPS, \{ locations: locationsOn, texting: textingOn \}\)/);
  assert.match(wizard, /Object\.entries\(RESUME_AT\)/);
  for (const f of [wizard, options]) assert.doesNotMatch(f, /owner_setup: STEP\./, "no second copy of the resume map");
});

test("setup done follows onboarding_status, even when suspended or canceled (BIZ-24)", () => {
  assert.deepEqual(businessState({ onboarding_status: "active", suspended_at: "2026-10-01" }), { key: "suspended", label: "Suspended", tone: "danger", done: true });
  assert.equal(businessState({ onboarding_status: "testing", cancelled_at: "2026-10-01" }).done, true);
  assert.equal(businessState({ onboarding_status: "owner_setup", suspended_at: "2026-10-01" }).done, false);
  assert.equal(businessState({ onboarding_status: "paused" }).key, "paused");
  assert.equal(businessState({ onboarding_status: "failed" }).key, "failed");
  const cancelling = businessState({ onboarding_status: "active", cancel_at: "2026-12-01T12:00:00Z" });
  assert.equal(cancelling.cancelling, true);
  assert.equal(cancelling.key, "live");
  assert.match(cancelling.label, /^Live, cancels /);
});

test("the web app and the server put every business in the same stage", () => {
  const statuses = ["started", "business_info", "owner_setup", "industry_setup", "ai_setup", "communications_setup", "automation_setup",
    "testing", "ready", "active", "paused", "failed", "plan_setup", "calendar_setup", "team_setup", "customer_import", null];
  for (const onboarding_status of statuses) {
    for (const extra of [{}, { suspended_at: "x" }, { cancelled_at: "y" }, { cancel_at: "2026-12-01" }, { suspended_at: "x", cancel_at: "z" }]) {
      const b = { onboarding_status, ...extra };
      const s = businessState(b);
      assert.equal(server.stageOf(b), s.key, JSON.stringify(b));
      assert.equal(server.setupDone(onboarding_status), s.done, JSON.stringify(b));
      assert.equal(server.isCancelling(b), Boolean(s.cancelling), JSON.stringify(b));
    }
  }
});

test("plan, subscription, last call and problems read plainly (BIZ-16, UI-03)", () => {
  assert.equal(planLabel({ tier: "pro", version: 2 }), "Pro, v2");
  assert.equal(planLabel({ tier: "base", version: 1 }), "Base, v1");
  assert.equal(planLabel(null), "No plan");
  assert.equal(planLabel(undefined), "Not available");
  assert.equal(subscriptionLabel({ status: "past_due" }), "Subscription: Past due");
  assert.equal(subscriptionLabel(null), "No subscription");
  assert.equal(subscriptionLabel(undefined), "Subscription: Not available");
  assert.equal(lastCallLabel(null), "No calls yet");
  assert.equal(lastCallLabel(undefined), "Not available");
  assert.equal(lastCallLabel(new Date().toISOString()), "Just now");
  assert.deepEqual(problemSummary({ count: 0, items: [] }).label, "No problems");
  assert.deepEqual(problemSummary(null).label, "Not available");
  const two = problemSummary({ count: 2, items: [{ title: "A payment failed", severity: "urgent" }, { title: "x", severity: "warning" }] });
  assert.deepEqual([two.label, two.tone, two.detail], ["2 open", "danger", "A payment failed"]);
  assert.equal(problemSummary({ count: 1, items: [{ title: "y", severity: "warning" }] }).tone, "warning");
});

test("the owner cell says it once when nobody is invited", () => {
  assert.deepEqual(ownerCell(null), { title: "No owner invited yet", sub: "", status: null });
  assert.deepEqual(ownerCell({ name: "Sam Rivera", email: "sam@example.test", status: "accepted", expired: false }), { title: "Sam Rivera", sub: "sam@example.test", status: "accepted" });
  assert.deepEqual(ownerCell({ name: null, email: "sam@example.test", status: "sent", expired: true }), { title: "sam@example.test", sub: "", status: "expired" });
});

test("View is the main action once setup is done; setup buttons need businesses.manage (BIZ-23, UI-03)", () => {
  assert.deepEqual(rowActions({ stage: "live", setupDone: true }, true), { main: "view", setup: "Edit setup" });
  assert.deepEqual(rowActions({ stage: "suspended", setupDone: true }, true), { main: "view", setup: "Edit setup" });
  assert.deepEqual(rowActions({ stage: "draft", setupDone: false }, true), { main: "setup", setup: "Continue setup" });
  assert.deepEqual(rowActions({ stage: "draft", setupDone: false }, false), { main: "view", setup: null });
  assert.deepEqual(rowActions({ stage: "live", setupDone: true }, false), { main: "view", setup: null });
  assert.deepEqual(rowActions({ stage: "cancelled", setupDone: true }, true), { main: "view", setup: null });
  assert.deepEqual(rowActions({ stage: "draft", onboarding_status: "testing" }, true), { main: "view", setup: "Edit setup" });
  // the server refuses finishing setup while a business is suspended (CodeAnt on #812): no Continue setup then
  assert.deepEqual(rowActions({ stage: "suspended", setupDone: false }, true), { main: "view", setup: null });
});

test("the request carries only the filters that are set", () => {
  assert.deepEqual(listRequest("  sam ", EMPTY_FILTERS, 0), { q: "sam", sort: "newest", page: 0, size: 25 });
  assert.deepEqual(listRequest("", { ...EMPTY_FILTERS, stage: "live", plan: "pro", problem: true, industryId: "i1", sort: "name" }, 3),
    { q: "", sort: "name", page: 3, size: 25, stage: "live", plan: "pro", problem: true, industryId: "i1" });
  assert.equal(hasFilters(" ", EMPTY_FILTERS), false);
  assert.equal(hasFilters("", { ...EMPTY_FILTERS, problem: true }), true);
});

test("only an older server's Unknown action falls back; an odd answer is an error, never an empty list", () => {
  assert.equal(isUnknownAction(Object.assign(new Error("Unknown action"), { status: 400 })), true);
  assert.equal(isUnknownAction(Object.assign(new Error("Unknown action"), { status: 500 })), false);
  assert.equal(isUnknownAction(Object.assign(new Error("Something went wrong"), { status: 400 })), false);
  assert.equal(isUnknownAction(new Error("Failed to fetch")), false);
  assert.throws(() => readList({}), /Businesses didn't load\. Try again\./);
  assert.throws(() => readList({ rows: [] }), /Businesses didn't load\. Try again\./);
  assert.throws(() => readList({ rows: [], total: 0 }), /Businesses didn't load\. Try again\./, "a missing industry list is unreadable, not an empty one");
  assert.throws(() => legacyList({ businesses: [] }, "", EMPTY_FILTERS, 0), /Businesses didn't load\. Try again\./, "the older list without industries is unreadable too");
  const ok = readList({ rows: [{ id: "a" }], total: 30, page: 1, industries: [], stats: { totalBusinesses: 30 }, unavailable: ["lastCalls"] });
  assert.deepEqual([ok.mode, ok.total, ok.page, ok.unavailable], ["server", 30, 1, ["lastCalls"]]);
});

test("the older server's list is filtered, sorted and paged here, with plans and problems unknown", () => {
  const businesses = Array.from({ length: 30 }, (_, i) => ({
    id: `b${i}`, name: `Shop ${String(i).padStart(2, "0")}`, industry_id: i % 2 ? "i2" : "i1", onboarding_status: i % 3 ? "owner_setup" : "active",
    created_at: new Date(Date.UTC(2026, 0, 1 + i)).toISOString(), invitations: i === 4 ? [{ owner_name: "Ana", email: "ana@example.test", status: "sent" }] : [],
    subscriptions: i === 4 ? [{ status: "trial" }] : [],
  }));
  const data = { businesses, industries: [{ id: "i1", name: "Plumbing" }, { id: "i2", name: "Dental" }], stats: { totalBusinesses: 30, provisioningIssues: 0 } };
  const first = legacyList(data, "", EMPTY_FILTERS, 0);
  assert.deepEqual([first.mode, first.total, first.rows.length, first.rows[0].name], ["legacy", 30, 25, "Shop 29"]);
  assert.deepEqual(legacyList(data, "", EMPTY_FILTERS, 1).rows.length, 5);
  assert.equal(legacyList(data, "", EMPTY_FILTERS, 9).page, 1);   // past the end: the last page
  const ana = legacyList(data, "ana@", EMPTY_FILTERS, 0);
  assert.deepEqual(ana.rows.map((r) => r.id), ["b4"]);
  assert.deepEqual(ana.rows[0].owner, { name: "Ana", email: "ana@example.test", status: "sent", expired: false });
  assert.deepEqual(ana.rows[0].subscription, { status: "trial" });
  assert.equal(ana.rows[0].plan, undefined);
  assert.equal(ana.rows[0].problems, undefined);
  assert.equal(legacyList(data, "", { ...EMPTY_FILTERS, stage: "live" }, 0).total, 10);
  assert.equal(legacyList(data, "", { ...EMPTY_FILTERS, industryId: "i2" }, 0).total, 15);
  assert.equal(legacyList(data, "", { ...EMPTY_FILTERS, sort: "name" }, 0).rows[0].name, "Shop 00");
  assert.equal(legacyList(data, "dental", EMPTY_FILTERS, 0).total, 15);   // the industry name is searched
  assert.deepEqual(first.unavailable, ["plans", "problems", "lastCalls"]);
  assert.throws(() => legacyList({}, "", EMPTY_FILTERS, 0), /Businesses didn't load\. Try again\./);
});

test("businesses_list needs businesses.view and is wired in; dashboard_data no longer sends members (BIZ-29)", () => {
  assert.equal(PERMISSIONS.businesses_list, "businesses.view");
  const index = readFileSync(fn("index.ts"), "utf8");
  assert.match(index, /businesses_list: async \(\) => \{\s*await processCancellations\(adminClient\);/);
  const dash = index.slice(index.indexOf('if (action === "dashboard_data")'), index.indexOf("const handlers: Record<string"));
  assert.ok(dash.length > 500);
  for (const gone of ["business_members", "totalMembers", "totalSubscriptions", "members:"]) assert.ok(!dash.includes(gone), `dashboard_data still has ${gone}`);
  // what Offers, the setup wizard and an older web app still read
  for (const kept of ['from("businesses")', 'from("industries")', 'from("business_invitations")', 'from("subscriptions")', "invitations:", "subscriptions:", "pendingInvitations", "provisioningIssues"]) {
    assert.ok(dash.includes(kept), `dashboard_data lost ${kept}`);
  }
});

test("the Businesses page has no marketing banner and gates its write buttons (UI-04, BIZ-23)", () => {
  const page = readFileSync(new URL("../src/BusinessesPage.jsx", import.meta.url), "utf8");
  const shell = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
  assert.ok(!page.includes("owner-info-banner") && !shell.includes("owner-info-banner"));
  assert.ok(!page.includes("One platform. Separate business workspaces."));
  // the kit's primary button (D-283): a Button with no variant is the midnight primary
  assert.match(page, /action=\{canManage \? \{ label: "Create business", icon: "add", onClick: onCreate, phoneBar: true \} : null\}/);
  assert.match(shell, /canManage=\{can\("businesses\.manage"\)\}/);
  assert.match(shell, /onCreateBusiness=\{can\("businesses\.manage"\) \?/);
  assert.match(shell, /can=\{can\}/);
});

test("B2-08: when the older list takes over, plan, problem and 'most problems' are dropped, not silently ignored", () => {
  const set = { ...EMPTY_FILTERS, industryId: "i1", plan: "pro", problem: true, sort: "problems" };
  assert.equal(legacyIgnores(set), true);
  const dropped = legacyFilters(set);
  assert.deepEqual(dropped, { ...EMPTY_FILTERS, industryId: "i1" });
  assert.equal(legacyIgnores(dropped), false);
  assert.equal(legacyFilters({ ...EMPTY_FILTERS, sort: "name" }).sort, "name");
  const page = readFileSync(new URL("../src/BusinessesPage.jsx", import.meta.url), "utf8");
  assert.match(page, /legacyIgnores\(f\)\) \{ f = legacyFilters\(f\); setFiltersState\(legacyFilters\)/);
});

test("the couldn't be loaded notice reads as a sentence and says only what the page shows", () => {
  assert.equal(unavailableNote(new Set(["plans"])), "Plans show as Not available. Refresh to try again.");
  assert.equal(unavailableNote(new Set(["plans", "subscriptions"])), "Plans and subscriptions show as Not available. Refresh to try again.");
  assert.equal(unavailableNote(new Set(["subscriptions", "problems", "lastCalls"])), "Subscriptions, problems and last calls show as Not available. Refresh to try again.");
  assert.equal(unavailableNote(new Set()), "");
});

test("the business detail page uses the list's setup done rule, so a paused business offers Edit setup (BIZ-24)", () => {
  const detail = readFileSync(new URL("../src/BusinessDetails.jsx", import.meta.url), "utf8");
  assert.match(detail, /isSetupDone\(b\.onboarding_status\)/);
  assert.doesNotMatch(detail, /\["testing", "ready", "active"\]\.includes/);
});

// The four number cards became the summary line and Needs you chips (owner decision, 1 Dec 2026): their counts still
// read with the thousands separator, like the footer.
test("the summary's counts format like the footer", async () => {
  const { listSummary } = await import("../src/businessList.js");
  assert.equal(listSummary({ totalBusinesses: 1200, live: 1000 }), "1,200 businesses, 1,000 live.");
  const chips = readFileSync(new URL("../src/admin/spaces/NeedsChips.jsx", import.meta.url), "utf8");
  assert.match(chips, /row\.count\.toLocaleString\(\)/);
});

test("relative times and short dates read in words", () => {
  const now = Date.parse("2026-11-16T15:00:00Z");
  const ago = (ms) => new Date(now - ms).toISOString();
  assert.equal(formatRelative(ago(30 * 1000), now), "Just now");
  assert.equal(formatRelative(ago(60 * 1000), now), "1 minute ago");
  assert.equal(formatRelative(ago(5 * 60 * 1000), now), "5 minutes ago");
  assert.equal(formatRelative(ago(3 * 3600 * 1000), now), "3 hours ago");
  assert.equal(formatRelative(ago(30 * 3600 * 1000), now), "Yesterday");
  assert.equal(formatRelative(ago(10 * 86400 * 1000), now), "10 days ago");
  assert.doesNotMatch(formatRelative(ago(10 * 86400 * 1000), now), / d ago/);
  assert.equal(formatRelative("not a date", now), "Not available");
  assert.equal(shortDate(null), "");
  assert.match(shortDate("2026-11-16T12:00:00Z", new Date("2026-11-20T00:00:00Z")), /Nov/);
  assert.doesNotMatch(shortDate("2026-11-16T12:00:00Z", new Date("2026-11-20T00:00:00Z")), /2026/);
  assert.match(shortDate("2025-11-16T12:00:00Z", new Date("2026-11-20T00:00:00Z")), /2025/);
});

test("the stage cell is one word with the next step below", () => {
  assert.deepEqual(stageCell({ onboarding_status: "owner_setup" }).label, "Draft");
  assert.match(stageCell({ onboarding_status: "owner_setup" }).note, /^Next: /);
  assert.doesNotMatch(stageCell({ onboarding_status: "owner_setup" }).note, /&/);
  assert.deepEqual(stageCell({ onboarding_status: "active" }), { label: "Live", tone: "success", note: "" });
  assert.equal(stageCell({ onboarding_status: "active", suspended_at: "2026-11-01" }).label, "Suspended");
  const cancelling = stageCell({ onboarding_status: "active", cancel_at: "2026-12-01T12:00:00Z" });
  assert.deepEqual([cancelling.label, cancelling.tone], ["Live", "warning"]);
  assert.match(cancelling.note, /^Cancels /);
});

test("the plan cell merges plan and subscription", () => {
  assert.deepEqual(planCell(null, null), { label: "No plan", none: true, note: "", sub: null });
  assert.deepEqual(planCell({ tier: "pro", version: 2, billing_interval: "monthly" }, { status: "past_due" }), { label: "Pro, v2", note: "Monthly", sub: "Past due" });
  assert.equal(planCell(undefined, undefined).label, null);
});

// Page 2 of the admin redesign: the list reads zella_admin_businesses_page first (one database read), and only a server
// without it falls back to businesses_list, then to the legacy path.
test("functionMissing: only a server without the function", async () => {
  const { functionMissing } = await import("../src/businessList.js");
  assert.equal(functionMissing({ code: "PGRST202" }), true);
  assert.equal(functionMissing({ message: "Could not find the function public.zella_admin_businesses_page(p) in the schema cache" }), true);
  assert.equal(functionMissing({ code: "P0001", message: "NOT_ALLOWED" }), false);
  assert.equal(functionMissing(null), false);
});

test("readList keeps each row's and industry's identity and the new live and drafts counts", async () => {
  const { readList } = await import("../src/businessList.js");
  const identity = { tint: "#E3F7F2", deep: "#7FC9B5", ink: "#1D4D40", art: "dental" };
  const l = readList({ total: 1, page: 0, rows: [{ id: "b", identity }], industries: [{ id: "i", identity, businesses: 1 }], stats: { live: 3, drafts: 1 } });
  assert.deepEqual(l.rows[0].identity, identity);
  assert.equal(l.industries[0].businesses, 1);
  assert.equal(l.stats.live, 3);
  assert.equal(l.stats.drafts, 1);
});

test("the list asks the database first, and businesses_list only when the function is missing", () => {
  const page = readFileSync(new URL("../src/BusinessesPage.jsx", import.meta.url), "utf8");
  const a = page.indexOf('rpc("zella_admin_businesses_page", { p: listRequest(q, f, p) })');
  const b = page.indexOf('callOwnerFunction("businesses_list"');
  assert.ok(a > 0, "reads the database function");
  assert.ok(b > a, "businesses_list comes after it");
  assert.match(page.slice(a, b), /functionMissing\(err\)/);
  assert.match(page, /noFunction\.current = true/);
});

test("the card names the step the wizard opens: the resume read through savedResume (owner decision, 4 Dec 2026)", () => {
  const draft = { onboarding_status: "communications_setup" };
  const resume = { status: "communications_setup", savedSteps: { business: "t", owner: "t", integrations: "t", receptionist: "t" }, savedFrom: "started", liveSyncPending: {}, planSaved: true };
  assert.deepEqual(stageCell(draft, resume), { label: "Draft", tone: "warning", note: "Next: Hours and services" });
  // the plan right after Business (D-311): a draft without a saved plan opens at Plan and pricing
  assert.equal(stageCell(draft, { ...resume, planSaved: false }).note, "Next: Plan and pricing");
  assert.equal(stageCell(draft, { ...resume, liveSyncPending: { receptionist: "t" } }).note, "Next: AI receptionist");
  assert.equal(stageCell(draft).note, "Next: AI receptionist", "before the resume read answers: the status ladder's guess");
});

test("the list asks the resume read for its page's drafts and gives each card its answer; until then it says it is checking, and a failure says the step is unavailable", () => {
  const page = readFileSync(new URL("../src/BusinessesPage.jsx", import.meta.url), "utf8");
  assert.match(page, /const drafts = next\.rows\.filter\(\(r\) => !setupDone\(r\.onboarding_status\) && !r\.cancelled_at\)\.map\(\(r\) => r\.id\);/);
  assert.match(page, /rpc\("zella_admin_setup_resume", \{ p_ids: drafts \}\)/);
  assert.match(page, /const stage = stageCell\(b, b\.resume\);/);
  assert.match(page, /\{stage\.note && <small className="[^"]*">\{stage\.note\}<\/small>\}/, "the card shows the step the wizard opens");
  assert.equal(withResume([{ id: "a" }, { id: "b" }], [{ id: "a", status: "ai_setup" }]).map((r) => r.resume?.status ?? null).join(","), "ai_setup,");
});

// #182 4794949622: while the resume read runs the card says it is checking, and a failed read says the next step isn't
// available, never the status ladder's guess shown as the answer (UX-1)
import { markResume, nextStepNote } from "../src/businessList.js";
test("the next step while the resume read runs, and when it fails", () => {
  const draft = { onboarding_status: "communications_setup" };
  assert.equal(stageCell(draft, "loading").note, "Next step: checking…");
  assert.equal(stageCell(draft, "failed").note, "Next step not available. Open setup to see it.");
  assert.equal(nextStepNote("communications_setup", "failed"), "Next step not available. Open setup to see it.");
  assert.equal(nextStepNote("communications_setup", { status: "communications_setup", savedSteps: { business: "t", owner: "t", integrations: "t", receptionist: "t" }, savedFrom: "started", liveSyncPending: {}, planSaved: true }), "Next: Hours and services");
  const rows = markResume([{ id: "a" }, { id: "b", resume: { status: "ai_setup" } }, { id: "c" }], ["a", "b"], "failed");
  assert.deepEqual(rows.map((r) => r.resume ?? null), ["failed", { status: "ai_setup" }, null], "only the drafts asked for, never over an answer");
  const page = readFileSync(new URL("../src/BusinessesPage.jsx", import.meta.url), "utf8");
  assert.match(page, /rows: markResume\(next\.rows, drafts, "loading"\)/);
  assert.match(page, /setList\(\(l\) => \(l && l\.key === key \? \{ \.\.\.l, rows: markResume\(l\.rows, drafts, "failed"\) \} : l\)\);/);
});

test("CodeAnt on #814: Settings, Onboarding offers no Continue setup for a suspended draft (the server refuses it)", () => {
  const panel = readFileSync(new URL("../src/settings/panels/Onboarding.jsx", import.meta.url), "utf8");
  assert.match(panel, /\{!b\.suspended_at && <button type="button" className="zs-btn sm" onClick=\{\(\) => openSetup\(b\.id\)\}>Continue setup<\/button>\}/);
  // onboarding_overview sends whether each draft is suspended
  const edge = readFileSync(new URL("../supabase/functions/owner-provision-business/settings.ts", import.meta.url), "utf8");
  const fn = edge.slice(edge.indexOf("onboarding_overview: async"), edge.indexOf("billing_overview: async"));
  assert.match(fn, /select\("id, name, onboarding_status, suspended_at, industry_id,/);
  assert.match(fn, /return \{ id, name: b\.name, onboarding_status: b\.onboarding_status, suspended_at: b\.suspended_at \?\? null,/);
});

// CodeAnt on #846 (wizardProgress.js:14): Plan comes right after Business (D-311) and its save doesn't move the ladder,
// so a draft with Business saved and no resume answer names Plan, never Owner past a required plan that may be unsaved
test("the ladder's guess after Business names Plan and pricing", () => {
  assert.equal(nextStepNote("business_info"), "Next: Plan and pricing");
  assert.equal(nextStepNote("started"), "Next: Business");
});
