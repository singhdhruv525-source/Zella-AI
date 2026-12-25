// The business page's sections in the kit's layouts (owner-approved mock-ups web/src/dev/KitBusinessTabs*.jsx and
// KitBusinessSetupTabs.jsx): the pure rules in business/sectionKit.js, then, per tab, the wiring in its source: the
// before and after live branches from real data, no caller numbers on Calls, the permission gates kept, and loading,
// empty and error states that never look alike (UX-1).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  SECTION_CHECKS, callersBadge, callRows, connectionCards, connectionProblems, countWords, invitationGroups, listState, ownerInviteState, pagerView, sectionTodo, tabCounts, wentLive,
} from "../src/business/sectionKit.js";
import { headerView, tabRow } from "../src/business/header.js";
import { DETAIL_TABS } from "../src/business/tabs.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
// the code without its comments (what the screen can say)
const code = (f) => src(f).replace(/\/\*[\s\S]*?\*\//g, "").replace(/^\s*\/\/.*$/gm, "").replace(/\s\/\/ .*$/gm, "");

// ---------------------------------------------------------------- the state
test("after live is the server's own word (onboarding active), the same rule as the Overview, also while suspended or canceled", () => {
  assert.equal(wentLive({ onboarding_status: "active" }), true);
  assert.equal(wentLive({ onboarding_status: "active", suspended_at: "2026-12-01T00:00:00Z" }), true);
  for (const s of ["draft", "communications_setup", "testing", "ready", undefined]) assert.equal(wentLive({ onboarding_status: s }), false, String(s));
  assert.equal(wentLive(null), false);
  assert.match(src("business/OverviewTab.jsx"), /const live = b\.onboarding_status === "active";/);
});

test("a section's to do strip comes only from the server's checks; none sent is never 'done'", () => {
  const rows = [
    { key: "phone", title: "Phone line", ok: false }, { key: "voice", title: "Voice connection", ok: false },
    { key: "owner", title: "Owner", ok: true }, { key: "identity", title: "Owner identity verified", ok: false },
  ];
  const phone = sectionTodo({ rows }, "phone");
  assert.equal(phone.open, 2);
  assert.equal(phone.title, "Connections are needed before go live.");
  assert.equal(phone.text, "0 of 2 go live checks done. Calls reach the AI receptionist only after this business goes live.");
  const people = sectionTodo({ rows }, "people");
  assert.match(people.text, /^1 of 2 go live checks done\./);
  const done = sectionTodo({ rows: [{ key: "phone", title: "Phone line", ok: true }] }, "phone");
  assert.equal(done.open, 0);
  assert.equal(done.title, "1 of 1 go live check done.");
  // no rows for the section, or none sent: no count, no "done", only what the section is for
  for (const checks of [{ rows: null }, { rows }, null]) {
    const t = sectionTodo(checks, "billing");
    assert.equal(t.open, null);
    assert.equal(t.title, "");
    assert.match(t.text, /Nothing is charged until the business goes live/);
  }
  for (const keys of Object.values(SECTION_CHECKS)) assert.ok(keys.length > 0);
});

// ---------------------------------------------------------------- Calls
test("Calls rows: when, direction, what happened, status and length; never a caller's number, masked or not", () => {
  const now = Date.parse("2026-12-13T20:00:00Z");
  const rows = callRows([{ id: "c1", created_at: "2026-12-13T15:42:00Z", direction: "inbound", status: "completed", answered: true, outcome: "booked", duration_seconds: 185,
    caller: "+1 *** *** 0100", number: "+15555550100", from_number: "+15555550101" }], "America/New_York", now);
  assert.equal(rows.length, 1);
  const r = rows[0];
  assert.deepEqual(Object.keys(r).sort(), ["direction", "exact", "id", "length", "status", "what", "when", "whenIso"]);
  assert.equal(r.when, "Today, 10:42 AM");
  assert.equal(r.direction, "Inbound");
  assert.equal(r.what, "Booked an appointment");
  assert.deepEqual(r.status, { word: "Answered", tone: "success" });
  assert.equal(r.length, "3 min");
  assert.equal(r.whenIso, "2026-12-13T15:42:00.000Z");
  assert.doesNotMatch(JSON.stringify(rows), /0100|0101|\*\*\*/);
  const bare = callRows([{ id: "c2", status: "missed" }])[0];
  assert.deepEqual(bare.status, { word: "Missed", tone: "danger" });
  assert.equal(bare.when, "Not recorded");
  assert.equal(bare.what, "Missed call");
  assert.equal(bare.length, "Not recorded");
  assert.deepEqual(callRows(null), []);
});

test("a list read: loading, error (also an answer without its list), empty and ready never look alike", () => {
  assert.equal(listState({ loading: true }), "loading");
  assert.equal(listState({ error: "x" }), "error");
  assert.equal(listState({ data: {} }), "error");
  assert.equal(listState({ data: { rows: "no" } }), "error");
  assert.equal(listState({ data: { rows: [] } }), "empty");
  assert.equal(listState({ data: { rows: [{}] } }), "ready");
  assert.equal(listState({ data: { items: [] } }, "items"), "empty");
  // a reload keeps the rows it has while it loads
  assert.equal(listState({ loading: true, data: { rows: [{}] } }), "ready");
});

test("the pager says what is shown; a list that shrank under a later page keeps Previous", () => {
  assert.equal(pagerView(0, 0, 25), null);
  assert.equal(pagerView(undefined, 0, 25), null);
  assert.deepEqual(pagerView(5, 0, 25), { text: "5 shown", prev: false, next: false, paged: false });
  assert.deepEqual(pagerView(128, 0, 25), { text: "Showing 1 to 25 of 128", prev: false, next: true, paged: true });
  assert.deepEqual(pagerView(128, 125, 25), { text: "Showing 126 to 128 of 128", prev: true, next: false, paged: true });
  assert.deepEqual(pagerView(20, 25, 25), { text: "Nothing on this page, 20 in all", prev: true, next: false, paged: true });
});

// ---------------------------------------------------------------- tab counts
test("tab counts only from what business_detail sent: calls, members and open tickets of a complete list", () => {
  assert.deepEqual(tabCounts({ callCount: 128, members: [{}, {}, {}], tickets: [{ status: "open" }, { status: "closed" }] }), { calls: 128, people: 3, activity: 1 });
  assert.deepEqual(tabCounts({ callCount: 0, members: [], tickets: [] }), { calls: 0 });
  // the newest 10 tickets may not be all: no count; a count that wasn't sent: left out
  assert.deepEqual(tabCounts({ tickets: Array.from({ length: 10 }, () => ({ status: "open" })) }), {});
  assert.deepEqual(tabCounts({}), {});
  assert.deepEqual(tabCounts({ callCount: "12" }), {});
  assert.equal(countWords("calls", 1280), "1,280 in all");
  assert.equal(countWords("people", 1), "1 member");
  assert.equal(countWords("activity", 2), "2 open tickets");
  assert.equal(countWords("activity", 1), "1 open ticket");
});

test("the tab row carries a count only where one was sent, in the tab's accessible name too", () => {
  const tabs = DETAIL_TABS.filter((t) => t.slug !== "locations");
  const row = tabRow(tabs, { people: "No owner" }, {}, { calls: 128, people: 3, activity: 1 });
  assert.deepEqual(row.find((t) => t.slug === "calls"), { slug: "calls", label: "Calls", hint: undefined, name: "Calls, 128 in all", dot: null, count: "128" });
  assert.deepEqual(row.find((t) => t.slug === "people"), { slug: "people", label: "People", hint: "No owner", name: "People, 3 members, No owner", dot: "warning", count: "3" });
  assert.equal(row.find((t) => t.slug === "activity").name, "Activity and support, 1 open ticket");
  assert.ok(!("count" in row.find((t) => t.slug === "billing")));
  // the page passes the counts from business_detail, and the header draws them as a plain small number (the
  // owner-approved mock-up; compare/differences.md 13 Dec 2026)
  assert.match(src("BusinessDetails.jsx"), /tabRow\(tabs, hints, \{ locations: locHint\?\.tone, billing: billHint\?\.tone \}, tabCounts\(data\)\)/);
  const header = src("business/BusinessHeader.jsx");
  assert.match(header, /\{t\.count !== undefined && <span aria-hidden="true" className="[^"]*tw:text-muted-foreground[^"]*">\{t\.count\}<\/span>\}/);
  assert.doesNotMatch(header, /tw:bg-primary tw:text-primary-foreground/);
});

// ---------------------------------------------------------------- Phone and integrations
test("connection cards: phone number (with the numbers), voice (with the last call), calendar and lead sources", () => {
  const state = { business_state: "active", phone: false, phone_numbers: 0, vapi_linked: false, receptionist: "none", answering: false, calendar: false,
    leads: true, lead_sources: ["website", "google"], problems: 0, live: false };
  const cards = connectionCards({ available: true, state });
  // the business and receptionist states are in the header; answering is the voice card's line (compare/differences.md)
  assert.deepEqual(cards.map((c) => c.key), ["phone", "voice", "calendar", "leads"]);
  const by = Object.fromEntries(cards.map((c) => [c.key, c]));
  assert.deepEqual([by.phone.word, by.phone.tone], ["Not set up", "warning"]);
  assert.equal(by.phone.text, "Choose a new Zella Voice number or forward the business's own number");
  assert.deepEqual([by.voice.word, by.voice.tone, by.voice.text], ["Waiting", "neutral", "Connects once the phone number is set up"]);
  assert.deepEqual([by.calendar.word, by.calendar.tone], ["Not connected", "neutral"]);
  assert.deepEqual([by.leads.word, by.leads.text], ["Connected", "Website form, Google"]);
  for (const c of cards) assert.ok(c.word, `${c.key} has a word (UX-14)`);
  const live = connectionCards({ available: true, state: { ...state, phone: true, phone_numbers: 2, vapi_linked: true, answering: true, last_served_at: "2026-12-13T19:46:00Z", calendar: true } },
    { numbers: [{ e164: "+15555550142", label: "Main line", status: "active" }], calendar: "google", now: Date.parse("2026-12-13T20:00:00Z") });
  assert.equal(live.find((c) => c.key === "phone").text, "(555) 555 0142, Main line");
  assert.equal(live.find((c) => c.key === "voice").text, "Answering calls, last call 14 minutes ago");
  assert.equal(live.find((c) => c.key === "calendar").text, "Google Calendar, bookings go on the owner's calendar");
  // no active number: the first one shown says its status, so a paused or released number isn't read as the connected one
  const paused = (nums) => connectionCards({ available: true, state }, { numbers: nums }).find((c) => c.key === "phone").text;
  assert.equal(paused([{ e164: "+15555550142", label: "Main line", status: "paused" }]), "(555) 555 0142, Main line, paused");
  assert.equal(paused([{ e164: "+15555550142", status: "released" }, { e164: "+15555550143", status: "paused" }]), "(555) 555 0142, released, and 1 more");
  assert.equal(paused([{ e164: "+15555550142" }]), "(555) 555 0142, status not recorded");
  // not sent, or not available: no cards (the tab says so), never all "Not set up"
  assert.equal(connectionCards(null), null);
  assert.equal(connectionCards({ available: false }), null);
  assert.equal(connectionCards({ available: true, state: null }), null);
  assert.equal(connectionProblems({ available: true, state: { problems: 2 } }), 2);
  assert.equal(connectionProblems({ available: false }), null);
});


// ---------------------------------------------------------------- Calls tab
test("Calls tab: no caller numbers at all, no search by digits, the same read, rows from callRows", () => {
  const tab = src("business/CallsTab.jsx");
  // the read is the one it was, with no search text (BIZ-22) and no status filter: zella_admin_calls filters by one exact
  // status or outcome only, so All, Answered, Transferred and Missed can't be asked for honestly (left out, reported)
  // the arguments are callArgs (tested above): no search text, p_filter only where the server has it (owner, 13 Dec 2026)
  assert.match(tab, /reader\.current = callsReader\(\(a\) => rpc\("zella_admin_calls", a\)\);/);
  assert.match(tab, /args: \(f, withFilter\) => callArgs\(businessId, \{ offset, from: since\(CALL_DAYS\), limit: CALLS_PAGE, filter: f, withFilter \}\),/);
  assert.doesNotMatch(tab, /r\.caller|r\.number|\.e164|numbers\?\.rows/, "no caller and no number reaches the table");
  assert.doesNotMatch(tab, />Caller<|>Number<|"Caller"|"Number"/);
  assert.doesNotMatch(code("business/CallsTab.jsx"), /masked/i);
  assert.match(tab, /callRows\(list\.data\?\.rows, tz\)/);
  for (const head of ["When", "What happened", "Status", "Length"]) assert.match(tab, new RegExp(`<TableHead[^>]*>${head}</TableHead>`), head);
  assert.match(tab, /Callers' numbers are never shown here\./);
});

test("Calls tab: loading, error with Try again, and an empty list each look different; before live it points to Phone", () => {
  const tab = src("business/CallsTab.jsx");
  assert.match(tab, /const state = listState\(list\);/);
  assert.match(tab, /state === "loading" && <BodyState state="loading"/);
  assert.match(tab, /state === "error" && <BodyState state="error" title="Calls didn't load"[^>]*onRetry=\{list\.reload\}/);
  // empty: after live, "no calls in the last year"; before live, where calls come from and the one step that brings them
  assert.match(tab, /wentLive\(b\)/);
  assert.match(tab, /No calls in the last year/);
  assert.match(tab, /Calls appear here once the phone number and the AI receptionist are connected and the business goes live\./);
  assert.match(tab, /onClick=\{\(\) => setTab\("phone"\)\}>Go to Phone and integrations<\/Button>/);
  // the description counts what the read found, never "recorded", and never a number that didn't load
  assert.doesNotMatch(tab, /recorded in all/);
  assert.match(tab, /<Pager view=\{pagerView\(list\.data\?\.total, offset, CALLS_PAGE\)\}/);
});

// ---------------------------------------------------------------- Automations tab
test("Automations tab: kit rows with a status word, the same Pause and Resume gates and confirm, the to do strip before live", () => {
  const tab = src("business/AutomationsTab.jsx");
  // the gates are the ones they were: Pause and Resume need integrations.manage and a business not canceled; Resume
  // only for a live business; Set up opens the Automations step only once setup is finished
  assert.match(tab, /const canPause = can\?\.\("integrations\.manage"\) && !isCancelled;/);
  assert.match(tab, /const live = b\.onboarding_status === "active" && !b\.suspended_at && !b\.cancelled_at;/);
  assert.match(tab, /row\.status === "paused" && live/);
  assert.match(tab, /setupDone \? onOpenSetup\(b\.id, "automations"\) : onOpenSetup\(b\.id\)/);
  assert.match(tab, /<ActionConfirm title=\{dialog\.to === "paused" \? "Pause this automation\?" : "Resume this automation\?"\}/);
  assert.match(tab, /reason=\{\{ min: 3, max: 300 \}\}/);
  assert.match(tab, /rpc\("zella_admin_automation_set_status", \{ p_id: dialog\.row\.id, p_status: dialog\.to, p_reason: reason \}\)/);
  // before live: what is left from the server's checks; after live: how it runs
  assert.match(tab, /\{!wentLive\(b\) && <ToDo todo=\{sectionTodo\(checks, "automations"\)\}/);
  assert.match(tab, /<Section title="Automations"/);
  assert.doesNotMatch(tab, /owner-secondary-button|className="op-/);
  const list = src("AutomationOverview.jsx");
  assert.match(list, /automationStatusPill\(row\.status\)/);
  assert.match(list, /<StatusBadge tone=\{pill\.tone\}>\{pill\.label\}<\/StatusBadge>/);
  assert.match(list, /<StatusBadge tone="neutral">Not set up<\/StatusBadge>/);
  assert.doesNotMatch(list, /<table/);
});

// ---------------------------------------------------------------- Activity tab
test("Activity tab: a timeline with before and after, the total, and Support access whose failed read is an alert, never empty", () => {
  const tab = src("business/ActivityTab.jsx");
  assert.match(tab, /activityLines\(log\.old_data, log\.new_data\)/);
  assert.match(tab, /<Timeline items=\{shown\.map\(item\)\} \/>/);
  assert.match(tab, /Showing \$\{shown\.length\} of \$\{total\}\./);
  // null from the server: the list couldn't be read (never shown as "nobody opened it")
  assert.match(tab, /const supportUnavailable = data\.activityAllowed === true && data\.supportAccess === null;/);
  assert.match(tab, /supportUnavailable \? <BodyState state="error" title="Support access history didn't load"/);
  assert.match(tab, /No support access recorded\./);
  assert.match(tab, /<Section title="Support access"/);
  assert.doesNotMatch(tab, /className="op-/);
});

// ---------------------------------------------------------------- Support tab
test("Support tab: the newest tickets in a kit table with the Support page's words, Open Support only with support.manage", () => {
  const tab = src("business/SupportTab.jsx");
  assert.match(tab, /from "\.\.\/supportLabels"/);
  assert.match(tab, /can\?\.\("support\.manage"\) && <Button/);
  assert.match(tab, /<StatusBadge tone=\{PRIORITY_TONE\[t\.priority\] \?\? "neutral"\}>\{text\(PRIORITIES, t\.priority\)\}<\/StatusBadge>/);
  assert.match(tab, /<StatusBadge tone=\{STATUS_TONE\[t\.status\] \?\? "neutral"\}>\{text\(STATUSES, t\.status\)\}<\/StatusBadge>/);
  for (const head of ["Ticket", "Opened", "Priority", "Status"]) assert.match(tab, new RegExp(`<TableHead[^>]*>${head}</TableHead>`), head);
  // a full list of 10 says it is the latest 10; none is an empty block that says what will appear
  assert.match(tab, /of the latest \$\{SHOWN_TICKETS\} are open or in progress\./);
  assert.match(tab, /<EmptyBlock icon="support_agent" title="No support tickets yet">/);
  assert.match(tab, /import \{ SHOWN_TICKETS, wentLive \} from "\.\/sectionKit\.js";/);
});

// ---------------------------------------------------------------- Configuration tab
test("Configuration tab: the kit's Settings layout with Modules, Industry records and Terminology; same saves and gates", () => {
  const tab = src("business/ConfigurationTab.jsx");
  assert.match(tab, /<SettingsLayout /);
  for (const id of ["bd-config-modules", "bd-config-records", "bd-config-terms"]) assert.match(tab, new RegExp(`id="${id}"`), id);
  assert.match(tab, /<BusinessModulesCard key=\{data\.modules\.map\(\(m\) => `\$\{m\.id\}\$\{m\.enabled\}`\)\.join\(\)\} businessId=\{businessId\} modules=\{data\.modules\} onSaved=\{load\} canEdit=\{canManage\} \/>/);
  assert.match(tab, /<BusinessRecordsCard businessId=\{businessId\} canEdit=\{canManage\} \/>/);
  // CRM setup was removed from the wizard (owner, 16 Dec 2026, #854): Terminology has no Edit in setup to open
  assert.doesNotMatch(tab, /edit\("crm"/);
  assert.match(tab, /The words come from its industry\./);
  // no strip on Configuration (owner-approved density, 13 Dec 2026): the mock-up has none
  assert.doesNotMatch(tab, /sectionTodo\(checks, "configuration"\)/);
  const controls = src("BusinessAdminControls.jsx");
  // the kit's switch, still read only without businesses.manage, with the same saves and words
  assert.match(controls, /from "@\/components\/ui\/switch"/);
  assert.match(controls, /callOwnerFunction\("setup_save_modules", \{ businessId, enabledModuleIds: modules\.filter\(\(m\) => draft\[m\.id\]\)\.map\(\(m\) => m\.id\), advance: false \}\)/);
  assert.match(controls, /callOwnerFunction\("business_records_save", \{ businessId, enabled: draft \}\)/);
  assert.match(controls, /disabled=\{!canEdit \|\| saving/);
  assert.match(controls, /onSave=\{canEdit && modules\.length > 0 \? save : null\}/);
  // a records read that failed is an error with Try again, never an empty list (UX-1)
  assert.match(controls, /<StateView state="error" title="Record types didn't load"[^>]*onRetry=\{load\}/);
  assert.match(controls, /<StateView state="loading"/);
  assert.doesNotMatch(controls, /owner-primary-button|owner-secondary-button|bac-switch/);
});

// ---------------------------------------------------------------- AI receptionist tab
test("AI receptionist tab: the kit's Settings layout, Edit in setup on each card, missing values said, the strip before live", () => {
  const tab = src("business/ReceptionistTab.jsx");
  assert.match(tab, /<SettingsLayout /);
  for (const id of ["bd-rc-identity", "bd-rc-about", "bd-rc-services", "bd-rc-faqs", "bd-rc-policies", "bd-rc-rules", "bd-rc-details", "bd-rc-languages", "bd-rc-voice"]) {
    assert.match(tab, new RegExp(`"${id}"`), id);
  }
  // the same setup steps as before: receptionist and operations (Edit in setup before live; a live business edits each
  // section in the tab, liveEdit.test.mjs)
  assert.match(tab, /: edit\(step, "Edit in setup", true\)\);/);
  const steps = [...tab.matchAll(/editButton\("[a-z]+", "([a-z]+)"\)/g)].map((m) => m[1]);
  assert.deepEqual([...new Set(steps)].sort(), ["operations", "receptionist"]);
  // before live: the server's checks and the one step that fixes them (setup resumes in order; never past the header's
  // primary action, UX-7); missing values are badges that say Not set
  assert.match(tab, /const before = !wentLive\(b\);/);
  assert.match(tab, /<ToDo todo=\{sectionTodo\(checks, "receptionist"\)\}/);
  assert.match(tab, /canManage && !isCancelled && !b\?\.suspended_at && !setupDone && <Button type="button" variant="outline" size="sm" onClick=\{\(\) => onOpenSetup\(b\.id\)\}>Continue setup<\/Button>/);
  assert.match(tab, /<Facts missingBadge=\{before\}/);
  assert.match(tab, /<StatusBadge key="status" tone=\{r\.status === "active" \? "success" : "neutral"\}>\{r\.status === "active" \? "Live" : r\.status === "missing" \? "Not set up" : "Off, not connected"\}<\/StatusBadge>/);
  // the language and voice panels stay the Settings panels they are (shared with the business's Settings)
  assert.match(tab, /<LanguagesCard businessId=\{businessId\} onSaved=\{\(\) => setLanguagesSaved\(\(n\) => n \+ 1\)\} \/>/);
  assert.match(tab, /<VoicePanel reload=\{languagesSaved\} businessId=\{businessId\} \/>/);
  const cards = src("business/ReceptionistCards.jsx");
  assert.match(cards, /<Section id="bd-rc-routing"/);
  assert.match(cards, /<Section id="bd-rc-callers"/);
  assert.match(cards, /navigate\("\/ai-phone\/receptionists"\)/);
  assert.doesNotMatch(cards + tab, /owner-secondary-button|owner-table|className="op-/);
});

test("What callers get: the badge never says newer settings when the next call isn't ready (no current settings)", () => {
  // last call on older settings, current settings ready: the next call gets newer settings
  assert.deepEqual(callersBadge({ current_config_hash: "h2", delivery: { last_served: { at: "x", is_current: false } } }), { tone: "warning", text: "The next call gets newer settings" });
  // last call on older settings, nothing ready now: the same words as the "Not ready yet" fact, never "newer settings"
  assert.deepEqual(callersBadge({ delivery: { last_served: { at: "x", is_current: false } } }), { tone: "warning", text: "The next call isn't ready yet" });
  assert.deepEqual(callersBadge({ current_config_hash: null, delivery: { last_served: { at: "x", is_current: false } } }), { tone: "warning", text: "The next call isn't ready yet" });
  // same settings as now
  assert.deepEqual(callersBadge({ current_config_hash: "h1", delivery: { last_served: { at: "x", is_current: true } } }), { tone: "success", text: "Calls get the current settings" });
  // no call served, or the status unknown: no badge
  assert.equal(callersBadge({ current_config_hash: "h1" }), null);
  assert.equal(callersBadge({}), null);
  assert.equal(callersBadge(null), null);
  assert.match(src("business/ReceptionistCards.jsx"), /const badge = statusOk \? callersBadge\(st\) : null;/);
});

// ---------------------------------------------------------------- Phone and integrations tab
test("Phone tab: connection cards from the one definition, the strip before live, attention after, same actions and gates", () => {
  const tab = src("business/PhoneTab.jsx");
  assert.match(tab, /const cards = connectionCards\(connections, \{ numbers: numbers\?\.available \? numbers\.rows : \[\], calendar \}\);/);
  assert.match(tab, /\{!wentLive\(b\) && \(\s*<ToDo todo=\{sectionTodo\(checks, "phone"\)\}/);
  assert.match(tab, /canManage && !isCancelled && !b\?\.suspended_at && !setupDone && <Button type="button" variant="outline" size="sm" onClick=\{\(\) => onOpenSetup\(b\.id\)\}>Continue setup<\/Button>/);
  // after live: connections the server counts as disconnected or in error lead the tab
  assert.match(tab, /wentLive\(b\) && problems > 0 && \(/);
  // a card's action opens the setup step that changes it (Phone and integrations), only where edit allows it
  assert.match(tab, /edit\("integrations", c\.ok \? "Manage" : c\.key === "phone" \? "Set up" : "Connect", true\)/);
  // before setup is finished, the same cards resume setup (owner-approved mock-up: an action on every card)
  assert.match(tab, /onClick=\{\(\) => onOpenSetup\(b\.id\)\}>\{c\.key === "phone" \? "Set up" : "Connect"\}<\/Button>/);
  // the numbers, the fallback and Assign a number are on the Phone number card; Setup choices and provider records fold
  assert.match(tab, /canAssign && c\.key === "phone" && <Button/);
  assert.match(tab, /Fallback number/);
  assert.match(tab, /<Details title="Details" note=/);
  assert.doesNotMatch(tab, /<NumbersCard /);
  assert.match(tab, /<StatusBadge tone=\{c\.tone\}>\{c\.word\}<\/StatusBadge>/);
  assert.match(tab, /edit\("integrations", "Edit in setup", true\)/);
  assert.doesNotMatch(tab, /owner-table|className="op-|<Check /);
  // the Phone numbers card is gone: its numbers, fallback and Assign a number are on the Phone number card
  assert.doesNotMatch(src("business/OverviewCards.jsx"), /export function NumbersCard/);
});

// ---------------------------------------------------------------- People tab
test("People tab: kit tables, emails as the server sent them, the same dialogs and gates, honest empty states before live", () => {
  const tab = src("business/PeopleTab.jsx");
  // emails arrive masked from the server; the page never unmasks them itself (only the audited reveal answers it)
  assert.match(tab, /const emailOf = \(kind, id, masked\) => revealed\?\.\[kind\]\?\.find\(\(x\) => \(x\.user_id \?\? x\.id\) === id\)\?\.email \?\? masked;/);
  assert.match(tab, /canManage && data\.contactsMasked && \(members\.length > 0 \|\| invitations\.length > 0\) && \(/);
  assert.match(tab, /run: call\("business_contacts_reveal"\)/);
  // the dialogs are the ones they were
  for (const f of ['"member_set_role"', 'call("member_set_status"', '"member_mfa_reset"', 'call("invitation_cancel"', "<EmailsOffPopup ", "<RolePicker "]) assert.ok(tab.includes(f), f);
  assert.match(tab, /const canResend = canManage && invitation && invitation\.status !== "accepted" && !isCancelled;/);
  assert.match(tab, /inviteEmailsLive === false \? setOffPopup\(true\) : setPending\("resend"\)/);
  assert.match(tab, /disabled=\{busy \|\| Boolean\(retryAt\)\}/);
  // the sign in facts only when the server sent them (businesses.manage), and actions only with businesses.manage
  assert.match(tab, /const signIn = data\.signInFactsAllowed === true;/);
  assert.match(tab, /\{signIn && <>/);
  assert.match(tab, /\{canManage && <TableHead/);
  // before live: the strip and an empty block that names the one step; never a made up invite
  // the empty card says it all before live (the strip was a duplicate); one step opens the owner step
  assert.doesNotMatch(tab, /<ToDo /);
  assert.match(tab, /<EmptyBlock icon="person_add" action=\{addOwner\}/);
  assert.match(tab, /: ownerInvite === "waiting" \? "The owner hasn't joined yet" : "No owner yet"\}/);
  assert.match(tab, /onClick=\{\(\) => onOpenSetup\(b\.id, "owner"\)\}><Icon name="person_add" size="sm" \/>Invite the owner<\/Button>/);
  assert.doesNotMatch(tab, /owner-table|owner-secondary-button|className="op-|wiz-link-danger|banner-info/);
});

// ---------------------------------------------------------------- the last old cards: Staff notes and Business size
test("Staff notes and Business size are kit cards with the same reads, writes, gates and honest states", () => {
  const notes = src("business/NotesCard.jsx");
  assert.match(notes, /<Section title="Staff notes"/);
  assert.match(notes, /<BodyState state="loading"/);
  assert.match(notes, /<BodyState state="error" title="Staff notes didn't load"[^>]*onRetry=\{list\.reload\}/);
  assert.match(notes, /<Textarea id=\{fieldId\}/);
  assert.match(notes, /<Button type="button" variant="outline" size="sm" onClick=\{add\} disabled=\{busy \|\| !draft\.trim\(\)\}>/);
  assert.doesNotMatch(notes, /owner-secondary-button|owner-form-error|className="op-|wiz-textarea/);
  const ov = src("business/OverviewTab.jsx");
  const size = ov.slice(ov.indexOf("function BusinessSizeCard"), ov.indexOf("// ---------------------------------------------------------------- left column"));
  assert.match(size, /<Section title="Business size"/);
  assert.match(size, /callOwnerFunction\("business_size_save", \{ businessId, size: value \|\| null, expectedSize: size \?\? null \}\)/);
  assert.match(size, /disabled=\{!canEdit \|\| busy\}/);
  assert.match(size, /\{canEdit && \(/);
  assert.match(size, /disabled=\{busy \|\| value === \(size \?\? ""\)\}/);
  assert.doesNotMatch(size, /owner-secondary-button|owner-form-error|owner-field|ic-notice/);
});

// ---------------------------------------------------------------- Billing tab
test("Billing tab: every section and read kept, in kit cards; Needs attention, the pop ups, the phone folds and owner only costs", () => {
  const tab = src("business/BillingTab.jsx");
  // the same reads, each with its own loading and error
  for (const r of ["zella_admin_business_billing", "zella_billing_overview", "zella_admin_billing_next_bill", "zella_payments_live", "zella_admin_disputes",
    "zella_admin_billing_payments", "zella_owner_billing_costs", "zella_admin_billing_timeline", "zella_admin_card_reminder", "zella_admin_document_link"]) assert.ok(tab.includes(`"${r}"`), r);
  // every section, in the density pass's order (compare/differences.md, 13 Dec 2026): the band and its cards, Needs
  // attention, invoices, the timeline and the owner only costs, then Details with the rest
  const order = ["<Standing ", "<Attention ", "<Payments ", "<Timeline ", "<OwnerCosts ", "<Details ", "<MonthlyBill ", "<BusinessAddons ", "<Usage ", "<CardOnFile ", "<Extras "];
  const at = order.map((x) => tab.indexOf(x));
  assert.ok(at.every((i, k) => i > 0 && (k === 0 || i > at[k - 1])), `sections in order: ${at}`);
  // the pop ups and their gates
  assert.match(tab, /<ConfirmPopup title="Queue the card reminder\?"/);
  assert.match(tab, /\{p\.reminder && manager && /);
  assert.match(tab, /<ConfirmPopup title=\{`Open \$\{doc\.label\.toLowerCase\(\)\} \$\{doc\.ref\}\?`\}/);
  assert.match(tab, /\{deciding && <Decide /);
  // the owner only box: no box at all for anyone the server refuses (O3)
  assert.match(tab, /if \(c\.data\?\.notAllowed\) return null;/);
  assert.match(tab, /Zella Voice owners only/);
  // phones: the sections below the band and Needs attention fold (MA5)
  assert.match(tab, /const q = "\(max-width: 640px\)";/);
  assert.match(tab, /collapsible && narrow/);   // the Part fold stays for phones
  assert.match(tab, /<details /);
  // plan names from the one list, never written here; no admin plan change here (owner, 20 Dec 2026, D-290)
  assert.match(tab, /tierLabel\(plan\.tier\)/);
  assert.doesNotMatch(tab, /charAt\(0\)\.toUpperCase\(\)/);
  assert.match(tab, /\{hasPlan \? "Chosen in setup\." : "Chosen in setup, before go live\."\} Once the owner pays, only the owner changes it, in their CRM or by phone\./);
  // before live: the band says nothing is charged yet (no second strip)
  assert.match(tab, /Nothing is charged until the business goes live and payments are switched on\./);
  // a failed part says what failed, that nothing changed, with Try again; never the server's text
  assert.match(tab, /const Failed = \(\{ what, onRetry \}\) => <BodyState state="error" title=\{what\} detail=\{SECTION_ERROR\} onRetry=\{onRetry\} \/>;/);
  assert.doesNotMatch(tab, /billingTab\.css|className="bt|bt-/);
});

// ---------------------------------------------------------------- Locations tab
test("Locations list: a kit table sorted by what needs action, every read state said, the same gates, requests, holds and fold", () => {
  const tab = src("business/LocationsTab.jsx");
  const list = tab.slice(tab.indexOf("function LocationRow"), tab.indexOf("function HoldDialog"));
  assert.match(list, /const shown = sortCards\(open, cardsById\);/);
  assert.match(list, /<TableHead[^>]*>Location<\/TableHead>/);
  for (const head of ["Status", "Number", "Today", "Staff", "Go live", "Waiting"]) assert.match(list, new RegExp(`>${head}</TableHead>`), head);
  // loading, failed and stale each look different; a figure that didn't load says so, never 0 (UX-1)
  assert.match(list, /locs\.status === "loading"/);
  assert.match(list, /<BodyState state="error" title="Locations couldn't load" detail="Nothing has changed\." onRetry=\{locs\.reload\}/);
  assert.match(list, /locs\.status === "stale" && \(/);
  assert.match(list, /value="Not available" note="Couldn't load"/);
  // Add location only when the server's allowance says so and the admin can manage; otherwise the server's reason
  assert.match(list, /\(add\.mode === "included" \|\| add\.mode === "paid"\) && <Button /);
  assert.match(list, /add\.text &&/);
  // a row opens its location; the name is the real link for keyboards and new tabs
  assert.match(list, /const href = `\/businesses\/\$\{businessId\}\/locations\/\$\{l\.id\}`;/);
  assert.match(list, /href=\{href\}\s*onClick=\{\(e\) => \{ if \(!plainClick\(e\)\) return; e\.preventDefault\(\); onOpen\(l\.id\); \}\}/);
  assert.match(list, /<details /);
  assert.match(list, /Closed locations \(\{closed\.length\}\)/);
  assert.match(list, /canManage && <Button [^>]*onClick=\{\(\) => setCancelReq\(r\)\}>Cancel request<\/Button>/);
  assert.match(list, /canManage && <Button [^>]*onClick=\{\(\) => setHoldOpen\(h\)\}>Choose for the owner<\/Button>/);
  assert.doesNotMatch(list, /className="lc-/);
});

test("One location: kit cards for its page, the same Manage items, next step, settings editors, history and close flow", () => {
  const tab = src("business/LocationsTab.jsx");
  const detail = tab.slice(tab.indexOf("export function LocationDetail"), tab.indexOf("function History("));
  assert.match(detail, /<RowMenu text="Manage" label=\{`Manage \$\{l\.name\}`\} items=\{manage\} \/>/);
  for (const k of ['"rename"', '"main"', '"pause"', '"resume"', '"close"']) assert.ok(detail.includes(`key: ${k}`), k);
  assert.match(detail, /run: \(\) => onCloseFlow\(l\.id\)/);
  assert.match(detail, /const canEdit = canManage && read\?\.settings\?\.can_edit === true && st !== "closed";/);
  for (const t of ["Hours", "Number and texting", "Greeting", "Transfers", "Location knowledge", "Staff", "Address and time zone"]) assert.match(detail, new RegExp(`title="${t}"`), t);
  assert.match(detail, /read\?\.goLiveError && <Notice tone="danger" alert/);
  assert.match(detail, /read\?\.settingsError && <Notice tone="danger" alert/);
  const history = tab.slice(tab.indexOf("function History("), tab.indexOf("function StaffDialog"));
  assert.match(history, /<details ref=\{fold\}/);
  assert.match(history, /The history couldn't load\./);
  assert.doesNotMatch(detail + history, /className="lc-|className=\{`lc-/);
});

test("a partial go live list (checksOf partial) is said as shown, never as the whole, in a section's strip", () => {
  const rows = [{ key: "phone", title: "Phone line", ok: true }, { key: "voice", title: "Voice connection", ok: false }];
  const open = sectionTodo({ rows, partial: true }, "phone");
  assert.match(open.text, /^1 of 2 shown go live checks done\./);
  assert.match(open.text, /Some checks aren't shown here\./);
  const done = sectionTodo({ rows: [rows[0]], partial: true }, "phone");
  assert.equal(done.title, "1 of 1 shown go live check done.");
  assert.match(done.text, /Some checks aren't shown here\./);
});


// ---------------------------------------------------------------- the leftovers: Go live readiness
test("Go live readiness (the Overview's See all dialog) is a kit card: check rows with words, partial lists said as shown", () => {
  const cards = src("business/OverviewCards.jsx");
  const card = cards.slice(cards.indexOf("export function GoLiveReadinessCard("), cards.indexOf("const money = "));
  assert.match(card, /<CheckRow key=\{r\.key\}/);
  assert.match(card, /<BodyState state="error" title="Go live readiness didn't load"/);
  assert.doesNotMatch(card, /className="[^"]*(owner-panel|op-card|op-checks|bd-golive)/);
  assert.doesNotMatch(src("business/shared.jsx"), /export function Check\(/);
});

// ---------------------------------------------------------------- the leftovers: Languages and Voice (shared panels)
test("Languages and Voice are kit cards with the same reads, saves, plan rules, leave guard and a failed read that hides server text", () => {
  const parts = src("components/zv/SettingsParts.jsx");
  // a failed read says what didn't load, with Try again, never the server's own text (the old LoadState printed it)
  assert.match(parts, /<StateView state="error" title=\{`\$\{what\} didn't load`\} detail="Nothing was changed\. Try again\." onRetry=\{state\.reload\}/);
  assert.doesNotMatch(parts, /state\.error\}/);
  assert.match(parts, /<Button type="button" variant="outline" onClick=\{form\.cancel\} disabled=\{!form\.dirty \|\| form\.busy\}>Cancel<\/Button>/);
  const voice = src("settings/VoicePanel.jsx");
  assert.match(voice, /import \{ useAsync, useForm \} from "\.\/SettingsKit";/);   // useForm keeps the leave guard (UX-5)
  assert.match(voice, /supabase\.rpc\("zella_business_voice_save", \{ p_business_id: businessId, p_voice_id: values\.voice \|\| null \}\)/);
  assert.match(voice, /\{data\.can_edit \? <PanelSaveBar /);
  assert.match(voice, /<div className="zs /);   // the carousel keeps the settings tokens it reads
  const langs = src("business/LanguagesCard.jsx");
  assert.match(langs, /supabase\.rpc\("zella_business_language_save", \{/);
  assert.match(langs, /disabled=\{!canEdit \|\| \(!on && \(v\.extras\.length >= 3 \|\| Boolean\(why\)\)\)\}/);
  assert.match(langs, /<PanelSaveBar form=\{form\} onSave=\{save\} disabled=\{Boolean\(refusal\)\} \/>/);
  assert.match(langs, /<label htmlFor=\{ids\.main\}/);
  for (const f of [voice, langs]) assert.doesNotMatch(f, /<Card |<Banner|LoadState|zs-chip|zs-field/);
  // a business chooses its voice on the receptionist's own page (D-380); its Settings leads there
  assert.doesNotMatch(src("BusinessSettings.jsx"), /VoicePanel/);
  assert.match(src("BusinessSettings.jsx"), /page\("voice", [^\n]*<OnItsPage /);
});

// ---------------------------------------------------------------- the leftovers: Add ons on Billing
test("Add ons is a kit card with the same saves, keys, reasons and confirm boxes; a failed read is an error with Try again", () => {
  const a = src("admin/BusinessAddons.jsx");
  assert.match(a, /<Card className="tw:min-w-0" aria-labelledby="po-bao-title">/);
  assert.match(a, /<StateView state="error" title="Add ons didn't load" detail=\{`\$\{error\} Nothing was changed\.`\} onRetry=\{load\} retrying=\{retrying\} \/>/);
  assert.match(a, /disabled=\{busy \|\| retrying \|\| reason\.trim\(\)\.length < 5 \|\| numbers\.length < need\}/);
  assert.match(a, /<Confirm id="po-bao-confirm"/);
  // the confirm box is declared once at the top (an inline one would lose the reason's focus on every key)
  assert.match(a, /^function Confirm\(\{ id, title, children \}\) \{/m);
  assert.doesNotMatch(a, /className="po-card"|owner-secondary-button|className="bd-confirm"/);
});

// ---------------------------------------------------------------- the leftovers: the close flow and the location pop-ups
test("Closing a location is a kit page flow with the same steps, gates, typed confirmation and refusals", () => {
  const c = src("business/LocationClose.jsx");
  assert.match(c, /<ol className="[^"]*" aria-label="Close steps">/);
  assert.match(c, /aria-current=\{i \+ 1 === n \? "step" : undefined\}/);
  assert.match(c, /<TypedConfirm word=\{l\.name\} value=\{typed\} onChange=\{setTyped\} verb="close it" disabled=\{busy\} \/>/);
  assert.match(c, /<Button type="button" variant="destructive" onClick=\{closeIt\} disabled=\{busy \|\| !canManage\}>/);
  assert.match(c, /disabled=\{busy \|\| \(n === 1 && blocked1\)\}/);
  // a figure that didn't load says so, never "?"
  assert.match(c, /const tile = \(v, bad, none = false\) => \(v === null \? \(bad \? \(none \? EMPTY : "Not available"\) : "…"\) : v\);/);
  // with no other live location nothing was read: both tiles show the empty value and say why (owner, 25 Dec 2026)
  assert.match(c, /value=\{tile\(tiles\.future, preview === null, !to\)\} note=\{tileNote\}/);
  assert.match(c, /value=\{tile\(tiles\.callbacks, preview === null, !to\)\} note=\{tileNote\}/);
  assert.match(c, /value=\{tile\(tiles\.peopleOnly, card === null\)\}/);
  assert.match(c, /role="complementary" aria-label="What happens"/);
  assert.doesNotMatch(c, /className="lc-|owner-primary-button|owner-secondary-button|bd-danger-button/);
});

test("The location pop-ups keep the shared pop-up system and its parts; their Locations only pieces are kit classes", () => {
  const p = src("business/LocationPopups.jsx");
  assert.match(p, /import \{ Popup, FootNote, Saving \} from "\.\.\/ui\/Popup";/);
  assert.match(p, /<Card className="[^"]*" aria-label=\{`Preview of \$\{Nm\}`\} role="group">/);
  assert.match(p, /<StatusBadge tone="neutral">\{sent \? "Setting up" : "Preview, not added yet"\}<\/StatusBadge>/);
  const tab = src("business/LocationsTab.jsx");
  for (const f of [p, tab]) assert.doesNotMatch(f, /className="lc-|className=\{`lc-/);
  assert.doesNotMatch(tab, /import "\.\/locations\.css";/);
});

// ---------------------------------------------------------------- owner, 13 Dec 2026: Calls filter tabs and side panels
import { CALL_FILTERS, callArgs, callDetailView, filterUnsupported } from "../src/business/sectionKit.js";

test("Calls filter: All, Answered, Transferred, Missed sent as p_filter; null for All", () => {
  assert.deepEqual(CALL_FILTERS.map(([k, l]) => [k, l]), [[null, "All"], ["answered", "Answered"], ["transferred", "Transferred"], ["missed", "Missed"]]);
  const a = callArgs("b1", { filter: "missed", offset: 25, from: "2026-01-01T00:00:00.000Z" });
  assert.deepEqual(a, { p_from: "2026-01-01T00:00:00.000Z", p_to: null, p_business: "b1", p_direction: null, p_status: null, p_outcome: null,
    p_failed_only: false, p_q: null, p_limit: 25, p_offset: 25, p_filter: "missed" });
  assert.equal(callArgs("b1", { filter: null, offset: 0, from: "x" }).p_filter, null);
  // before #805 the argument is left out entirely, so the old function still answers
  assert.ok(!("p_filter" in callArgs("b1", { filter: null, offset: 0, from: "x", withFilter: false })));
  assert.equal(callArgs("b1", { filter: "missed", offset: 0, from: "x" }).p_q, null, "never a search by digits");
});

test("Calls filter: a server without p_filter (PGRST202 or an unknown argument) is recognised; other errors are not", () => {
  assert.equal(filterUnsupported({ code: "PGRST202", message: "This page needs the latest Zella Voice update." }), true);
  assert.equal(filterUnsupported({ code: "", message: "Could not find the function public.zella_admin_calls(p_filter, ...) in the schema cache" }), true);
  assert.equal(filterUnsupported({ code: "42883", message: "function zella_admin_calls(p_filter => text) does not exist" }), true);
  for (const e of [{ code: "42501", message: "NOT_ALLOWED" }, { message: "Couldn't reach the server." }, null]) assert.equal(filterUnsupported(e), false);
});

test("CodeAnt on #816: on a server without p_filter, the filtered read's fallback and the rerun its cleared filter starts send one plain query", async () => {
  const kit = await import("../src/business/sectionKit.js");
  assert.equal(typeof kit.callsReader, "function", "sectionKit.js has callsReader");
  const sent = [];
  // the first plain query is held until the test lets it answer, so the rerun really starts while it is in flight
  let release;
  const gate = new Promise((r) => { release = r; });
  let hold = true;
  const read = async (a) => {
    sent.push(a);
    if ("p_filter" in a) throw { code: "PGRST202", message: "Could not find the function" };
    const n = sent.length;
    if (hold) { hold = false; await gate; }
    return { rows: [], total: 3, n };
  };
  const reader = kit.callsReader(read);
  const args = (offset) => (f, withFilter) => callArgs("b1", { filter: f, offset, from: "x", withFilter });
  const d1 = {};
  let off = 0;
  const turnOff = () => { off += 1; };
  // Missed picked: the filtered read fails as unsupported, the plain list is read, the tabs hide and the filter clears.
  // The rerun starts while the first read is still in flight (turnOff has run, its answer hasn't come): wait for turnOff
  // only, never for the first answer, so the test covers the overlap it is about
  let turnedOff;
  const offNow = new Promise((r) => { turnedOff = r; });
  const first = reader({ key: ["b1", 0, d1], filterOn: true, filter: "missed", args: args(0), turnOff: () => { turnOff(); turnedOff(); } });
  let firstDone = false;
  first.then(() => { firstDone = true; });
  await offNow;
  assert.equal(off, 1);
  // the cleared filter reruns the read (React drops the first one's answer): it shares the plain query already sent
  const againP = reader({ key: ["b1", 0, d1], filterOn: false, filter: null, args: args(0), turnOff });
  assert.equal(firstDone, false, "the rerun started before the first read answered");
  release();
  const [answer, again] = await Promise.all([first, againP]);
  assert.equal(again, answer, "the very same answer, not a second read");
  assert.equal(sent.filter((a) => "p_filter" in a).length, 1, "one filtered try");
  assert.equal(sent.filter((a) => !("p_filter" in a)).length, 1, "one plain query, not two");
  // a later page, or a Try again of the same page, reads afresh
  await reader({ key: ["b1", 10, d1], filterOn: false, filter: null, args: args(10), turnOff });
  await reader({ key: ["b1", 10, d1], filterOn: false, filter: null, args: args(10), turnOff });
  assert.equal(sent.filter((a) => !("p_filter" in a)).length, 3);
  // All picked (no filter to clear, so no rerun): the fallback's own plain read is the answer and nothing is kept for later
  const sent0 = sent.length;
  const d2 = {};
  assert.equal((await reader({ key: ["b1", 0, d2], filterOn: true, filter: null, args: args(0), turnOff })).n, sent0 + 2);
  await reader({ key: ["b1", 0, d2], filterOn: false, filter: null, args: args(0), turnOff });
  assert.equal(sent.length, sent0 + 3);
  // any other failure is said as one, and the filter stays on
  const failing = kit.callsReader(async () => { throw { code: "42501", message: "NOT_ALLOWED" }; });
  await assert.rejects(failing({ key: ["b1", 0, d1], filterOn: true, filter: "missed", args: args(0), turnOff }), { code: "42501" });
  assert.equal(off, 2);
});

test("Calls tab: the tabs send p_filter; without #805 they hide and the plain list shows, never an error or an empty list", () => {
  const tab = src("business/CallsTab.jsx");
  // the filter is off only for the page load it failed on; Refresh (a new detail answer) asks again
  assert.match(tab, /const \[filterOffFor, setFilterOffFor\] = useState\(null\);\n  const filterOn = filterOffFor === null \|\| filterOffFor !== data;/);
  // the read tries with p_filter, and on an unsupported answer reads again without it and hides the tabs (callsReader,
  // tested above: one plain query, shared with the rerun the cleared filter starts)
  assert.match(tab, /key: \[businessId, offset, data\], filterOn, filter,/);
  assert.match(tab, /turnOff: \(\) => \{ if \(shownData\.current !== data\) return; setFilterOffFor\(data\); setFilter\(null\); \},/);
  assert.match(tab, /\}\), \[businessId, offset, filter, data\]\);/);
  assert.match(tab, /\{filterOn && <div role="group" aria-label="Show calls"/);
  // filters, not tabs: each is a toggle button (aria-pressed), so no arrow key keyboard model is promised (CodeAnt on #816)
  assert.match(tab, /<button key=\{l\} type="button" aria-pressed=\{filter === k\} onClick=/);
  assert.doesNotMatch(tab, /role="tab"/);
  assert.doesNotMatch(tab, /aria-selected=\{filter === k\}/);
  // an empty filtered list says so, never "no calls in the last year"
  assert.match(tab, /No \$\{label\.toLowerCase\(\)\} calls in the last year/);
});

test("Call detail view: when, direction, what happened, status, length and an opened summary; never a caller number", () => {
  const d = { call: { id: "c1", direction: "inbound", status: "completed", answered: true, outcome: "booked", duration_seconds: 125, started_at: "2026-12-13T15:00:00Z",
    created_at: "2026-12-13T15:01:00Z", from: "+1 *** *** 0101", to: "+1 *** *** 0100", number: "+15555550100", ai_handled: true, transfer_status: "completed" },
  content_allowed: true, content: { summary: "Booked a drain cleaning for Friday.", transcript: "..." } };
  const v = callDetailView(d);
  assert.equal(v.direction, "Inbound");
  assert.equal(v.what, "Booked an appointment");
  assert.deepEqual(v.status, { word: "Answered", tone: "success" });
  assert.equal(v.length, "2 min");
  assert.equal(v.whenIso, "2026-12-13T15:00:00.000Z");
  assert.equal(v.summary, "Booked a drain cleaning for Friday.");
  assert.equal(v.canOpenSummary, false, "already opened");
  assert.doesNotMatch(JSON.stringify(v), /0100|0101|\*\*\*|transcript/);
  const closed = callDetailView({ call: { ...d.call, has_transcript: true }, content_allowed: true, content: null });
  assert.equal(closed.summary, null);
  assert.equal(closed.canOpenSummary, true);
  assert.equal(callDetailView({ call: { ...d.call, has_transcript: true }, content_allowed: false }).canOpenSummary, false);
  assert.equal(callDetailView(null), null);
});

test("Calls and Support rows open a kit Sheet with focus trap, Escape, loading, error and empty states; keyboard can open them", () => {
  const calls = src("business/CallsTab.jsx");
  assert.match(calls, /<Sheet open=\{Boolean\(picked\)\} onOpenChange=\{\(o\) => \{ if \(!o\) close\(\); \}\}>/);
  // focus goes back to the row's button that opened it (the panel unmounts, so it is put back explicitly)
  assert.match(calls, /const close = \(\) => \{ setPicked\(null\); const el = opener\.current; requestAnimationFrame\(\(\) => el\?\.isConnected && el\.focus\(\)\); \};/);
  assert.match(calls, /rpc\("zella_admin_call_detail", \{ p_call_id: picked, p_with_content: content \}\)/);
  assert.match(calls, /<button type="button" [^>]*onClick=\{\(e\) => open\(r\.id, e\.currentTarget\)\}/);
  assert.match(calls, /<BodyState state="error" title="This call didn't load"/);
  assert.match(calls, /Opening the call's notes \(its summary, if one was recorded\) is recorded in the audit log under your name\./);
  assert.doesNotMatch(code("business/CallsTab.jsx"), /\.from\b|\.to\b|\.caller\b|\.number\b/);
  const sup = src("business/SupportTab.jsx");
  assert.match(sup, /<Sheet open=\{Boolean\(picked\)\} onOpenChange=\{\(o\) => \{ if \(!o\) close\(\); \}\}>/);
  assert.match(sup, /requestAnimationFrame\(\(\) => el\?\.isConnected && el\.focus\(\)\)/);
  assert.match(sup, /callOwnerFunction\("tickets_list", \{ businessId, ticketId \}\)/);
  assert.match(sup, /can\?\.\("support\.manage"\)/);
  assert.match(sup, /<BodyState state="error" title="The conversation didn't load"/);
  assert.match(sup, /No replies yet\./);
  // Support opens on its open and in progress list with nothing chosen, so the button says where it goes, and a ticket not
  // in that list says where to find it (CodeAnt on #816)
  assert.match(sup, /\{canSupport && <Button type="button" onClick=\{\(\) => navigate\("\/support"\)\}>Go to Support<\/Button>\}/);
  assert.match(sup, /\{canSupport && !\["open", "in_progress"\]\.includes\(t\.status\) && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">In Support, choose All to find this ticket\.<\/p>\}/);
  assert.doesNotMatch(sup, /Open in Support/);
});

// ---------------------------------------------------------------- density pass (compare/differences.md, 13 Dec 2026)
import { activityLines, callLength, callStatusOf, callWhat, callWhen, hoursSentence, isSystemRecord, lastSeen, readyChecks } from "../src/business/sectionKit.js";

test("call words like the mock-up: relative day in the business's zone, sentences, rounded length, Transferred", () => {
  const now = Date.parse("2026-12-13T20:00:00Z");   // 3 PM in New York
  assert.equal(callWhen("2026-12-13T15:42:00Z", "America/New_York", now), "Today, 10:42 AM");
  assert.equal(callWhen("2026-12-12T21:58:00Z", "America/New_York", now), "Yesterday, 4:58 PM");
  assert.equal(callWhen("2026-12-09T19:03:00Z", "America/New_York", now), "Dec 9, 2:03 PM");
  assert.equal(callWhen("2025-12-09T19:03:00Z", "America/New_York", now), "Dec 9, 2025, 2:03 PM");
  assert.equal(callWhen(null, "America/New_York", now), "Not recorded");
  assert.equal(callWhat({ outcome: "booked" }), "Booked an appointment");
  assert.equal(callWhat({ outcome: "left_message" }), "Took a message");
  assert.equal(callWhat({ outcome: "resolved", transfer_status: "connected" }), "Transferred to a person");
  assert.equal(callWhat({ outcome: "other", status: "missed" }), "Missed call");
  assert.equal(callWhat({ outcome: null, status: "completed" }), "No outcome recorded");
  // Answered only from the server's flag (D-286): a completed call without it is Ended, never Answered (UX-1)
  assert.deepEqual(callStatusOf({ status: "completed", answered: true }), { word: "Answered", tone: "success" });
  assert.deepEqual(callStatusOf({ status: "completed", answered: false }), { word: "Not answered", tone: "neutral" });
  assert.deepEqual(callStatusOf({ status: "completed" }), { word: "Ended", tone: "neutral" });
  assert.deepEqual(callStatusOf({ status: "answered" }), { word: "In progress", tone: "neutral" });
  assert.deepEqual(callStatusOf({ status: "completed", transfer_status: "connected" }), { word: "Transferred", tone: "neutral" });
  assert.deepEqual(callStatusOf({ status: "missed" }), { word: "Missed", tone: "danger" });
  assert.deepEqual(callStatusOf({ status: "missed", direction: "outbound" }), { word: "No answer", tone: "danger" });
  // a failed call reads as the shared call labels say it (copy/labels.js callResult: "Didn't connect"; CodeAnt on #816)
  assert.deepEqual(callStatusOf({ status: "failed" }), { word: "Didn't connect", tone: "danger" });
  assert.equal(callLength(174), "3 min");
  assert.equal(callLength(0), "0 min");
  assert.equal(callLength(25), "Under 1 min");
  assert.equal(callLength(3900), "1 h 5 min");
  assert.equal(callLength(null), "Not recorded");
});

test("hours in one sentence, 12 hour times, closed days said; nothing saved is empty (Not set)", () => {
  const h = { mon: { open: "08:00", close: "18:00" }, tue: { open: "08:00", close: "18:00" }, wed: { open: "08:00", close: "18:00" },
    thu: { open: "08:00", close: "18:00" }, fri: { open: "08:00", close: "18:00" }, sat: { open: "09:00", close: "13:00" }, sun: { closed: true } };
  assert.equal(hoursSentence(h), "Monday to Friday 8 AM to 6 PM, Saturday 9 AM to 1 PM, Sunday closed");
  assert.equal(hoursSentence({ mon: { open: "08:30", close: "17:15" } }), "Monday 8:30 AM to 5:15 PM");
  assert.equal(hoursSentence({}), "");
  assert.equal(hoursSentence(null), "");
  // split shifts: every range of the day (the saved ranges, or the setup's extra), never only the first (CodeAnt on #816)
  const split = { open: "09:00", close: "12:00", ranges: [{ open: "09:00", close: "12:00" }, { open: "13:00", close: "17:00" }] };
  assert.equal(hoursSentence({ mon: split, tue: split, wed: { open: "09:00", close: "12:00" } }),
    "Monday to Tuesday 9 AM to 12 PM and 1 PM to 5 PM, Wednesday 9 AM to 12 PM");
  assert.equal(hoursSentence({ mon: { open: "09:00", close: "12:00", extra: [{ open: "13:00", close: "17:00" }] } }), "Monday 9 AM to 12 PM and 1 PM to 5 PM");
});

test("activity lines: no ids, JSON or internal settings; money and stored words said plainly", () => {
  const lines = activityLines({ status: "pending_review", user_id: null, checks: null },
    { status: "verified", user_id: "a1a1a1a1-0000-4000-8000-000000000002", checks: { current: true }, price_cents: 49900, dedupe_minutes: 30, is_active: true });
  assert.deepEqual(lines, ["Status: Awaiting review → Verified", "Price: $499.00", "Is active: Yes"]);
  assert.doesNotMatch(JSON.stringify(activityLines(null, { dedupe_minutes: 30 })), /Dedupe/);
  assert.equal(isSystemRecord({ action: "privileged_insert", entity_type: "automations" }), true);
  assert.equal(isSystemRecord({ action: "automation.paused", entity_type: "automation" }), false);
});

test("the Ready card's list leads with the owner, hours and phone, worded as the step to take", () => {
  const rows = [{ key: "steps", title: "Setup steps", ok: false }, { key: "phone", title: "Phone line", ok: false }, { key: "owner", title: "Owner", ok: false },
    { key: "hours", title: "Opening hours", ok: true }, { key: "mystery", title: "Something new", ok: false }];
  assert.deepEqual(readyChecks(rows).map((r) => r.title), ["Invite the owner", "Add opening hours", "Assign a phone number", "Finish the setup steps", "Something new"]);
});

test("last sign in reads Today, Yesterday or the date, in the business's zone", () => {
  const now = Date.parse("2026-12-13T20:00:00Z");
  assert.equal(lastSeen("2026-12-13T17:56:00Z", "America/New_York", now), "Today");
  assert.equal(lastSeen("2026-12-12T17:56:00Z", "America/New_York", now), "Yesterday");
  assert.equal(lastSeen("2026-12-09T17:56:00Z", "America/New_York", now), "Dec 9, 2026");
  assert.equal(lastSeen(null, "America/New_York", now), "Never");
});

test("a section's strip is short: a lead and a count, never a run on list of every check", () => {
  const rows = [{ key: "receptionist", title: "AI receptionist and its instructions", ok: false }, { key: "hours", title: "Opening hours", ok: true },
    { key: "knowledge", title: "At least one approved answer", ok: false }];
  const t = sectionTodo({ rows }, "receptionist");
  assert.equal(t.title, "The AI receptionist isn't set up yet.");
  assert.equal(t.text, "1 of 3 go live checks done. It answers calls only after this business goes live.");
  const a = sectionTodo({ rows: [{ key: "automations", title: "x", ok: false }] }, "automations");
  assert.equal(a.title, "Nothing is sent before go live.");
});

test("Calls tab density: ten a page, the business's clock with the exact time on hover, a short line before any call", () => {
  const tab = src("business/CallsTab.jsx");
  assert.match(tab, /const CALLS_PAGE = 10;/);
  assert.match(tab, /callRows\(list\.data\?\.rows, tz\)/);
  assert.match(tab, /title=\{r\.exact\}/);
  assert.match(tab, /No calls yet\. Callers' numbers are never shown here\./);
  assert.match(tab, /<Pager view=\{pagerView\(list\.data\?\.total, offset, CALLS_PAGE\)\}/);
});

test("Automations density: set up rows first, the rest folded, one badge, no 'Not in use', a true count of those on", () => {
  const list = src("AutomationOverview.jsx");
  assert.doesNotMatch(list, /Preferred for this business/);
  assert.doesNotMatch(list, /Not in use\./);
  assert.match(list, /const setUp = items\.filter\(\(i\) => i\.row\);/);
  assert.match(list, /<details className="tw:group/);
  assert.match(list, /Not set up \(\{notSet\.length\}\)/);
  const tab = src("business/AutomationsTab.jsx");
  // paused ones are not "turned on" (the old count included them)
  assert.match(tab, /const on = \(data\.automations \?\? \[\]\)\.filter\(\(a\) => a\.status === "active"\)\.length;/);
  assert.doesNotMatch(tab, /Turning one on starts it\./);
});

test("each automation row's action gets its own row (Pause, Resume, Set up)", () => {
  assert.match(src("AutomationOverview.jsx"), /action=\{renderAction \? renderAction\(row, type\) : null\}/);
});

test("Activity density: the newest four, the rest behind All activity, system records only when asked, plain lines", () => {
  const tab = src("business/ActivityTab.jsx");
  assert.match(tab, /const SHOWN = 4;/);
  assert.match(tab, /activityLines\(log\.old_data, log\.new_data\)/);
  assert.doesNotMatch(tab, /changeLines/);
  assert.match(tab, /isSystemRecord\(log\)/);
  assert.match(tab, /aria-pressed=\{system\}/);
  assert.match(tab, /\{all \? "Show the newest 4" : more \? `Show the \$\{list\.length\} loaded` : `All activity \(\$\{list\.length\}\)`\}/);
  assert.match(tab, /title=\{formatDateTime\(log\.created_at\)\}/);
});

test("AI receptionist density: six sections and Details, hours in one sentence, badges only where the mock-up has them", () => {
  const tab = src("business/ReceptionistTab.jsx");
  assert.match(tab, /\["Hours", hoursSentence\(kb\.hours\), true\]/);
  assert.match(tab, /\["Greeting", voice\.greeting, true\]/);
  assert.match(tab, /\["Service area", kb\.service_area, true\]/);
  assert.doesNotMatch(tab, /DAYS\.map/);
  // Call routing, What callers get, Languages and Voice in one Details fold
  assert.match(tab, /<Details title="Details" note="Call routing, what callers get, languages, voice and the AI model" lazy>/);
  assert.match(tab, /\{ id: "bd-rc-details", icon: "tune", label: "Details" \}/);
  // before live, empty Services and Policies wait until there is something to show
  assert.match(tab, /const showServices = !before \|\| Boolean\(kb\.services\?\.length\);/);
  assert.match(tab, /formatPhone\(esc\.transfer_to\.phone\)/);
  assert.match(src("business/ReceptionistCards.jsx"), /\["Transfer number", phone\(routing\.transfer_number\)\]/);
  const kit = src("business/kit.jsx");
  assert.match(kit, /<Missing badge=\{missingBadge && flag === true\} \/>/);
});

test("People density: last sign in as Today or the date, waiting invitations as a list with Send again, accepted ones folded", () => {
  const tab = src("business/PeopleTab.jsx");
  assert.match(tab, /lastSeen\(m\.last_sign_in_at, tz\)/);
  assert.doesNotMatch(tab, />Added<\/TableHead>/);
  // the open ones are listed (failed and expired too, to send again); only those on their way are counted as waiting
  assert.match(tab, /const \{ open: waiting, description: inviteWords, accepted, revoked \} = invitationGroups\(data\.invitations \?\? \[\], Date\.now\(\)\);/);
  assert.match(tab, /<Details title=\{`Accepted invitations \(\$\{accepted\.length\}\)`\}/);
  assert.match(tab, /i\.id === invitation\?\.id && canResend/);
  assert.match(tab, /\{i\.last_error && <span/);
  // Show contact details only when there is someone to show
  assert.match(tab, /canManage && data\.contactsMasked && \(members\.length > 0 \|\| invitations\.length > 0\) && \(revealed/);
});

test("Configuration density: one line module rows, Discard only with changes, terms as facts, no strip", () => {
  const c = src("BusinessAdminControls.jsx");
  // the dependency note is the only second line; the description is the row's hover tip
  assert.match(c, /line=\{needed\.length && draft\[m\.id\] \? `Needed by \$\{needed\.map\(\(n\) => n\.name\)\.join\(", "\)\}`\s*: lacking\.length && !draft\[m\.id\] \? `Needs \$\{lacking\.map\(nameOf\)\.join\(" and "\)\}, which this industry doesn't offer`\s*: ""\}/);
  assert.match(c, /\{dirty && <Button type="button" variant="outline" size="sm" disabled=\{saving\} onClick=\{onDiscard\}>Discard<\/Button>\}/);
  const tab = src("business/ConfigurationTab.jsx");
  assert.doesNotMatch(tab, /<ToDo /);
  assert.doesNotMatch(tab, /<Table/);
  assert.match(tab, /const TERMS = TERM_ROWS\.filter\(\(\[singular\]\) => singular !== "visit"\);/);
  assert.match(tab, /custom \? `\$\{used\}, industry default \$\{def\}` : used/);
});

import { usageStat } from "../src/business/sectionKit.js";
test("Billing usage cards: the plan's allowance used, with its bar; before a period, Not started", () => {
  const ov = { period: { from: "2026-12-01T05:00:00Z", to: "2027-01-01T05:00:00Z", days_left: 18 }, plan: { tier: "nova" },
    balances: [{ resource: "minutes", kind: "plan", granted: 600, used: 312 }, { resource: "texts", kind: "plan", granted: 800, used: 86 }, { resource: "minutes", kind: "pack", granted: 100, used: 0 }] };
  assert.deepEqual(usageStat(ov, "minutes"), { value: "312 of 600", pct: 52, note: "The owner is alerted at 80%" });
  assert.deepEqual(usageStat(ov, "texts"), { value: "86 of 800", pct: 11, note: "The owner is alerted at 80%" });
  assert.deepEqual(usageStat({ balances: [] }, "minutes"), { value: "Not started", pct: null, note: "Usage is counted from go live" });
  assert.deepEqual(usageStat(null, "minutes"), { value: "Not available", pct: null, note: "" });
});

test("Billing density: one band, three number cards, attention only when needed, the rest in Details", () => {
  const tab = src("business/BillingTab.jsx");
  // no strip before live and no second band: the band says it once, payments off included
  assert.doesNotMatch(tab, /<ToDo /);
  assert.doesNotMatch(tab, /<Notice tone="info" icon="power_settings_new">/);
  assert.match(tab, /Payments are off, so approvals are recorded as dry runs\./);
  // no plan yet: the band says so; the plan is chosen in setup, never from this tab (owner, 20 Dec 2026, D-290)
  assert.match(tab, /hasPlan \? s\.word : "No plan yet"/);
  assert.doesNotMatch(tab, /onOpenSetup/);
  // the number cards: Next bill, AI minutes and Texts; Owed now only when something is owed
  assert.match(tab, /<StatCard label="AI minutes this period"/);
  assert.match(tab, /<StatCard label="Texts this period"/);
  assert.match(tab, /\{owed && <StatCard label="Owed now"/);
  assert.doesNotMatch(tab, /<StatCard label="Plan"/);
  // Needs attention only with something in it; the card problem waits for go live
  assert.match(tab, /if \(!loading && a\.count === 0 && !anyError\) return null;/);
  assert.match(tab, /problems: afterLive \? v\.problems : v\.problems\.filter\(\(p\) => p\.key !== "card"\)/);
  // filters only when there is something to filter
  assert.match(tab, /\{\(total > 0 \|\| state\) && <div role="group" aria-label="Show"/);
  // the monthly bill, add ons, usage details, card and extras in Details; with no plan, the plan parts wait
  assert.match(tab, /<Details title="Details" note=\{detailsNote\} lazy>/);
  assert.match(tab, /\{hasPlan && <MonthlyBill /);
  assert.match(tab, /\{hasPlan && <BusinessAddons /);
});

test("Support density: rows show they open (a chevron), and before live the empty card says where requests come from", () => {
  const tab = src("business/SupportTab.jsx");
  assert.match(tab, /<Icon name="chevron_right" size="sm" className="tw:text-muted-foreground" \/>/);
  assert.match(tab, /Once the owner joins, they can ask Zella Voice for help from their CRM\./);
  assert.match(tab, /wentLive\(b\)/);
});

test("CodeAnt on #816: the Billing Details summary names the card only when the billing read came back (CardOnFile shows nothing without it)", () => {
  const tab = readFileSync(new URL("../src/business/BillingTab.jsx", import.meta.url), "utf8");
  assert.match(tab, /const detailsNote = \[hasPlan && "Monthly bill, add ons and usage", Boolean\(bill\.data\) && "card", extrasAny && "extra locations and numbers"\]/);
});

test("CodeAnt on #816: People counts only a full read (business_detail sends at most 100 members)", () => {
  assert.deepEqual(tabCounts({ members: Array.from({ length: 100 }, () => ({})) }), {});
  assert.deepEqual(tabCounts({ members: Array.from({ length: 99 }, () => ({})) }), { people: 99 });
});

test("CodeAnt on #816: a past call never makes the voice line say it is answering now", () => {
  const base = { business_state: "active", phone: true, phone_numbers: 1, vapi_linked: true, receptionist: "active", calendar: false, leads: false, lead_sources: [] };
  const voice = (s) => connectionCards({ available: true, state: { ...base, ...s } }, { now: Date.parse("2026-12-13T20:00:00Z") }).find((c) => c.key === "voice").text;
  assert.match(voice({ answering: false, last_served_at: "2026-12-10T20:00:00Z" }), /^Not answering now, last call /);
  assert.match(voice({ answering: true, last_served_at: "2026-12-13T19:00:00Z" }), /^Answering calls, last call /);
  assert.equal(voice({ answering: false, last_served_at: null }), "Linked, no call answered yet");
});

test("CodeAnt on #816: the Phone number card shows an active number before a newer paused one", () => {
  const state = { business_state: "active", phone: true, phone_numbers: 1, vapi_linked: false, receptionist: "none", answering: false, calendar: false, leads: false, lead_sources: [] };
  const numbers = [{ e164: "+15555550111", status: "paused" }, { e164: "+15555550100", status: "active" }];
  const text = connectionCards({ available: true, state }, { numbers }).find((c) => c.key === "phone").text;
  assert.match(text, /^\(555\) 555 0100|^\+?1? ?\(?555\)? ?555.?0100/);
});

test("CodeAnt on #816: small fixes on the Billing, automations, add ons and closing pages", () => {
  const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  // the bill reads follow the header's Refresh (a new business_detail answer)
  assert.match(src("business/BillingTab.jsx"), /<BillingPage businessId=\{businessId\} refresh=\{data\} /);
  assert.match(src("business/BillingTab.jsx"), /const bill = useLoad\(\(\) => rpc\("zella_admin_business_billing", [^)]*\), \[businessId, refresh\]\);/);
  // "Nothing needs you" only when every read came back
  assert.match(src("business/BillingTab.jsx"), /\{a\.count === 0 && !bill\.error && !failed\.error && !open\.error && !disputes\.error && \(/);
  // only an active automation sends
  assert.match(src("AutomationOverview.jsx"), /const on = row\?\.status === "active";/);
  // Undo also drops the numbers picked for that change
  assert.match(src("admin/BusinessAddons.jsx"), /onClick=\{\(\) => \{ setWant\(\{\}\); setKeep\(\[\]\); setReason\(""\); setNumbers\(\[\]\); \}\}/);
  // moving callbacks needs businesses.manage, like every other step of closing
  assert.match(src("business/LocationClose.jsx"), /disabled=\{busy \|\| !canManage \|\| moveReason\.trim\(\)\.length < 3\} onClick=\{\(\) => moveItems\(false\)\}/);
});

test("CodeAnt on #816: Yesterday is the calendar day before, even across a clock change", async () => {
  const { callWhen } = await import("../src/business/sectionKit.js");
  // Nov 1, 2026 in New York is 25 hours long (fall back). Late that evening, 24 hours earlier is still Nov 1, yet a call
  // on Oct 31 is yesterday
  const now = Date.parse("2026-11-02T04:30:00Z");   // 11:30 PM EST, Nov 1
  assert.equal(callWhen("2026-11-01T03:00:00Z", "America/New_York", now), "Yesterday, 11:00 PM");   // Oct 31, 11 PM EDT
  assert.equal(callWhen("2026-11-01T05:00:00Z", "America/New_York", now), "Today, 1:00 AM");
  // a sign in on Oct 31 is yesterday too
  const { lastSeen } = await import("../src/business/sectionKit.js");
  assert.equal(lastSeen("2026-11-01T03:00:00Z", "America/New_York", now), "Yesterday");
});

test("CodeAnt on #816: a failed read is said as not loaded, and a receptionist not set up says so", () => {
  const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  const close = src("business/LocationClose.jsx");
  assert.match(close, /locs\.status === "error" \? "The location didn't load\. Nothing was changed\."/);
  assert.match(close, /\{locs\.status === "error" && <Button type="button" variant="outline" size="sm" onClick=\{\(\) => locs\.reload\(\)\}>Try again<\/Button>\}/);
  // business_detail can't tell a failed connections read from one not switched on: the words cover both
  assert.match(src("business/PhoneTab.jsx"), /Connection checks didn't load, or aren't switched on yet\. Refresh to try again, or ask the Zella Voice team\./);
  assert.match(src("business/ReceptionistTab.jsx"), /r\.status === "active" \? "Live" : r\.status === "missing" \? "Not set up" : "Off, not connected"/);
});

test("CodeAnt on #816: with a full page of tickets, the open count is said of the latest ten, never as the total", () => {
  const tab = readFileSync(new URL("../src/business/SupportTab.jsx", import.meta.url), "utf8");
  assert.match(tab, /tickets\.length >= SHOWN_TICKETS \? `\$\{open\} of the latest \$\{SHOWN_TICKETS\} are open or in progress\. ` : `\$\{open\} open or in progress\. `/);
});

test("CodeAnt on #816: when the business has more activity than was read, the button says it shows the ones loaded", () => {
  const tab = readFileSync(new URL("../src/business/ActivityTab.jsx", import.meta.url), "utf8");
  // business_detail sends the newest records only; activityCount is the business's total
  assert.match(tab, /const more = total !== null && total > data\.activity\.length;/);
  assert.match(tab, /\{all \? "Show the newest 4" : more \? `Show the \$\{list\.length\} loaded` : `All activity \(\$\{list\.length\}\)`\}/);
});

test("CodeAnt on #816: a long email wraps in the People table instead of pushing the page sideways on a phone", () => {
  const tab = readFileSync(new URL("../src/business/PeopleTab.jsx", import.meta.url), "utf8");
  // TableCell sets whitespace-nowrap; the email line opts out
  assert.match(tab, /<div className="tw:text-sm tw:text-muted-foreground tw:whitespace-normal tw:break-all">\{emailOf\("members", m\.user_id, m\.email\)/);
});

test("CodeAnt on #816: a call that failed to connect is said as such, never as missed", () => {
  // the same contract as callResult (copy/labels.js): failed is Didn't connect, only missed is Missed
  assert.equal(callWhat({ status: "failed", direction: "inbound" }), "Call didn't connect");
  assert.equal(callWhat({ status: "missed", direction: "inbound" }), "Missed call");
  assert.equal(callWhat({ status: "failed", direction: "outbound" }), "Callback didn't connect");
  assert.equal(callWhat({ status: "missed", direction: "outbound" }), "Callback not reached");
});

test("CodeAnt on #816: Terminology shows the saved word, even when only the singular was changed", () => {
  const tab = readFileSync(new URL("../src/business/ConfigurationTab.jsx", import.meta.url), "utf8");
  assert.match(tab, /const used = terms\.overrides\?\.\[plural\] \|\| !terms\.overrides\?\.\[singular\] \? term\(plural\) : term\(singular\);/);
});

test("CodeAnt on #816: a revoked invitation isn't waiting; it is listed with the closed ones", () => {
  const tab = readFileSync(new URL("../src/business/PeopleTab.jsx", import.meta.url), "utf8");
  const g = invitationGroups([{ id: "a", status: "sent" }, { id: "r", status: "revoked" }], Date.parse("2026-12-15T12:00:00Z"));
  assert.deepEqual([g.open.map((i) => i.id), g.revoked.map((i) => i.id)], [["a"], ["r"]]);
  assert.match(tab, /\{ open: waiting, description: inviteWords, accepted, revoked \} = invitationGroups\(/);
  assert.match(tab, /<Details title=\{`Canceled invitations \(\$\{revoked\.length\}\)`\} note="Canceled before they were accepted">/);
});

test("CodeAnt on #816: the mock-ups show Example Pipe Pros the same way in the list and on its page", () => {
  const list = readFileSync(new URL("../src/dev/KitBusinesses.jsx", import.meta.url), "utf8");
  assert.match(list, /\["Example Pipe Pros", "owner@pipepros\.example\.com", "Plumbing", "Nova", "Live", "3 hours ago", "Dec 13, 2026"\]/);
  // the Last call column says when, as lastCallLabel does on the real page, never a count (CodeAnt on #816)
});

test("CodeAnt on #816: with more than 500 bookings, the closing page offers no cancel for a clash list it couldn't show in full", () => {
  const close = readFileSync(new URL("../src/business/LocationClose.jsx", import.meta.url), "utf8");
  // the preview says complete: false past 500; the move then refuses to cancel (TOO_MANY_TO_PREVIEW)
  assert.match(close, /const partial = preview\?\.complete === false;/);
  assert.match(close, /<CheckRow checked=\{cancelClashes && !partial\} onChange=\{setCancelClashes\} disabled=\{busy \|\| partial\}>/);
  assert.match(close, /\{partial && <Muted>More than 500 \{terms\.appointments\} wait here, so not every clash could be shown\. Move the ones that fit first, then come back to cancel the rest\.<\/Muted>\}/);
  assert.match(close, /onClick=\{\(\) => moveItems\(!partial\)\}/);
});

test("CodeAnt on #816: the ticket panel shows what the business first asked, from the same support read as the replies", () => {
  const tab = readFileSync(new URL("../src/business/SupportTab.jsx", import.meta.url), "utf8");
  // tickets_list (support.manage) sends the description; business_detail doesn't, so nothing widens
  assert.match(tab, /const asked = typeof t\.description === "string" && t\.description\.trim\(\) \? t\.description\.trim\(\) : null;/);
  assert.match(tab, /const first = asked && <div className="tw:rounded-\[var\(--zella-radius-control\)\] tw:border tw:bg-card tw:px-3 tw:py-2 tw:text-sm"><p className="tw:m-0 tw:whitespace-pre-wrap tw:break-words">\{asked\}<\/p>/);
});

test("CodeAnt on #816: an empty later page of calls still offers Previous", () => {
  assert.deepEqual(pagerView(0, 25, 25), { text: "Nothing on this page", prev: true, next: false, paged: true });
  assert.equal(pagerView(0, 0, 25), null);
});

test("CodeAnt on #816: a service's length shows from duration_minutes too, and a saved voice no longer offered is said as such", () => {
  const rc = readFileSync(new URL("../src/business/ReceptionistTab.jsx", import.meta.url), "utf8");
  assert.match(rc, /<TableCell>\{s\.duration \|\| \(s\.duration_minutes \? `\$\{s\.duration_minutes\} min` : ""\) \|\| <Missing \/>\}<\/TableCell>/);
  const vp = readFileSync(new URL("../src/settings/VoicePanel.jsx", import.meta.url), "utf8");
  assert.match(vp, /\{chosen \? voiceLabel\(chosen\) : form\.values\.voice \? "The saved voice isn't offered any more\. Choose one to replace it\."\s*: data\.unfit_voice_id && !form\.values\.voice \? `[^`]*\$\{defaultName \? `, \$\{defaultName\}` : ""\}[^`]*` : defaultName/);
});

test("CodeAnt on #816: Details can wait to draw its contents until it is opened (the Billing add ons card reads nothing on a plain visit)", () => {
  const kit = readFileSync(new URL("../src/business/kit.jsx", import.meta.url), "utf8");
  assert.match(kit, /export function Details\(\{ title = "Details", note, children, defaultOpen = false, lazy = false \}\)/);
  assert.match(kit, /const \[seen, setSeen\] = useState\(defaultOpen\);/);
  assert.match(kit, /onToggle=\{\(e\) => \{ if \(e\.currentTarget\.open\) setSeen\(true\); \}\}/);
  assert.match(kit, /\{lazy && !seen \? null : children\}/);
  const billing = readFileSync(new URL("../src/business/BillingTab.jsx", import.meta.url), "utf8");
  assert.match(billing, /<Details title="Details" note=\{detailsNote\} lazy>/);
});

test("CodeAnt on #816: People says 100 or more at business_detail's member limit, and Calls tries its filter again on Refresh", () => {
  const people = readFileSync(new URL("../src/business/PeopleTab.jsx", import.meta.url), "utf8");
  assert.match(people, /members\.length >= SHOWN_MEMBERS \? `\$\{SHOWN_MEMBERS\} or more people` : `\$\{members\.length\} \$\{members\.length === 1 \? "person" : "people"\}`/);
  const calls = readFileSync(new URL("../src/business/CallsTab.jsx", import.meta.url), "utf8");
  // one unsupported answer turns the filter off for that read only; each page reload asks again
  assert.match(calls, /turnOff: \(\) => \{ if \(shownData\.current !== data\) return; setFilterOffFor\(data\); setFilter\(null\); \},/);
  assert.match(calls, /const filterOn = filterOffFor === null \|\| filterOffFor !== data;/);
});

test("CodeAnt on #816: a history answer from before a refresh never lands on the newer history", () => {
  const tab = readFileSync(new URL("../src/business/LocationsTab.jsx", import.meta.url), "utf8");
  // the read remembers the refresh it was asked for; an answer for an older one is dropped
  assert.match(tab, /const mine = \+\+asked\.current, g = gen;/);
  assert.match(tab, /if \(mine === asked\.current\) setState\(\(x\) => \(x\.gen !== g \? x : \{ \.\.\.x, items: before/);
  assert.match(tab, /if \(mine === asked\.current\) setState\(\(x\) => \(x\.gen !== g \? x : \{ \.\.\.x, status: "error"/);
});

test("Latest activity: a list of only system records says so, not that nothing was recorded (CodeAnt on #816)", () => {
  const ov = src("business/OverviewTab.jsx");
  const card = ov.slice(ov.indexOf("function ActivityCard"), ov.indexOf("export default function OverviewTab"));
  assert.match(card, /const all = Array\.isArray\(rows\) \? rows : \[\];/);
  assert.match(card, /all\.length \? "The latest records are all automatic system records\. All activity lists them\." : "No activity recorded yet\."/);
});

test("A section the Settings menu focuses shows a focus ring for keyboard users (CodeAnt on #816, UX-17)", () => {
  const kit = src("business/kit.jsx");
  const section = kit.slice(kit.indexOf("export function Section"), kit.indexOf("export function Missing"));
  assert.match(section, /tw:scroll-mt-4 tw:outline-none tw:focus-visible:ring-\[3px\] tw:focus-visible:ring-ring/);
});

test("Locations: a refresh shows Loading, not the last read as current (CodeAnt on #816, UX-1)", () => {
  const a = src("business/locationsApi.js");
  assert.match(a, /\[id\]: \{ at: tick,/);
  assert.match(a, /Object\.fromEntries\(Object\.entries\(reads\)\.filter\(\(\[, r\]\) => r\.at === tick\)\)/);
});

test("Locations: the resume date of a pause is the location's own day (CodeAnt on #816)", () => {
  const t = src("business/LocationsTab.jsx");
  assert.match(t, /until \$\{zoneDay\(l\.paused_until, l\.time_zone\)\}/);
});

test("Close a location: only active numbers are held (the server holds status active only) (CodeAnt on #816)", () => {
  const c = src("business/LocationClose.jsx");
  assert.match(c, /const held = nums\.filter\(\(x\) => x\?\.status === "active"\);/);
  assert.match(c, /\{held\.length \? held\.map\(\(x\) => \(/);
  assert.match(c, /held\.length > 0 && \["call", `\$\{held\.map/);
});

test("Activity tab: only hidden system records says so and points at the switch (CodeAnt on #816)", () => {
  const t = src("business/ActivityTab.jsx");
  assert.match(t, /: <EmptyBlock icon="history" title="Only system records so far">Include system records above to see them\.<\/EmptyBlock>\)/);
});

test("Needs attention: when a read failed, the heading never says the items are all there (CodeAnt on #816)", () => {
  const t = src("business/BillingTab.jsx");
  assert.match(t, /description=\{loading \? "Loading…" : anyError \? `\$\{a\.count\} found, and some of it didn't load` : `\$\{a\.count\} \$\{a\.count === 1 \? "item" : "items"\}`\}/);
});

test("AI receptionist: the note says languages and voice are saved here, the rest in setup (CodeAnt on #816)", () => {
  const t = src("business/ReceptionistTab.jsx");
  // a live business changes every section here (liveEdit.test.mjs); before live the rest is changed in setup
  assert.match(t, /note=\{liveEdits \? "Every section is changed here\. Changes reach the next call\." : "Languages, voice and the AI model are saved here; the rest is changed in setup\. Changes reach the next call\."\}/);
});

test("Support tab: a picked ticket that a refresh drops is let go, so it never reopens on its own later (CodeAnt on #816)", () => {
  const t = src("business/SupportTab.jsx");
  assert.match(t, /const ticket = tickets\.find\(\(t\) => t\.id === picked\) \?\? null;\n  if \(picked !== null && !ticket\) setPicked\(null\);/);
});

test("Phone tab: Assign a number only for a business the server would assign to, never canceled or suspended (CodeAnt on #816)", () => {
  const t = src("business/PhoneTab.jsx");
  assert.match(t, /const canAssign = Boolean\(can\?\.\("telephony\.manage"\)\) && !b\?\.cancelled_at && !b\?\.suspended_at;/);
});

test("AI receptionist: Details reads languages and voice only once opened (CodeAnt on #816)", () => {
  const t = src("business/ReceptionistTab.jsx");
  assert.match(t, /<Details title="Details" note="Call routing, what callers get, languages, voice and the AI model" lazy>/);
});

test("Locations: a field the server didn't send reads Not available, never Not set or endless loading (CodeAnt on #816)", () => {
  const t = src("business/LocationsTab.jsx");
  assert.match(t, /if \(!row\) return <span className="tw:text-muted-foreground">Not available<\/span>;/);
  assert.match(t, /<P quiet>\{cardBad \? "Staff couldn't load\." : card \? "Staff isn't available\." : "Loading staff"\}<\/P>/);
});

test("Locations: the Waiting total is Not available when any location's count wasn't sent, never a short sum (CodeAnt on #816, UX-1)", () => {
  const t = src("business/LocationsTab.jsx");
  assert.match(t, /const waitsKnown = Object\.values\(cardsById\)\.every\(\(c\) => waitingView\(c\.waiting\)\);/);
  assert.match(t, /: cardFailed \|\| !waitsKnown \? <StatCard label="Waiting" value="Not available" note=\{cardFailed \? "Couldn't load" : "Not sent for every location"\} \/>/);
});

test("A suspended business that isn't set up offers no setup button on any tab, as the page says (CodeAnt on #816)", () => {
  const people = src("business/PeopleTab.jsx"), phone = src("business/PhoneTab.jsx"), rc = src("business/ReceptionistTab.jsx"), auto = src("business/AutomationsTab.jsx");
  assert.match(people, /const addOwner = !invitation && canManage && !isCancelled && !b\?\.suspended_at\n/);
  assert.match(phone, /: canManage && !isCancelled && !b\?\.suspended_at && c\.key !== "voice" \?/);
  assert.match(phone, /action=\{canManage && !isCancelled && !b\?\.suspended_at && !setupDone && /);
  assert.match(rc, /action=\{canManage && !isCancelled && !b\?\.suspended_at && !setupDone && /);
  assert.match(auto, /if \(!row\) return canManage && !isCancelled && \(setupDone \|\| !b\?\.suspended_at\) \?/);
});

test("Close a location: What happens names held numbers only when there are some (CodeAnt on #816)", () => {
  const c = src("business/LocationClose.jsx");
  assert.match(c, /held\.length > 0 && \["call", held\.length === 1 \? "Number held 30 days" : `\$\{held\.length\} numbers held 30 days`\]/);
  assert.doesNotMatch(c, /\["call", "Number held 30 days"\], \["receipt_long"/);
});

test("Location history: Try again after an older page fails reads that page again, keeping the loaded ones (CodeAnt on #816)", () => {
  const t = src("business/LocationsTab.jsx");
  assert.match(t, /\{ \.\.\.x, status: "error", error: readErrorWords\(e\.code\), retry: before \}/);
  assert.match(t, /onClick=\{\(\) => load\(state\.retry \?\? null\)\}>Try again<\/Button>/);
});

test("People: the heading never counts suspended members as having access (CodeAnt on #816)", () => {
  const p = src("business/PeopleTab.jsx");
  assert.match(p, /const suspendedN = members\.filter\(\(m\) => m\.status === "suspended"\)\.length;/);
  assert.match(p, /\$\{suspendedN \? `in this business's workspace, \$\{suspendedText\}` : "with access to this business's workspace"\}\./);
});

test("Voice: a saved voice that no longer fits the languages is said, with the default calls use now (CodeAnt on #816)", () => {
  const v = src("settings/VoicePanel.jsx");
  assert.match(v, /: data\.unfit_voice_id && !form\.values\.voice \? `The saved voice doesn't speak this business's languages, so calls use Zella Voice's default\$\{defaultName \? `, \$\{defaultName\}` : ""\}\. Choose one to replace it\.`/);
});

test("Close a location, step 2: the sentence counts every waiting booking, not the 500 listed (CodeAnt on #816)", () => {
  const c = src("business/LocationClose.jsx");
  assert.match(c, /<p className="tw:m-0 tw:text-sm">\{tiles\.future\} future \{terms\.appointments\} at \{word\}\./);
});

test("Latest activity: the system records note speaks of the latest records only (CodeAnt on #816)", () => {
  const ov = src("business/OverviewTab.jsx");
  assert.match(ov, /all\.length \? "The latest records are all automatic system records\. All activity lists them\." : "No activity recorded yet\."/);
});

test("Billing and Overview: no setup shortcut for a suspended business that isn't set up (CodeAnt on #816)", () => {
  const bill = src("business/BillingTab.jsx"), ov = src("business/OverviewTab.jsx");
  // Billing has no setup shortcut at all since 20 Dec 2026 (D-290), so none for a suspended business either
  assert.doesNotMatch(bill, /choosePlan|onOpenSetup/);
  assert.match(ov, /\?\? \(canManage && !isCancelled && !b\?\.suspended_at && !isSetupDone\(b\.onboarding_status\)\n/);
});

test("Billing: a page refresh reads the add ons quote again, so a save never starts from an old quantity (CodeAnt on #816)", () => {
  const bill = src("business/BillingTab.jsx"), addons = src("admin/BusinessAddons.jsx");
  assert.match(bill, /<BusinessAddons businessId=\{businessId\} refresh=\{refresh\} canManage=\{manager\}/);
  assert.match(addons, /export default function BusinessAddons\(\{ businessId, canManage, canTelephony = false, refresh = null \}\)/);
  assert.match(addons, /\}, \[businessId, refresh\]\);\n  useEffect\(\(\) => \{ Promise\.resolve\(\)\.then\(load\); \}, \[load\]\);/);
});

test("Close a location: with more than 500 waiting, the fit count says or more and the button moves all that fit (CodeAnt on #816)", () => {
  const c = src("business/LocationClose.jsx");
  assert.match(c, /const fitsText = partial \? `\$\{tiles\.fits\} or more` : String\(tiles\.fits\);/);
  // the clash count is a lower bound too: the title and the What happens line say "or more" (CodeAnt on #816)
  assert.match(c, /const clashText = partial \? `\$\{clashes\.length\} or more` : String\(clashes\.length\);/);
  assert.match(c, /title=\{`\$\{clashText\} that clash`\}/);
  assert.match(c, /\$\{clashes\.length \? `, \$\{clashText\} \$\{cancelClashes \? "canceled" : "clash"\}` : ""\}/);
  assert.match(c, /<Box title=\{`\$\{fitsText\} that fit at \$\{toName\}`\}>/);
  assert.match(c, /: partial \? `Move all that fit to \$\{toName\}` : `Move \$\{tiles\.fits\} to \$\{toName\}`/);
  assert.match(c, /\["swap_horiz", `\$\{fitsText\} \$\{terms\.appointments\} move to/);
});

test("Call detail: a missed or failed call is never said to be answered, whatever ai_handled says (CodeAnt on #816)", () => {
  const base = { id: "c2", direction: "inbound", duration_seconds: 0, started_at: "2026-12-13T15:00:00Z", created_at: "2026-12-13T15:00:00Z" };
  for (const status of ["missed", "failed", "ringing"]) {
    for (const ai of [true, false, null]) {
      assert.equal(callDetailView({ call: { ...base, status, ai_handled: ai } }).answeredBy, "Not answered", `${status} ${ai}`);
    }
  }
  assert.equal(callDetailView({ call: { ...base, status: "completed", ai_handled: false, answered: true } }).answeredBy, "A person");
  assert.equal(callDetailView({ call: { ...base, status: "completed", ai_handled: true, answered: true } }).answeredBy, "The AI receptionist");
  // only the server's answered flag says answered (D-286): when it says no, the call is Not answered; a completed call
  // without it is Ended, so who answered is Not recorded (CodeAnt on #816, head 0328786)
  assert.equal(callDetailView({ call: { ...base, status: "completed", ai_handled: true } }).answeredBy, "Not recorded");
  assert.equal(callDetailView({ call: { ...base, status: "completed", ai_handled: true, answered: false } }).answeredBy, "Not answered");
});

test("Locations: a location shows its active number, not an older paused one (CodeAnt on #816)", () => {
  const t = src("business/LocationsTab.jsx");
  assert.match(t, /const shownNumber = \(l\) => l\.numbers\?\.find\(\(n\) => n\?\.status === "active"\) \?\? l\.numbers\?\.\[0\];/);
  assert.equal((t.match(/const num = shownNumber\(l\);/g) ?? []).length, 2);
  assert.doesNotMatch(t, /const num = l\.numbers\?\.\[0\];/);
});

test("Billing: the timeline reads again on the page's Refresh too, like the rest of Billing (CodeAnt on #816)", () => {
  const t = src("business/BillingTab.jsx");
  assert.match(t, /<Timeline businessId=\{businessId\} zone=\{zone\} narrow=\{narrow\} refresh=\{timelineRefresh\} page=\{refresh\} \/>/);
  assert.match(t, /function Timeline\(\{ businessId, zone, narrow, refresh = 0, page = null \}\)/);
  assert.match(t, /p_offset: 0 \}\), \[businessId, limit, refresh, page\]\);/);
});

test("Record types: a failed reload after loading turns editing off and says so, never stale settings that can be saved (CodeAnt on #816)", () => {
  const c = src("BusinessAdminControls.jsx");
  const card = c.slice(c.indexOf("const [draft, setDraft] = useState({});"));
  assert.match(card, /const \[stale, setStale\] = useState\(false\);/);
  assert.match(card, /setData\(d\);\n\s+setStale\(false\);/);
  assert.match(card, /\} catch \(err\) \{\n\s+setError\(friendlyError\(err\)\);\n\s+setStale\(true\);/);
  assert.match(card, /\{stale && <p role="alert" className="tw:m-0 tw:mb-3 tw:text-sm tw:text-\[var\(--zella-danger\)\]">The latest record types didn't load, so changes are off until they do\. <Button type="button" variant="outline" size="sm" onClick=\{load\} disabled=\{loading\}>Try again<\/Button><\/p>\}/);
  assert.match(card, /disabled=\{!canEdit \|\| saving \|\| stale\} onChange=/);
  assert.match(card, /<SaveBar dirty=\{dirty && !stale\} saving=\{saving\} label="Save record types"/);
  assert.match(card, /async function save\(\) \{\n\s+if \(stale\) return;/);
});

test("main's #837 cards kept in the kit layout: the AI model in the receptionist's Details, the number order on Phone and integrations", () => {
  const r = src("business/ReceptionistTab.jsx");
  assert.match(r, /<div id="bd-rc-model" className="zs ao-embed tw:min-w-0"><ModelCard businessId=\{businessId\} \/><\/div>/);
  const p = src("business/PhoneTab.jsx");
  assert.match(p, /<Section title="Zella Voice number" description="Asked for here; a second Zella Voice owner approves every purchase\.">/);
  assert.match(p, /<NumberOrderPanel businessId=\{businessId\} areaCode=\{phone\?\.area_code \?\? ""\}\s+numbers=\{data\.numbers\?\.available && Array\.isArray\(data\.numbers\.rows\) \? data\.numbers\.rows : undefined\}/);
});

// CodeAnt on #816 (PhoneTab.jsx:94): the fallback number shows exactly once. In the phone card when the connection
// checks loaded; otherwise on its own line, whether or not the numbers loaded.
test("the fallback number shows on its own line exactly when the connection cards don't", () => {
  const p = src("business/PhoneTab.jsx");
  assert.match(p, /export const connectionCardsShown = \(connections\) => Boolean\(connections\?\.available && connections\.state\);/);
  assert.match(p, /if \(!connectionCardsShown\(connections\)\) \{/);
  assert.match(p, /\{esc && !connectionCardsShown\(data\.connections\) && <p /);
  assert.doesNotMatch(p, /esc && !data\.numbers &&/);
});

// CodeAnt on #816: three counts and offers that claimed more than the page knows
test("Activity, People and the call panel say only what the loaded rows show (CodeAnt on #816)", () => {
  const act = src("business/ActivityTab.jsx");
  // the newest rows are all system records but older activity exists: never "only system records so far"
  assert.match(act, /hidden > 0 \? \(more \? <EmptyBlock icon="history" title="No admin changes in the newest records">/);
  const people = src("business/PeopleTab.jsx");
  // members is capped at SHOWN_MEMBERS: the suspended count is then a lower bound
  assert.match(people, /const suspendedText = members\.length >= SHOWN_MEMBERS \? `\$\{suspendedN\} or more suspended` : `\$\{suspendedN\} suspended`;/);
  assert.match(people, /in this business's workspace, \$\{suspendedText\}/);
  // a transcript doesn't mean a summary: the button and its note don't promise one
  const calls = src("business/CallsTab.jsx");
  assert.doesNotMatch(calls, />Open summary</);
  assert.match(calls, />Open the call's notes</);
  assert.match(calls, /Opening the call's notes \(its summary, if one was recorded\) is recorded in the audit log under your name\./);
});

// CodeAnt on #816: invitations with no members yet still offer Show contact details (their emails are masked too)
test("People: Show contact details is offered when there are only invitations", () => {
  const people = src("business/PeopleTab.jsx");
  assert.doesNotMatch(people, /data\.contactsMasked && members\.length > 0 && \(revealed/);
  assert.match(people, /data\.contactsMasked && \(members\.length > 0 \|\| invitations\.length > 0\) && \(revealed/);
});

// CodeAnt on #816: a partial preview whose first 500 all fit still says the rest weren't checked and may block closing
test("Close a location: a partial preview with no clash shown still says the rest weren't checked", () => {
  const c = src("business/LocationClose.jsx");
  assert.match(c, /\{partial && clashes\.length === 0 && <Muted>Only the first 500 of the \{terms\.appointments\} waiting here were checked\. Any of the rest that clash stay at \{word\}, and closing is refused until they're moved or canceled\. Move these first, then come back\.<\/Muted>\}/);
});

// CodeAnt on #816: a filtered read from before a Refresh that comes back unsupported never clears the refreshed page's filter
test("Calls: a stale unsupported answer from before a Refresh doesn't turn the filter off", () => {
  const tab = src("business/CallsTab.jsx");
  assert.match(tab, /const shownData = useRef\(data\);\s*shownData\.current = data;/);
  assert.match(tab, /turnOff: \(\) => \{ if \(shownData\.current !== data\) return; setFilterOffFor\(data\); setFilter\(null\); \},/);
});

// ---------------------------------------------------------------- CodeAnt on #816, head 0328786
test("CodeAnt on #816: a completed call whose answered flag wasn't sent says Not recorded for who answered, matching its Ended status", () => {
  const base = { id: "c3", direction: "inbound", duration_seconds: 90, started_at: "2026-12-13T15:00:00Z", created_at: "2026-12-13T15:00:00Z" };
  const v = callDetailView({ call: { ...base, status: "completed", ai_handled: true } });
  assert.equal(v.status.word, "Ended");
  assert.equal(v.answeredBy, "Not recorded");
  assert.equal(callDetailView({ call: { ...base, status: "completed", ai_handled: true, answered: null } }).answeredBy, "Not recorded");
  // the server said no: Not answered, as the status says
  assert.equal(callDetailView({ call: { ...base, status: "completed", ai_handled: true, answered: false } }).answeredBy, "Not answered");
  // a missed or failed call without the flag is still never answered
  assert.equal(callDetailView({ call: { ...base, status: "missed" } }).answeredBy, "Not answered");
});

test("CodeAnt on #816: the phone card shows the business's own number (no location, or Main), never another location's", () => {
  const state = { phone: true, phone_numbers: 2, vapi_linked: false, calendar: false, leads: false, lead_sources: [] };
  const phone = (nums) => connectionCards({ available: true, state }, { numbers: nums }).find((c) => c.key === "phone").text;
  // newest first: a location's active number is newer than the business's own
  assert.equal(phone([{ e164: "+15555550199", label: "Uptown", status: "active", main: false }, { e164: "+15555550142", status: "active", main: true }]),
    "(555) 555 0142");
  // only a location's numbers: the business has none of its own to show
  assert.equal(phone([{ e164: "+15555550199", status: "active", main: false }]), "2 active");
  // an older server without the main flag: every number counts, as before
  assert.equal(phone([{ e164: "+15555550142", status: "active" }]), "(555) 555 0142");
});

test("CodeAnt on #816: the header shows the business's own number, never another location's", () => {
  const data = { business: { id: "b1", is_active: true, onboarding_status: "active" }, numbers: { available: true, rows: [
    { e164: "+15555550199", status: "active", main: false }, { e164: "+15555550142", status: "paused", main: true }] } };
  const h = headerView(data, { canManage: true });
  const ph = h.meta.find((m) => m.key === "phone");
  assert.equal(ph.text, "(555) 555 0142, paused");
});

test("CodeAnt on #816: failed and expired invitations are not counted as waiting", () => {
  const now = Date.parse("2026-12-15T12:00:00Z");
  const g = invitationGroups([
    { id: "1", status: "sent", expires_at: "2026-12-20T00:00:00Z" },
    { id: "2", status: "pending" },
    { id: "3", status: "failed" },
    { id: "4", status: "expired" },
    { id: "5", status: "sent", expires_at: "2026-12-10T00:00:00Z" },
    { id: "6", status: "accepted" },
    { id: "7", status: "revoked" },
  ], now);
  assert.deepEqual(g.open.map((i) => i.id), ["1", "2", "3", "4", "5"]);
  assert.equal(g.waiting, 2);
  assert.equal(g.stuck, 3);
  assert.deepEqual([g.accepted.length, g.revoked.length], [1, 1]);
  assert.equal(g.description, "2 waiting, 3 failed or expired.");
  assert.equal(invitationGroups([{ id: "3", status: "failed" }], now).description, "None waiting, 1 failed or expired.");
  assert.equal(invitationGroups([{ id: "6", status: "accepted" }], now).description, "None waiting.");
  assert.equal(invitationGroups([], now).description, "No invitations sent yet.");
  assert.equal(invitationGroups([{ id: "1", status: "sent" }], now).description, "1 waiting.");
});

test("CodeAnt on #816: People never says the owner was invited when the owner's invitation failed or expired", () => {
  const now = Date.parse("2026-12-15T12:00:00Z");
  assert.equal(ownerInviteState(null, now), "none");
  assert.equal(ownerInviteState({ status: "sent", expires_at: "2026-12-20T00:00:00Z" }, now), "waiting");
  assert.equal(ownerInviteState({ status: "failed" }, now), "failed");
  assert.equal(ownerInviteState({ status: "expired" }, now), "expired");
  assert.equal(ownerInviteState({ status: "sent", expires_at: "2026-12-10T00:00:00Z" }, now), "expired");
  const t = code("business/PeopleTab.jsx");
  assert.match(t, /ownerInviteState\(invitation, Date\.now\(\)\)/);
  assert.match(t, /The owner's invitation didn't go through/);
  assert.match(t, /The owner's invitation expired/);
  assert.match(t, /invitationGroups\(data\.invitations \?\? \[\], Date\.now\(\)\)/);
  assert.match(t, /aria-label="Open invitations"/);
});

test("CodeAnt on #816: the add ons reason goes with the draft when a refreshed quote clears it", () => {
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /setQuote\(q\);\s*\/\/[^\n]*\n\s*setWant\(\{\}\); setKeep\(\[\]\); setReason\(""\); setNumbers\(\[\]\); key\.current = null;/);
});

test("CodeAnt on #816: the two reason fields on the add ons card have their own labels", () => {
  const c = src("admin/BusinessAddons.jsx");
  assert.match(c, /<label htmlFor="po-bao-replace-reason"[^>]*>[^<]*<span[^>]*>Why the business wants a replacement number<\/span>/);
  assert.match(c, /id="po-bao-replace-reason"/);
  assert.match(c, /<label htmlFor="po-bao-confirm-reason"[^>]*>[^<]*<span[^>]*>What the business asked for<\/span>/);
  assert.match(c, /id="po-bao-confirm-reason"/);
});

test("CodeAnt on #816: a language save reloads the voice list without remounting it, so an unsaved voice choice stays", () => {
  const tab = src("business/ReceptionistTab.jsx");
  assert.doesNotMatch(tab, /<VoicePanel key=/);
  assert.match(tab, /<VoicePanel reload=\{languagesSaved\} businessId=\{businessId\} \/>/);
  const v = src("settings/VoicePanel.jsx");
  assert.match(v, /export function VoicePanel\(\{ businessId, reload = 0 \}\)/);
  // the list is read again in place (useAsync keeps the data while loading, so the editor stays mounted)
  assert.match(v, /useEffect\(\(\) => \{ if \(asked\.current !== reload\) \{ asked\.current = reload; refetch\(\); \} \}, \[reload, refetch\]\);/);
  assert.doesNotMatch(v, /<Editor key=/);
  // a saved voice the server changed (a language save can clear an unfit one) becomes the baseline; a choice not yet
  // saved stays, still unsaved, so the leave warning still guards it (UX-5)
  assert.match(v, /form\.rebase\(\{ voice: savedVoice \}\);\s*if \(typed !== savedVoice\) form\.setValues\(\{ voice: typed \}\);/);
});

test("CodeAnt on #816: Close a location clears the shared reason once Make it main or a team save succeeds", () => {
  const c = src("business/LocationClose.jsx");
  assert.match(c, /async function act\(fn, text, after\) \{/);
  assert.match(c, /const r = await fn\(\); after\?\.\(\);/);
  assert.match(c, /api\.makeMain\(newMain, reason\.trim\(\)\), `[^`]*is now the main location\.`, \(\) => setReason\(""\)\)/);
  assert.match(c, /saved\+\+; \}\s*setReason\(""\); setSaid\("Their locations are changed\."\);/);
});

// CodeAnt on #816 (4906486826): the Activity summary never shows contact details. The owner's rule: no customer phone
// numbers on the admin dashboard. A contact field says only that it changed, and a value that looks like a phone number
// or an email is never printed, whatever its field
test("activity lines never print a phone number or an email", () => {
  const lines = activityLines({ phone: "+15125550100", email: "a@b.test", name: "Old" },
    { phone: "+15125550199", email: "c@d.test", name: "New" });
  const text = lines.join(" | ");
  assert.doesNotMatch(text, /555|@/);
  assert.ok(lines.includes("Phone: changed"), text);
  assert.ok(lines.includes("Email: changed"), text);
  assert.ok(lines.includes("Name: Old → New"), text);
  const other = activityLines(null, { note: "call me on (512) 555-0100", forward_to: "+1 512 555 0100" }).join(" | ");
  assert.doesNotMatch(other, /555/);
});
test("activity lines still show dates and plain numbers: only phone-like values are hidden", () => {
  const lines = activityLines({ starts_on: "2026-12-01", seats: "12" }, { starts_on: "2026-12-16T09:00:00Z", seats: "15" });
  assert.ok(lines.some((l) => l.startsWith("Starts on:") && l.includes("2026-12-16")), lines.join(" | "));
  assert.ok(lines.includes("Seats: 12 → 15"), lines.join(" | "));
});

// CodeAnt on #816 (4906374085): opening a ticket reads that ticket only (tickets_list with ticketId), never up to 500
test("the ticket panel reads its own ticket only", () => {
  const tab = src("business/SupportTab.jsx");
  assert.match(tab, /callOwnerFunction\("tickets_list", \{ businessId, ticketId \}\)/);
  assert.match(tab, /\[businessId, ticketId\]\)/);
});
