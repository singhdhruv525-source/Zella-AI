// The business page's "How it's running" card and its "Plan and usage" card (src/business/health.js), built only from
// what business_detail (detail.ts detailExtras) already sends. A fact that wasn't sent or couldn't be read says
// "Not available", never a reassuring guess (UX-1); every row has words, never colour alone (UX-14).
import test from "node:test";
import assert from "node:assert/strict";
import { HEALTH_TONES, healthRows, planUsageView } from "../src/business/health.js";

const row = (data, key) => healthRows(data).find((r) => r.key === key);
const NOT = "Not available";

test("every row: a title, a word and a known tone; nothing sent gives Not available for every row", () => {
  const rows = healthRows({});
  assert.deepEqual(rows.map((r) => r.key), ["receptionist", "answering", "unserved", "transfers", "numbers", "integrations", "test_call"]);
  for (const r of rows) {
    assert.equal(r.tone, "unknown", r.key);
    assert.equal(r.text, NOT, r.key);
    assert.ok(r.title, r.key);
  }
  for (const r of healthRows(null)) assert.equal(r.text, NOT);
  // each tone has an icon and a word for screen readers (UX-14)
  for (const t of ["ok", "warning", "danger", "neutral", "unknown"]) {
    assert.ok(HEALTH_TONES[t].icon, t);
    assert.ok(HEALTH_TONES[t].word, t);
  }
});

test("AI receptionist: On, Not set up or its own status word", () => {
  assert.deepEqual([row({ receptionist: { status: "active" } }, "receptionist").tone, row({ receptionist: { status: "active" } }, "receptionist").text], ["ok", "On"]);
  assert.deepEqual([row({ receptionist: { status: "missing" } }, "receptionist").tone, row({ receptionist: { status: "missing" } }, "receptionist").text], ["danger", "Not set up"]);
  assert.deepEqual([row({ receptionist: { status: "paused" } }, "receptionist").tone, row({ receptionist: { status: "paused" } }, "receptionist").text], ["warning", "Paused"]);
  assert.equal(row({ receptionist: {} }, "receptionist").text, NOT);
});

test("answering: from the connection state (a call served in the last 7 days); unreadable is Not available", () => {
  const at = "2026-12-10T15:00:00Z";
  const yes = row({ connections: { available: true, state: { answering: true, last_served_at: at } } }, "answering");
  assert.equal(yes.tone, "ok");
  assert.match(yes.text, /^Yes, last call /);
  const quiet = row({ connections: { available: true, state: { answering: false, last_served_at: at } } }, "answering");
  assert.equal(quiet.tone, "warning");
  assert.match(quiet.text, /^No call in the last 7 days\. Last call /);
  assert.deepEqual(row({ connections: { available: true, state: { answering: false, last_served_at: null } } }, "answering"),
    { key: "answering", title: "Answering calls", tone: "warning", text: "No call answered yet" });
  for (const c of [undefined, { available: false }, { available: true, state: null }]) assert.equal(row({ connections: c }, "answering").text, NOT);
});

test("calls that couldn't be served: the database's counts for the window, or Not available", () => {
  const d = (counts, extra = {}) => ({ deliveries: { available: true, lastDays: 7, counts, ...extra } });
  const none = row(d({ not_ready: 0, unknown_number: 0 }), "unserved");
  assert.deepEqual([none.title, none.tone, none.text], ["Calls that couldn't be served, last 7 days", "ok", "None"]);
  const some = row(d({ not_ready: 2, unknown_number: 1 }), "unserved");
  assert.deepEqual([some.tone, some.text], ["danger", "3 calls: 2 not ready, 1 to a number not linked"]);
  assert.equal(row(d({ not_ready: 1, unknown_number: 0 }), "unserved").text, "1 call: 1 not ready");
  assert.equal(row(d(null), "unserved").text, NOT, "counts the server couldn't read");
  assert.equal(row({ deliveries: { available: false } }, "unserved").text, NOT);
  assert.equal(row(d({ not_ready: "x", unknown_number: 0 }), "unserved").text, NOT, "a count that isn't a number");
});

test("transfers: on with a number, on without one, off, or Not available; the number itself is never shown", () => {
  const r = (routing) => row({ routing }, "transfers");
  assert.deepEqual([r({ transfer_enabled: true, transfer_number: "+15555550100", transfer_open_hours_only: true }).tone, r({ transfer_enabled: true, transfer_number: "+15555550100", transfer_open_hours_only: true }).text],
    ["ok", "On, during opening hours"]);
  assert.equal(r({ transfer_enabled: true, transfer_number: "+15555550100", transfer_open_hours_only: false }).text, "On, at any time");
  assert.deepEqual([r({ transfer_enabled: true, transfer_number: null }).tone, r({ transfer_enabled: true, transfer_number: null }).text], ["warning", "On, but no transfer number is saved"]);
  assert.deepEqual([r({ transfer_enabled: false }).tone, r({ transfer_enabled: false }).text], ["warning", "Off. Callers can't be put through to a person"]);
  assert.equal(r(null).text, NOT);
  assert.equal(r({}).text, NOT, "no transfer_enabled flag");
  for (const x of healthRows({ routing: { transfer_enabled: true, transfer_number: "+15555550100" } })) assert.doesNotMatch(x.text, /555/);
});

test("phone numbers: none, all active, some not active, or Not available", () => {
  const r = (numbers) => row({ numbers }, "numbers");
  assert.deepEqual([r({ available: true, rows: [] }).tone, r({ available: true, rows: [] }).text], ["danger", "No number assigned"]);
  assert.deepEqual([r({ available: true, rows: [{ status: "active" }] }).tone, r({ available: true, rows: [{ status: "active" }] }).text], ["ok", "1 active"]);
  assert.deepEqual([r({ available: true, rows: [{ status: "active" }, { status: "pending" }] }).tone, r({ available: true, rows: [{ status: "active" }, { status: "pending" }] }).text],
    ["warning", "1 of 2 active"]);
  assert.equal(r({ available: false }).text, NOT);
  assert.equal(r(undefined).text, NOT);
});

test("integrations: none connected, connected, needing attention, or Not available", () => {
  const r = (integrations) => row({ integrations }, "integrations");
  assert.deepEqual([r([]).tone, r([]).text], ["neutral", "None connected"]);
  assert.deepEqual([r([{ status: "active" }, { status: "active" }]).tone, r([{ status: "active" }, { status: "active" }]).text], ["ok", "2 connected"]);
  const bad = r([{ status: "active" }, { status: "error", error_message: "raw provider text" }, { status: "disconnected" }]);
  assert.deepEqual([bad.tone, bad.text], ["danger", "2 of 3 need attention"]);
  assert.doesNotMatch(bad.text, /raw provider text/, "provider text stays off screen (SEC-14)");
  assert.equal(r(undefined).text, NOT);
});

test("last test call: passed or failed with its date; none only when the checklist says so; otherwise Not available", () => {
  const at = "2026-12-02T15:00:00Z";
  const passed = row({ activation: { available: true, lastTest: { ok: true, created_at: at } } }, "test_call");
  assert.equal(passed.tone, "ok");
  assert.match(passed.text, /^Passed /);
  const failed = row({ activation: { available: true, lastTest: { ok: false, created_at: at } } }, "test_call");
  assert.equal(failed.tone, "danger");
  assert.match(failed.text, /^Failed /);
  // the server sends null for "no test" and for "couldn't read"; only the checklist's own open check says none passed
  const none = row({ activation: { available: true, lastTest: null, report: { checks: [{ key: "test_call", ok: false }] } } }, "test_call");
  // the check is about the latest test only (CodeAnt on #804): never "none has passed", which an earlier pass would contradict
  assert.deepEqual([none.tone, none.text], ["warning", "The go live test call check isn't done"]);
  assert.equal(row({ activation: { available: true, lastTest: null, report: { checks: [{ key: "test_call", ok: true }] } } }, "test_call").text, NOT);
  assert.equal(row({ activation: { available: true, lastTest: null, report: { checks: [] } } }, "test_call").text, NOT);
  assert.equal(row({ activation: { available: false, notAllowed: true, lastTest: null } }, "test_call").text, NOT);
});

test("plan: Not available, no plan, or the plan in words; the price only when the server shows prices", () => {
  assert.deepEqual(planUsageView({}).plan, { state: "unknown", title: NOT, detail: "" });
  assert.equal(planUsageView({ plan: { available: false } }).plan.state, "unknown");
  assert.deepEqual(planUsageView({ plan: { available: true, plan: null } }).plan, { state: "none", title: "No plan saved yet", detail: "A billing admin saves one in Plan and pricing." });
  const p = { tier: "growth", billing_interval: "monthly", version: 3, price_cents: 9900 };
  assert.deepEqual(planUsageView({ plan: { available: true, plan: p, pricesShown: true } }).plan, { state: "ready", title: "Growth plan, monthly", detail: "Version 3, $99.00" });
  const hidden = planUsageView({ plan: { available: true, plan: { tier: "growth", billing_interval: "monthly", version: 3 }, pricesShown: false } }).plan;
  assert.equal(hidden.detail, "Version 3");
  // a price the server left in while saying prices are hidden is still not shown
  assert.equal(planUsageView({ plan: { available: true, plan: p, pricesShown: false } }).plan.detail, "Version 3");
});

test("usage: Not available, no period, no balances, or each allowance used of granted", () => {
  assert.equal(planUsageView({}).usage.state, "unknown");
  assert.equal(planUsageView({ usage: { available: false } }).usage.state, "unknown");
  assert.deepEqual(planUsageView({ usage: { available: true, period: null, totals: {} } }).usage, { state: "none", period: "", text: "No current billing period", rows: [] });
  const empty = planUsageView({ usage: { available: true, period: { from: "2026-12-01T00:00:00Z", to: "2026-12-31T00:00:00Z" }, totals: {} } }).usage;
  assert.equal(empty.state, "none");
  assert.equal(empty.text, "No balances yet");
  const u = planUsageView({ usage: { available: true, period: { from: "2026-12-01T00:00:00Z", to: "2026-12-31T00:00:00Z", trial: true },
    totals: { ai_minutes: { used: 312, granted: 1000, remaining: 688 }, texts: { used: 600, granted: 500, remaining: 0 }, emails: { used: 0, granted: 0, remaining: 0 } } } }).usage;
  assert.equal(u.state, "ready");
  assert.match(u.period, / to .*\(trial\)$/);
  assert.deepEqual(u.rows.map((r) => [r.key, r.label, r.text, r.percent]), [
    ["ai_minutes", "AI minutes", "312 of 1,000", 31],
    ["texts", "Texts", "600 of 500", 100],
    ["emails", "Emails", "0 of 0", null],
  ]);
});

test("CodeAnt on #804: only an active integration counts as connected; any other state is said as turned off", () => {
  const r = (integrations) => row({ integrations }, "integrations");
  const mixed = r([{ status: "active" }, { status: "inactive" }]);
  assert.deepEqual([mixed.tone, mixed.text], ["ok", "1 connected, 1 turned off"]);
  const off = r([{ status: "inactive" }, { status: "paused" }]);
  assert.deepEqual([off.tone, off.text], ["neutral", "2 turned off"]);
  // a broken one still leads
  assert.deepEqual(r([{ status: "inactive" }, { status: "error" }]).text, "1 of 2 need attention");
});

test("CodeAnt on #804: transfers during opening hours with no hours saved is a warning, never On", () => {
  const r = (routing) => row({ routing }, "transfers");
  const base = { transfer_enabled: true, transfer_number: "+15555550100" };
  assert.deepEqual([r({ ...base, has_hours: false }).tone, r({ ...base, has_hours: false }).text], ["warning", "On during opening hours, but no opening hours are saved"]);
  assert.equal(r({ ...base, has_hours: true }).text, "On, during opening hours");
  // at any time needs no hours
  assert.deepEqual([r({ ...base, transfer_open_hours_only: false, has_hours: false }).tone, r({ ...base, transfer_open_hours_only: false, has_hours: false }).text], ["ok", "On, at any time"]);
  // hours that couldn't be read (#810 sends null) are unknown, never On during opening hours (CodeAnt on #812)
  assert.equal(r({ ...base, has_hours: null }).tone, "unknown");
  // an older server without the field keeps the earlier answer
  assert.equal(r(base).text, "On, during opening hours");
});

test("CodeAnt on #804: 20 numbers is the most business_detail sends, so a full list says it is the newest 20", () => {
  const rows = [...Array(20)].map((_, i) => ({ id: `n${i}`, status: "active" }));
  assert.equal(row({ numbers: { available: true, rows } }, "numbers").text, "20 active of the newest 20");
  assert.equal(row({ numbers: { available: true, rows: rows.slice(0, 3) } }, "numbers").text, "3 active");
});

// CodeAnt on #832: business_detail appends older active numbers to the newest 20 (marked older since #837), so more
// than 20 rows are never all "the newest 20"
test("the newest 20 numbers plus older active ones are said as that", () => {
  const rows = [...[...Array(20)].map((_, i) => ({ id: `p${i}`, status: "paused" })), ...[...Array(3)].map((_, i) => ({ id: `a${i}`, status: "active", older: true }))];
  assert.equal(row({ numbers: { available: true, rows } }, "numbers").text, "0 of 20 active of the newest 20, and 3 older active numbers");
});

// CodeAnt on #832: the older active numbers are read at most 20 too, newest first, so with 20 or more active seen in all
// there may be more than it sent, and the text never claims all of them
test("with 20 active numbers seen in all, the older ones are said as at least that many", () => {
  const rows = [...[...Array(20)].map((_, i) => ({ id: `p${i}`, status: "paused" })), ...[...Array(20)].map((_, i) => ({ id: `a${i}`, status: "active", older: true }))];
  assert.equal(row({ numbers: { available: true, rows } }, "numbers").text, "0 of 20 active of the newest 20, and at least 20 older active numbers");
  const mixed = [...[...Array(15)].map((_, i) => ({ id: `p${i}`, status: "paused" })), ...[...Array(5)].map((_, i) => ({ id: `n${i}`, status: "active" })),
    ...[...Array(15)].map((_, i) => ({ id: `a${i}`, status: "active", older: true }))];
  assert.equal(row({ numbers: { available: true, rows: mixed } }, "numbers").text, "5 of 20 active of the newest 20, and at least 15 older active numbers");
  // fewer than 20 active in all: every one was read, so no "at least"
  const few = [...[...Array(18)].map((_, i) => ({ id: `p${i}`, status: "paused" })), ...[...Array(2)].map((_, i) => ({ id: `n${i}`, status: "active" })),
    ...[...Array(3)].map((_, i) => ({ id: `a${i}`, status: "active", older: true }))];
  assert.equal(row({ numbers: { available: true, rows: few } }, "numbers").text, "2 of 20 active of the newest 20, and 3 older active numbers");
});

test("CodeAnt on #804: transfers routed to the fallback number need the fallback number, not the transfer number", () => {
  const r = (routing) => row({ routing }, "transfers");
  assert.equal(r({ transfer_enabled: true, transfer_route: "fallback", transfer_number: null, fallback_number: "+15555550101", transfer_open_hours_only: false }).tone, "ok");
  assert.equal(r({ transfer_enabled: true, transfer_route: "fallback", transfer_number: "+15555550100", fallback_number: null }).text, "On, but no fallback number is saved");
  assert.equal(r({ transfer_enabled: true, transfer_route: "primary", transfer_number: null, fallback_number: "+15555550101" }).text, "On, but no transfer number is saved");
});

test("#810's activation.lastTestAvailable: false makes the test call row Not available, whatever the checklist says", () => {
  const r = row({ activation: { available: true, lastTest: null, lastTestAvailable: false, report: { checks: [{ key: "test_call", ok: false }] } } }, "test_call");
  assert.equal(r.text, "Not available");
});

// CodeAnt on #837: past the cap business_detail also sends older active numbers and the main one (older: true), so the
// list is longer than 20; they are counted apart and the words stay true
test("numbers read past the cap are counted apart from the newest 20", () => {
  const newest = [...Array(20)].map((_, i) => ({ id: `n${i}`, status: i < 5 ? "active" : "pending" }));
  const older = [{ id: "o1", status: "active", older: true }, { id: "o2", status: "active", older: true }];
  assert.equal(row({ numbers: { available: true, capped: true, rows: [...newest, ...older] } }, "numbers").text,
    "5 of 20 active of the newest 20, and 2 older active numbers");
  assert.equal(row({ numbers: { available: true, capped: true, rows: [...newest, older[0]] } }, "numbers").text,
    "5 of 20 active of the newest 20, and 1 older active number");
  assert.equal(row({ numbers: { available: true, capped: true, rows: [...newest, older[0]] } }, "numbers").tone, "warning");
});
