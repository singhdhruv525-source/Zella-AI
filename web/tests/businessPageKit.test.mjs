// One business's page in the kit's User Profile layout (owner-approved mock-up web/src/dev/KitBusinessProfile.jsx):
// the header card's badges, line, facts and Edit setup button (business/header.js), the tab row (tabRow), the compact
// Ready to go live checklist (journey.js firstChecks), Recent calls (business/recentCalls.js) and the live stat cards
// (vitals.js liveTiles). Pure functions first, then the wiring in the page's source.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { headerView, tabRow } from "../src/business/header.js";
import { firstChecks } from "../src/business/journey.js";
import { RECENT_CALLS, recentCallRows, recentCallsState, recentCallsArgs } from "../src/business/recentCalls.js";
import { liveTiles, setupTiles } from "../src/business/vitals.js";
import { DETAIL_TABS } from "../src/business/tabs.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

// a business_detail answer: its stage, its go live checks, its receptionist
// done checks use real keys, one per journey step first, so a business with nothing open has every step checked
// (the activation report's own keys, zella_activation_report: CodeAnt on #804 found readiness-only keys here)
// ordered so the first five done cover every journey step the checklist answers (owner, phone, test call, voice)
const REAL = ["owner", "identity", "phone", "test_call", "assistant", "agent", "transfer", "knowledge", "automations", "payment"];
// a live business's readiness ladder (zella_business_readiness): the steps only it answers, all done
const LADDER = ["steps", "hours", "records", "capabilities", "voice", "receptionist"].map((key) => ({ key, ok: true, detail: "Done" }));
const checks = (open, done) => [...Array(open)].map((_, i) => ({ key: `x${i}`, ok: false, label: `Open ${i}` }))
  .concat([...Array(done)].map((_, i) => ({ key: REAL[i] ?? `d${i}`, ok: true, label: `Done ${i}` })));
const detail = ({ status = "communications_setup", open = 2, done = 1, receptionist = "missing", extra = {}, report = true } = {}) => ({
  business: { id: "b1", name: "Example Pipe Pros", onboarding_status: status, is_active: true, timezone: "America/New_York", country: "US", city: null,
    created_at: "2026-12-13T16:00:00Z", ...extra },
  industryName: "Plumbing",
  receptionist: { status: receptionist },
  numbers: { available: true, rows: [] },
  activation: report ? { available: true, report: { live: status === "active", checks: checks(open, done) } } : { available: false, notAllowed: true },
  ...(status === "active" ? { readiness: { available: true, report: { checks: LADDER } } } : {}),
});
const can = { canManage: true, canLifecycle: true };

// ---------------------------------------------------------------- the header
test("badges: Setting up with the open checks before live; checks it can't see are said, never counted as open", () => {
  const h = headerView(detail({ open: 12, done: 2 }), can);
  assert.equal(h.phase, "setup");
  assert.deepEqual(h.badges, [{ tone: "warning", label: "Setting up" }, { tone: "neutral", label: "12 of 14 checks open" }]);
  assert.deepEqual(headerView(detail({ report: false }), can).badges, [{ tone: "warning", label: "Setting up" }, { tone: "neutral", label: "Checks not shown" }]);
  assert.deepEqual(headerView(detail({ open: 1, done: 0 }), can).badges[1], { tone: "neutral", label: "1 of 1 check open" });
  // CodeAnt on #804: without businesses.manage only the ladder comes back (checks.partial): never "N of M" as the whole
  const part = detail({ report: false });
  part.readiness = { available: true, report: { checks: [{ key: "owner", ok: false, detail: "Not yet" }, { key: "phone", ok: true, detail: "Done" }] } };
  assert.deepEqual(headerView(part, can).badges[1], { tone: "neutral", label: "1 of the 2 checks shown open" });
});

test("badges: Live only when the honest status says so (statusOf); open checks and an AI receptionist that is off are said", () => {
  assert.deepEqual(headerView(detail({ status: "active", open: 0, done: 5, receptionist: "active" }), can).badges, [{ tone: "success", label: "Live" }]);
  const h = headerView(detail({ status: "active", open: 2, done: 3, receptionist: "active" }), can);
  assert.equal(h.phase, "live");
  assert.deepEqual(h.badges, [{ tone: "warning", label: "Live, 2 checks open" }]);
  assert.deepEqual(headerView(detail({ status: "active", open: 0, done: 5, receptionist: "paused" }), can).badges, [{ tone: "warning", label: "Live, AI receptionist off" }]);
});

test("badges: suspended, canceled and canceling each say so", () => {
  const s = headerView(detail({ status: "active", extra: { suspended_at: "2026-12-01T00:00:00Z" } }), can);
  assert.equal(s.phase, "suspended");
  assert.deepEqual(s.badges, [{ tone: "danger", label: "Suspended" }]);
  const c = headerView(detail({ status: "active", extra: { cancelled_at: "2026-12-01T00:00:00Z" } }), can);
  assert.equal(c.phase, "cancelled");
  assert.deepEqual(c.badges, [{ tone: "neutral", label: "Canceled" }]);
  // canceling while live: the status keeps the date; while setting up: its own badge
  // the day in this machine's own zone, as the page says it (Jan 1 in UTC+14), never a fixed Dec 31
  const day = new Date("2026-12-31T12:00:00Z").toLocaleDateString("en-US", { month: "short", day: "numeric" });
  assert.equal(headerView(detail({ status: "active", open: 0, done: 5, receptionist: "active", extra: { cancel_at: "2026-12-31T12:00:00Z" } }), can).badges[0].label, `Live, cancels ${day}`);
  const setupCancel = headerView(detail({ extra: { cancel_at: "2026-12-31T12:00:00Z" } }), can).badges;
  assert.equal(setupCancel.at(-1).tone, "warning");
  assert.match(setupCancel.at(-1).label, /^Cancels /);
  const susCancel = headerView(detail({ extra: { suspended_at: "2026-12-01T00:00:00Z", cancel_at: "2026-12-31T12:00:00Z" } }), can).badges;
  assert.match(susCancel.at(-1).label, /^Cancels /);
});

test("the line: industry, workspace and AI receptionist in words, joined with commas", () => {
  assert.equal(headerView(detail(), can).line, "Plumbing, workspace active, AI receptionist not set up");
  assert.equal(headerView(detail({ receptionist: "active" }), can).line, "Plumbing, workspace active, AI receptionist on");
  assert.equal(headerView(detail({ receptionist: "paused", extra: { is_active: false } }), can).line, "Plumbing, workspace inactive, AI receptionist off");
  assert.doesNotMatch(headerView(detail(), can).line, /·/);
  // suspending or canceling leaves is_active as it was, so the line follows the business's state (CodeAnt on #812)
  assert.equal(headerView(detail({ extra: { suspended_at: "2026-12-01T00:00:00Z" } }), can).line, "Plumbing, workspace suspended, AI receptionist not set up");
  assert.equal(headerView(detail({ extra: { cancelled_at: "2026-12-01T00:00:00Z" } }), can).line, "Plumbing, workspace canceled, AI receptionist not set up");
});

test("the facts: the business's number when it has one, the place, the time zone in words, and Added (no made-up live date)", () => {
  const none = headerView(detail(), can).meta;
  assert.deepEqual(none.map((m) => m.key), ["place", "zone", "date"]);
  assert.equal(none.find((m) => m.key === "place").text, "US");
  assert.equal(none.find((m) => m.key === "zone").text, "Eastern Time (New York)");
  assert.match(none.find((m) => m.key === "date").text, /^Added /);
  const withNumber = detail({ status: "active", extra: { city: "Austin" } });
  withNumber.numbers = { available: true, rows: [{ e164: "+15555550100", status: "active" }] };
  const m = headerView(withNumber, can).meta;
  assert.deepEqual(m.map((x) => x.key), ["phone", "place", "zone", "date"]);
  assert.equal(m[0].text, "(555) 555 0100");
  assert.equal(m[1].text, "Austin, US");
  // business_detail has no go live date, so a live business says Added too
  assert.match(m[3].text, /^Added /);
  assert.ok(!headerView(withNumber, can).meta.some((x) => /Live since/.test(x.text)));
  // CodeAnt on #804: numbers come newest first and include paused ones; the header names an active number, and a
  // business with none active says its number's status, never a paused number as if it answered
  const mixed = detail({ status: "active" });
  mixed.numbers = { available: true, rows: [{ e164: "+15555550199", status: "paused" }, { e164: "+15555550100", status: "active" }] };
  assert.equal(headerView(mixed, can).meta[0].text, "(555) 555 0100");
  const paused = detail({ status: "active" });
  paused.numbers = { available: true, rows: [{ e164: "+15555550199", status: "paused" }] };
  assert.equal(headerView(paused, can).meta[0].text, "(555) 555 0199, paused");
});

test("CodeAnt on #804: Refresh reloads the staff notes, and an older business_detail read never overwrites a newer one", () => {
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /<NotesCard businessId=\{businessId\} reloadWith=\{data\} \/>/);
  const notes = src("business/NotesCard.jsx");
  assert.match(notes, /export default function NotesCard\(\{ businessId, reloadWith \}\)/);
  assert.match(notes, /useLoad\(\(\) => rpc\("zella_admin_business_notes", \{ p_business_id: businessId, p_limit: 50 \}\), \[businessId, reloadWith\]\)/);
  const page = src("BusinessDetails.jsx");
  const load = page.slice(page.indexOf("const load = useCallback("), page.indexOf("}, [businessId]);", page.indexOf("const load = useCallback(")));
  assert.match(load, /const mine = \+\+loadSeq\.current;/);
  assert.match(load, /const answer = await callOwnerFunction\("business_detail", \{ businessId \}\);\s*if \(mine === loadSeq\.current\) setData\(answer\);/);
  assert.match(load, /if \(mine === loadSeq\.current\) \{ setError\(friendlyError\(err\)\);/);
  assert.match(load, /if \(mine === loadSeq\.current\) setLoading\(false\);/);
});

test("Edit setup: the primary button only while setting up, outline once live; the same gates as before", () => {
  assert.deepEqual(headerView(detail(), can).edit, { label: "Continue setup", primary: true, disabled: false, title: undefined });
  assert.deepEqual(headerView(detail({ status: "testing" }), can).edit, { label: "Edit setup", primary: true, disabled: false, title: undefined });
  assert.deepEqual(headerView(detail({ status: "active" }), can).edit, { label: "Edit setup", primary: false, disabled: false, title: undefined });
  // hidden without businesses.manage, and on a canceled business
  assert.equal(headerView(detail(), { canManage: false, canLifecycle: true }).edit, null);
  assert.equal(headerView(detail({ extra: { cancelled_at: "2026-12-01T00:00:00Z" } }), can).edit, null);
  // suspended before setup is finished: shown, off, with the reason; suspended is never the primary
  const s = headerView(detail({ extra: { suspended_at: "2026-12-01T00:00:00Z" } }), can).edit;
  assert.deepEqual(s, { label: "Continue setup", primary: false, disabled: true, title: "Reactivate the business before finishing setup" });
  assert.equal(headerView(detail({ status: "active", extra: { suspended_at: "2026-12-01T00:00:00Z" } }), can).edit.disabled, false);
});

// ---------------------------------------------------------------- the tab row
test("the tab row: one row in the sections' order, the hint in the name, a dot in the hint's tone", () => {
  const tabs = DETAIL_TABS.filter((t) => t.slug !== "locations");
  const row = tabRow(tabs, { people: "No owner", phone: "No number", billing: "Not available" }, { billing: "quiet" });
  assert.deepEqual(row.map((t) => t.slug), ["overview", "calls", "automations", "activity", "receptionist", "phone", "people", "configuration", "billing"]);
  const people = row.find((t) => t.slug === "people");
  assert.deepEqual(people, { slug: "people", label: "People", hint: "No owner", name: "People, No owner", dot: "warning" });
  assert.equal(row.find((t) => t.slug === "billing").dot, "quiet");
  assert.deepEqual(row.find((t) => t.slug === "calls"), { slug: "calls", label: "Calls", hint: undefined, name: undefined, dot: null });
  assert.equal(tabRow(tabs, { billing: "Payment failed" }, { billing: "danger" }).find((t) => t.slug === "billing").dot, "danger");
  // no group names any more; a divider before the first tab of Set up and of Money (owner-approved mock-up, 20 Dec 2026)
  assert.ok(row.every((t) => !("group" in t)));
  assert.deepEqual(row.filter((t) => t.divider).map((t) => t.slug), ["receptionist", "billing"]);
  assert.match(src("business/BusinessHeader.jsx"), /\{t\.divider && <span aria-hidden="true" className="[^"]*tw:w-px[^"]*" \/>\}/);
});

// ---------------------------------------------------------------- Ready to go live
test("the compact checklist: the first open checks in the journey's order, done ones before them kept, at most six", () => {
  const rows = [
    { key: "steps", title: "Setup steps", ok: true }, { key: "owner", title: "Owner", ok: false }, { key: "phone", title: "Phone line", ok: false },
    { key: "hours", title: "Opening hours", ok: false }, { key: "voice", title: "Voice connection", ok: false }, { key: "test_call", title: "A test call passed", ok: false },
    { key: "receptionist", title: "AI receptionist", ok: false }, { key: "payment", title: "First payment", ok: true, notNeeded: true },
  ];
  const shown = firstChecks(rows);
  assert.equal(shown.length, 6);
  // journey order: business (steps, hours), owner, phone, receptionist (voice, receptionist), test call
  assert.deepEqual(shown.map((r) => r.key), ["steps", "hours", "owner", "phone", "voice", "receptionist"]);
  assert.deepEqual(firstChecks(rows, 3).map((r) => r.key), ["steps", "hours", "owner"]);
  // only the last done check before the first open one is kept, so open checks fill the list
  const late = [{ key: "steps", ok: true, title: "a" }, { key: "hours", ok: true, title: "b" }, { key: "records", ok: true, title: "c" }, { key: "owner", ok: false, title: "d" }, { key: "phone", ok: false, title: "e" }];
  assert.deepEqual(firstChecks(late, 3).map((r) => r.key), ["records", "owner", "phone"]);
  assert.deepEqual(firstChecks([]), []);
  assert.deepEqual(firstChecks(null), []);
  assert.deepEqual(firstChecks([{ key: "steps", ok: true, title: "a" }, { key: "owner", ok: true, title: "b" }]).map((r) => r.key), ["steps", "owner"]);
});

// ---------------------------------------------------------------- Recent calls
test("Recent calls: the same read as the Calls tab, four rows, and only time, what happened and length", () => {
  // four rows and the Calls tab's words (owner-approved mock-up density, compare/differences.md 13 Dec 2026)
  const args = recentCallsArgs("b1", new Date("2026-12-13T00:00:00Z"));
  assert.equal(RECENT_CALLS, 4);
  assert.deepEqual(Object.keys(args).sort(), ["p_business", "p_direction", "p_failed_only", "p_from", "p_limit", "p_offset", "p_outcome", "p_q", "p_status", "p_to"].sort());
  assert.equal(args.p_business, "b1");
  assert.equal(args.p_limit, 4);
  assert.equal(args.p_offset, 0);
  assert.equal(args.p_q, null);
  const rows = recentCallRows([
    { id: "c1", started_at: "2026-12-12T15:00:00Z", caller: "(555) 555 0199", number: "+15555550100", from_number: "+15555550199", status: "completed", outcome: "booked", duration_seconds: 185 },
    { id: "c2", created_at: "2026-12-12T14:00:00Z", caller: "***0199", status: "missed", outcome: null, duration_seconds: null },
    { id: "c3", started_at: "2026-12-12T13:00:00Z", status: "completed", duration_seconds: 60 },
    { id: "c4", started_at: "2026-12-12T12:00:00Z", status: "completed" }, { id: "c5", started_at: "2026-12-12T11:00:00Z", status: "completed" },
  ], "America/New_York", Date.parse("2026-12-13T20:00:00Z"));
  assert.equal(rows.length, 4, "never more than four");
  for (const r of rows) assert.deepEqual(Object.keys(r).sort(), ["id", "length", "what", "when", "whenIso"]);
  assert.equal(rows[0].what, "Booked an appointment");
  assert.equal(rows[0].when, "Yesterday, 10:00 AM");
  assert.equal(rows[1].what, "Missed call", "a missed call says so");
  assert.equal(rows[1].length, "Not recorded");
  assert.equal(rows[0].length, "3 min");
  // no caller's number anywhere in what the card shows
  assert.doesNotMatch(JSON.stringify(rows), /555|0199|\*\*\*/);
});

test("Recent calls: loading, error, empty and ready look different; an answer without rows is an error, never empty", () => {
  assert.equal(recentCallsState({ loading: true, data: null, error: "" }), "loading");
  assert.equal(recentCallsState({ loading: false, data: null, error: "Couldn't reach the server." }), "error");
  assert.equal(recentCallsState({ loading: false, data: { rows: [] }, error: "" }), "empty");
  assert.equal(recentCallsState({ loading: false, data: { rows: [{ id: "c1" }] }, error: "" }), "ready");
  assert.equal(recentCallsState({ loading: false, data: {}, error: "" }), "error");
  assert.equal(recentCallsState({ loading: false, data: null, error: "" }), "error");
});

// ---------------------------------------------------------------- stat cards
test("stat cards: before live owner, plan, number and calls; after live calls in the last 30 days, answered by the AI, tickets and alerts", () => {
  assert.deepEqual(setupTiles({}).map((t) => t.label), ["Owner", "Plan", "Phone number", "Calls"]);
  // the owner-approved density (compare/differences.md, 13 Dec 2026): the 30 day figures come from a real read of the
  // calls (zella_admin_calls, last 30 days, up to 100 rows); the plan card is dropped (Plan and usage says it)
  const calls30 = { loading: false, data: { total: 4, rows: [{ status: "completed", ai_handled: true, answered: true }, { status: "completed", ai_handled: true, answered: true }, { status: "completed", ai_handled: false, answered: true }, { status: "answered", ai_handled: true, answered: true }] } };
  const data = { callCount: 128, tickets: [{ status: "open" }, { status: "in_progress" }, { status: "resolved" }], alerts: { available: true, count: 0, rows: [] }, plan: { available: true, plan: null } };
  const live = liveTiles(data, calls30);
  assert.deepEqual(live.map((t) => [t.label, t.value]), [["Calls, last 30 days", "4"], ["Answered by the AI", "3"], ["Open support tickets", "2"], ["Open alerts", "0"]]);
  assert.equal(live[0].note, "128 all time");
  assert.equal(live[1].note, "75% of calls");
  assert.equal(live[3].note, "Nothing needs attention");
  // nothing invented: more calls than the read holds, a failed read or no read is Not available, never a guess or 0
  assert.equal(liveTiles(data, { loading: false, data: { total: 140, rows: Array(100).fill({ ai_handled: true }) } })[1].value, "Not available");
  assert.equal(liveTiles(data, { loading: false, error: "x", data: null })[0].value, "Not available");
  assert.equal(liveTiles(data)[1].value, "Not available");
  assert.equal(liveTiles(data, { loading: true, data: null })[0].value, "Loading…");
  const missing = liveTiles({});
  assert.deepEqual(missing.map((t) => t.value), ["Not available", "Not available", "Not available", "Not available"]);
  assert.equal(liveTiles({ alerts: { available: false } })[3].value, "Not available");
  // the server sends the newest 10 tickets; a full list says the count is of those
  const ten = liveTiles({ tickets: Array.from({ length: 10 }, () => ({ status: "open" })) })[2];
  assert.deepEqual([ten.value, ten.note], ["10", "Of the newest 10 tickets"]);
  assert.equal(liveTiles({ tickets: [] })[2].note, "None open");
  assert.equal(liveTiles({ alerts: { available: true, count: 3 } })[3].tone, "warning");
});

// ---------------------------------------------------------------- the wiring
test("the header card: badges and Edit setup from headerView, Manage only with businesses.lifecycle, the same confirms", () => {
  const d = src("BusinessDetails.jsx"), h = src("business/BusinessHeader.jsx");
  assert.match(d, /const view = headerView\(data, \{ canManage, canLifecycle \}\);/);
  assert.match(h, /\{view\.badges\.map\(\(x\) => <StatusBadge key=\{x\.label\} tone=\{x\.tone\}>\{x\.label\}<\/StatusBadge>\)\}/);
  assert.match(h, /\{edit && \(/, "no Edit setup when headerView hides it");
  assert.match(h, /variant=\{edit\.primary \? "default" : "outline"\}/);
  // the Manage items are added only with businesses.lifecycle, and each opens its confirm dialog
  assert.match(d, /const manageItems = !isCancelled && canLifecycle \? \[/);
  assert.match(d, /\.\.\.manageItems\];/);
  for (const k of ["reactivate", "suspend", "undo", "cancel"]) assert.match(d, new RegExp(`run: \\(\\) => setPending\\("${k}"\\)`), k);
  // the live business still confirms before setup opens
  assert.match(d, /onEdit=\{\(\) => openSetup\(\)\}/);
  assert.match(d, /if \(isLive\) setPending\("editLive"\); else onOpenSetup\(id, step\)/);
});

test("the tab row: WAI-ARIA ids, the hint in the name, a dot that is hidden from screen readers", () => {
  const h = src("business/BusinessHeader.jsx");
  assert.match(h, /role="tab" id=\{`bd-tab-\$\{t\.slug\}`\}/);
  assert.match(h, /aria-selected=\{on\} aria-controls=\{`bd-panel-\$\{t\.slug\}`\} aria-label=\{t\.name\} tabIndex=\{on \? 0 : -1\}/);
  assert.match(h, /\{t\.dot && <span className=\{cn\("tw:size-1\.5 tw:shrink-0 tw:rounded-full", DOT\[t\.dot\]\)\} aria-hidden="true" \/>\}/);
  assert.match(src("BusinessDetails.jsx"), /role="tabpanel" id=\{`bd-panel-\$\{t\.slug\}`\} aria-labelledby=\{`bd-tab-\$\{t\.slug\}`\}/);
  // the row scrolls inside the card, never the page (UX-21)
  assert.match(h, /<div ref=\{row\} className="tw:overflow-x-auto /);
  assert.doesNotMatch(src("BusinessDetails.jsx"), /groupedTabs\(tabs\)\.map/, "no group names");
});

test("the Overview: the setup layout leads with Ready to go live, the live one with How it's running and Recent calls", () => {
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /const live = b\.onboarding_status === "active";/);
  assert.match(ov, /\{live \? <><HealthCard data=\{data\} phase=\{phase\} \/><PlanUsageCard data=\{data\} onBilling=\{\(\) => setTab\("billing"\)\} \/><\/> : <ReadyCard data=\{data\} checks=\{checks\} \/>\}/);
  assert.match(ov, /\{live && <RecentCallsCard businessId=\{businessId\} reloadWith=\{data\} onAll=\{\(\) => setTab\("calls"\)\} \/>\}/);
  assert.match(ov, /\{activityShown && <ActivityCard rows=\{data\.activity\} onAll=\{\(\) => setTab\("activity"\)\} \/>\}/);
  // the Overview's latest activity shows exactly when the activity part of Activity and support does (BIZ-04)
  assert.match(src("BusinessDetails.jsx"), /const activityAllowed = can\("audit\.view"\) && data\.activityAllowed === true;/);
  assert.match(src("BusinessDetails.jsx"), /activityShown: activityAllowed,/);
  assert.match(ov, /tw:lg:grid-cols-\[minmax\(0,1fr\)_minmax\(0,2fr\)\]/);
});

test("Recent calls: the Calls tab's read, its own loading, empty and error states, and no caller fields drawn", () => {
  const ov = src("business/OverviewTab.jsx");
  const card = ov.slice(ov.indexOf("function RecentCallsCard"), ov.indexOf("const LATEST"));
  assert.match(card, /rpc\("zella_admin_calls", recentCallsArgs\(businessId\)\)/);
  assert.match(card, /const state = recentCallsState\(read\);/);
  assert.match(card, /state === "loading" && /);
  assert.match(card, /state === "error" && [\s\S]*<StateView state="error" title="Recent calls didn't load"[^>]*onRetry=\{read\.reload\}/);
  assert.match(card, /state === "empty" && [\s\S]*<StateView state="empty" title="No calls yet"/);
  assert.match(card, /recentCallRows\(read\.data\.rows, tz\)/);
  assert.doesNotMatch(card, /\.caller|\.number|from_number|to_number/, "only the mapped rows are drawn");
});

test("CodeAnt on #804: the mock-up shows only what the real page can: liveTiles' cards and the Added date", () => {
  const m = src("dev/KitBusinessProfile.jsx");
  const live = m.slice(m.indexOf("const LIVE = {"), m.indexOf("const CHECKS"));
  const labels = [...live.matchAll(/\["([^"]+)", "[^"]*", "[^"]*"\]/g)].map((x) => x[1]).filter((l) => ["Calls, last 30 days", "Answered by the AI", "Open support tickets", "Open alerts", "Plan"].includes(l));
  assert.deepEqual(labels, ["Calls, last 30 days", "Answered by the AI", "Open support tickets", "Open alerts"]);
  assert.doesNotMatch(m, /Live since/);
  // one business, one date it was added, in both states (CodeAnt on #804)
  assert.match(m, /<Meta icon="calendar_today">Added Dec 2, 2026<\/Meta>/);
  assert.doesNotMatch(m, /Added Dec 13/);
});

test("CodeAnt on #804: Upload isn't offered when document storage isn't set up", () => {
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /\{canManage && !isCancelled && data\.documentsAvailable !== false && \(/);
});

test("CodeAnt on #804: the page's Refresh reloads Recent calls too", () => {
  // every reload of the page brings a new business_detail answer (data); the card reads its calls again with it
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /function RecentCallsCard\(\{ businessId, onAll, reloadWith \}\)/);
  assert.match(ov, /useLoad\(\(\) => rpc\("zella_admin_calls", recentCallsArgs\(businessId\)\), \[businessId, reloadWith\]\)/);
  assert.match(ov, /<RecentCallsCard businessId=\{businessId\} reloadWith=\{data\}/);
});

test("CodeAnt on #804: the mock-up's needs-action dot is said in the tab's name, in the real page's words", () => {
  const m = src("dev/KitBusinessProfile.jsx");
  assert.doesNotMatch(m, /needs action/);
  assert.match(m, /aria-label=\{n === "!" \? `\$\{t\}, \$\{hint\}` : undefined\}/);
  for (const [tab, hint] of [["AI receptionist", "Not set up"], ["Phone and integrations", "No number"], ["People", "No owner"]]) assert.ok(m.includes(`["${tab}", "!", "${hint}"]`), tab);
  assert.match(m, /tw:bg-\[var\(--zella-warning\)\]" aria-hidden="true" \/>/);
});

test("CodeAnt on #804: Ready to go live with no checks says Not available, never 0 of 0 (UX-1)", () => {
  const ov = src("business/OverviewTab.jsx");
  const card = ov.slice(ov.indexOf("function ReadyCard("), ov.indexOf("function ReadyCard(") + 400);
  assert.match(card, /const rows = Array\.isArray\(checks\?\.rows\) && checks\.rows\.length \? checks\.rows : null;/);
});

test("CodeAnt on #804: a partial checklist (no businesses.manage) is never counted as the whole: no percent, no bar, said as partial", () => {
  const ov = src("business/OverviewTab.jsx");
  const card = ov.slice(ov.indexOf("function ReadyCard("), ov.indexOf("// ---", ov.indexOf("function ReadyCard(")));
  assert.match(card, /const partial = checks\.partial === true;/);
  assert.match(card, /\{partial \? `\$\{done\} of the \$\{rows\.length\} checks shown to you are done` : `\$\{done\} of \$\{rows\.length\} checks done`\}/);
  assert.match(card, /\{!partial && <CardAction /);
  assert.match(card, /\{!partial && <Progress /);
  assert.match(card, /Some go live checks aren't shown to you, so this isn't the full list\./);
  assert.match(card, /\{partial \? `See the \$\{rows\.length\} checks shown` : `See all \$\{rows\.length\} checks`\}/);
});

test("CodeAnt on #804: a suspended or canceled business's Overview never reads as running now", () => {
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /<HealthCard data=\{data\} phase=\{phase\} \/>/);
  const card = ov.slice(ov.indexOf("function HealthCard("), ov.indexOf("function PlanUsageCard("));
  assert.match(card, /function HealthCard\(\{ data, phase \}\)/);
  assert.match(card, /const stopped = STOPPED\[phase\] \?\? null;/);
  assert.match(card, /<H2>\{stopped \? "How it was running" : "How it's running"\}<\/H2>/);
  assert.match(card, /\{stopped && <p className="tw:m-0 tw:mb-3 tw:text-sm tw:text-foreground" role="note">\{stopped\}<\/p>\}/);
  assert.match(ov, /suspended: "Suspended: the AI receptionist, automations and workspace are stopped\. What follows is from before\."/);
  assert.match(ov, /cancelled: "Canceled: nothing runs for this business now\. What follows is from before\."/);
});

test("CodeAnt on #804: an alert's badge follows its saved severity (info is neutral, warning is warning, urgent is danger)", () => {
  const cards = src("business/OverviewCards.jsx");
  assert.match(cards, /const ALERT_TONE = \{ urgent: "danger", warning: "warning", info: "neutral" \};/);
  assert.match(cards, /<StatusBadge tone=\{ALERT_TONE\[a\.severity\] \?\? "neutral"\}>\{humanize\(a\.severity\)\}<\/StatusBadge>/);
});

test("CodeAnt on #804: the See all dialog says a partial list is only the checks shown to this admin", () => {
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /<DialogDescription className="tw:sr-only">\{partial \? "Only the go live checks shown to you, as the server reported them\. Some aren't shown to you\." : "Every go live check for this business, as the server reported it\."\}<\/DialogDescription>/);
});

test("CodeAnt on #804: the Go live readiness card in the dialog never counts a partial list as the whole", () => {
  const cards = src("business/OverviewCards.jsx");
  const card = cards.slice(cards.indexOf("export function GoLiveReadinessCard("), cards.indexOf("export function GoLiveReadinessCard(") + 2200);
  assert.match(card, /const partial = !list;/);
  // the kit card (owner-approved mock-up, 13 Dec 2026): the same words in the card's description
  assert.match(card, /<p className="tw:m-0">\{failed \? "[^"]+" : partial \? "Some go live checks aren't shown to you, so this isn't the full list\." : goLiveSummary\(g\)\}/);
  // a failed readiness read leaves only the activation list: also counted as the checks shown (CodeAnt on #812)
  assert.match(card, /<strong>\{partial \|\| failed \? `\$\{g\.done\} of the \$\{g\.total\} shown done` : `\$\{g\.done\} of \$\{g\.total\} done`\}<\/strong>/);
});

test("CodeAnt on #804: a failed Refresh still reads Recent calls and the staff notes again (their own reads)", () => {
  const page = src("BusinessDetails.jsx");
  const load = page.slice(page.indexOf("const load = useCallback("), page.indexOf("}, [businessId]);", page.indexOf("const load = useCallback(")));
  assert.match(load, /if \(mine === loadSeq\.current\) \{ setError\(friendlyError\(err\)\); setData\(\(d\) => \(d \? \{ \.\.\.d \} : d\)\); \}/);
});

test("CodeAnt on #804: the readiness card never says no test call when the activation report isn't shown", () => {
  const cards = src("business/OverviewCards.jsx");
  assert.match(cards, /Last test call: \{activationFailed \? "not available" : partial \? "not shown to you" : activation\?\.lastTestAvailable === false \? "not available" : activation\?\.lastTest \? /);
});

test("CodeAnt on #804: Refresh reads the Calls tab's own list again (each page reload, as Recent calls)", () => {
  const calls = src("business/CallsTab.jsx");
  // the kit tab's read (owner, 13 Dec 2026: the filter tabs) keeps data in its dependencies
  assert.match(calls, /\}\)?, \[businessId, offset, filter, data\]\);   \/\/ data: each reload of the page \(Refresh included\) reads the calls again/);
});

test("CodeAnt on #804: a paused business (setup finished, not live) says Paused, never Setting up, and Edit setup isn't primary", () => {
  const h = headerView(detail({ status: "paused" }), can);
  assert.equal(h.badges[0].label, "Paused");
  assert.ok(!h.badges.some((x) => x.label === "Setting up"));
  assert.equal(h.edit.label, "Edit setup");
  assert.equal(h.edit.primary, false);
});

test("CodeAnt on #804: the readiness card shows no progress bar for a partial list", () => {
  const cards = src("business/OverviewCards.jsx");
  // the kit's Progress (a progressbar), only for the whole list (owner-approved mock-up, 13 Dec 2026)
  assert.match(cards, /\{!\(partial \|\| failed\) && <Progress value=\{pct\} aria-label="Go live checks done"/);
});

test("Recent calls and the Calls tab say when a call started, and fall back to when it was recorded (zella_admin_calls sends started_at once #805 is applied)", async () => {
  const { recentCallRows } = await import("../src/business/recentCalls.js");
  const [started] = recentCallRows([{ id: "c1", started_at: "2026-12-01T10:00:00Z", created_at: "2026-12-01T10:05:00Z", status: "completed", duration_seconds: 60 }]);
  assert.equal(started.whenIso, "2026-12-01T10:00:00.000Z");
  const [recorded] = recentCallRows([{ id: "c2", created_at: "2026-12-01T10:05:00Z", status: "completed", duration_seconds: 60 }]);
  assert.equal(recorded.whenIso, "2026-12-01T10:05:00.000Z");
  // the Calls tab's kit table (owner-approved mock-up, 13 Dec 2026) takes its rows from sectionKit.js callRows, which
  // prefers started_at the same way
  assert.match(src("business/CallsTab.jsx"), /callRows\(list\.data\?\.rows, tz\)/);
  assert.match(src("business/sectionKit.js"), /const at = r\?\.started_at \?\? r\?\.created_at \?\? null;/);
  const { callRows } = await import("../src/business/sectionKit.js");
  assert.equal(callRows([{ id: "c1", started_at: "2026-12-01T10:00:00Z", created_at: "2026-12-01T10:05:00Z" }])[0].whenIso, "2026-12-01T10:00:00.000Z");
  assert.equal(callRows([{ id: "c2", created_at: "2026-12-01T10:05:00Z" }])[0].whenIso, "2026-12-01T10:05:00.000Z");
});

test("CodeAnt on #804: an alerts count that equals the 10 rows sent says 10+, never a capped total as exact", () => {
  const tiles = (count, rows) => liveTiles({ alerts: { available: true, count, rows: [...Array(rows)].map((_, i) => ({ id: `a${i}` })) } })[3];   // alerts are the fourth card since the density pass
  assert.equal(tiles(10, 10).value, "10+");
  assert.equal(tiles(14, 10).value, "14");
  assert.equal(tiles(3, 3).value, "3");
});

test("CodeAnt on #804: a suspended business whose setup isn't finished gets no Upload (finishing setup is refused until it is reactivated)", () => {
  const ov = src("business/OverviewTab.jsx");
  const card = ov.slice(ov.indexOf("function VerificationCard("), ov.indexOf("function VerificationCard(") + 1400);
  assert.match(card, /function VerificationCard\(\{ data, b, businessId, canManage, isCancelled, onOpenSetup \}\)/);
  assert.match(card, /const blocked = Boolean\(b\?\.suspended_at\) && !isSetupDone\(b\?\.onboarding_status\);/);
  assert.match(card, /: blocked \? null : <Button type="button" variant="outline" size="sm" onClick=\{\(\) => onOpenSetup\(businessId, "owner"\)\}>Upload<\/Button>\}/);
  assert.match(ov, /<VerificationCard data=\{data\} b=\{b\} businessId=\{businessId\}/);
});

test("CodeAnt on #804: the readiness card says a failed checklist read as not loaded, never as checks hidden from you", () => {
  const cards = src("business/OverviewCards.jsx");
  assert.match(cards, /const activationFailed = Boolean\(activation\) && activation\.available === false && activation\.notAllowed !== true;/);
  assert.match(cards, /const failed = activationFailed \|\| /);
  assert.match(cards, /\{failed \? "The rest of the go live checks didn't load\. Refresh to try again\." : partial \? "Some go live checks aren't shown to you, so this isn't the full list\." : goLiveSummary\(g\)\}/);
});

test("CodeAnt on #804: the readiness card also says a failed readiness read as not loaded", () => {
  const cards = src("business/OverviewCards.jsx");
  assert.match(cards, /const failed = activationFailed \|\| \(Boolean\(readiness\) && readiness\.available === false\);/);
});

test("CodeAnt on #804: Refresh also reads the invitation email switch again", () => {
  const page = src("BusinessDetails.jsx");
  assert.match(page, /const refresh = \(\) => \{ load\(\); locs\.reload\(\); billRead\.reload\(\); switchRead\.reload\?\.\(\); \};/);
});

test("#810's alerts.countExact: true shows the exact count even at 10, false shows 10+ only for a full page, absent keeps the full-page guess", () => {
  const tile = (extra, count, rows) => liveTiles({ alerts: { available: true, count, rows: [...Array(rows)].map((_, i) => ({ id: `a${i}` })), ...extra } })[3].value;   // alerts: the fourth tile since calls and answered lead (#816)
  assert.equal(tile({ countExact: true }, 10, 10), "10");
  assert.equal(tile({ countExact: false }, 10, 10), "10+");
  // a fallback count under a full page of 10 is every open alert, so it is exact (CodeAnt on #812)
  assert.equal(tile({ countExact: false }, 4, 4), "4");
  assert.equal(tile({}, 10, 10), "10+");
  assert.equal(tile({}, 4, 4), "4");
});

test("#810's activation.lastTestAvailable: false says the last test call isn't available, never none yet", () => {
  const cards = src("business/OverviewCards.jsx");
  assert.match(cards, /Last test call: \{activationFailed \? "not available" : partial \? "not shown to you" : activation\?\.lastTestAvailable === false \? "not available" : activation\?\.lastTest \? /);
});

test("CodeAnt on #804: a business whose setup failed says Setup failed, never Setting up", () => {
  const h = headerView(detail({ status: "failed" }), can);
  assert.deepEqual(h.badges[0], { tone: "danger", label: "Setup failed" });
  assert.ok(!h.badges.some((x) => x.label === "Setting up"));
});

test("CodeAnt on #812: an activation read that failed says the last test call is not available, not hidden", () => {
  const cards = src("business/OverviewCards.jsx");
  assert.match(cards, /const activationFailed = Boolean\(activation\) && activation\.available === false && activation\.notAllowed !== true;/);
  assert.match(cards, /const failed = activationFailed \|\| \(Boolean\(readiness\) && readiness\.available === false\);/);
});

test("CodeAnt on #816: Answered by the AI counts only answered calls, never one still ringing or missed", () => {
  // zella_record_call_status creates a call as ringing with ai_handled true, before anyone answers
  const read = (rows) => ({ data: { rows, total: rows.length } });
  const tile = (rows) => liveTiles({}, read(rows))[1];
  const v = tile([{ status: "completed", ai_handled: true, answered: true }, { status: "answered", ai_handled: true, answered: true }, { status: "ringing", ai_handled: true, answered: false }, { status: "missed", ai_handled: true, answered: false }, { status: "completed", ai_handled: false, answered: true }]);
  assert.equal(v.value, "2");
  assert.equal(v.note, "40% of calls");
  // only the server's answered flag counts (D-286): a call it doesn't count never does
  assert.equal(tile([{ status: "completed", ai_handled: true, answered: false }, { status: "missed", ai_handled: true, answered: false }]).value, "0");
});

test("CodeAnt on #816: a server without the answered flag gives Not available, never a false zero", () => {
  // a database without the answered-reader update sends rows with no answered field: which were answered is unknown
  const read = (rows) => ({ data: { rows, total: rows.length } });
  const tile = (rows) => liveTiles({}, read(rows))[1];
  const old = tile([{ status: "completed", ai_handled: true }, { status: "completed", ai_handled: true }]);
  assert.equal(old.value, "Not available");
  assert.equal(old.note, "Couldn't be read");
  // one row without it is enough: the count would be short
  assert.equal(tile([{ status: "completed", ai_handled: true, answered: true }, { status: "completed", ai_handled: true }]).value, "Not available");
  // no calls at all is still a true zero
  assert.equal(tile([]).value, "0");
});
