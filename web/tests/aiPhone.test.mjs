// The AI and phone admin area (owner decisions AP1 to AP12, AA1 to AA16, MA1; approved mock-up 2 Dec 2026): the pure
// rules behind its seven views. Every fact comes from the server's answer; these only turn it into words, tones and
// the action a person can ask for (the database decides again). src/admin/aiPhone.js.
//   cd web && node --test tests/aiPhone.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import {
  VIEWS, viewOf, viewPath, legacyTarget, viewBadges, waitingCard, heroTiles, attentionRow, numberStatus, numberChips,
  receptionistStatus, receptionistChips, switchGroups, stopTarget, emergencyAck, emergencyCounts, callResult, failureWords,
  rolloutSteps, rolloutApproval, moneyText, keyRows, providerCards, sampleTile, VERDICTS, gapBars, approverNote,
  numberPanelActions, CALL_FILTERS, callFilterArgs,
  rolloutOpen, rolloutCanCancel, moveCanCancel, switchSummary, usageTile, periodWords, readSuccess, readFailure,
  switchLists, switchDecideWords, askStopWords, cancelFailWords, openRollouts, moveDialogWords,
} from "../src/admin/aiPhone.js";

const NOW = Date.parse("2026-12-02T15:10:00Z");
const BANNED = /[–—·]|\be\.g\.|!|\bZella\b(?! Voice)/;
const words = (v) => JSON.stringify(v);

test("seven views in one row, in job order, with their own addresses", () => {
  assert.deepEqual(VIEWS.map(([k]) => k), ["today", "numbers", "receptionists", "calls", "quality", "providers", "switches"]);
  assert.deepEqual(VIEWS.map(([, l]) => l), ["Today", "Numbers", "Receptionists", "Calls", "Quality", "Providers", "Switches"]);
  assert.equal(viewOf(undefined), "today");
  assert.equal(viewOf("calls"), "calls");
  assert.equal(viewOf("constructor"), "today");
  assert.equal(viewPath("today"), "/ai-phone");
  assert.equal(viewPath("numbers"), "/ai-phone/numbers");
});

test("old addresses open the view that has them now (AP1)", () => {
  assert.equal(legacyTarget("/agents"), "/ai-phone/receptionists");
  assert.equal(legacyTarget("/voice"), "/ai-phone");
  assert.equal(legacyTarget("/voice/overview"), "/ai-phone");
  assert.equal(legacyTarget("/voice/numbers"), "/ai-phone/numbers");
  assert.equal(legacyTarget("/voice/calls"), "/ai-phone/calls");
  assert.equal(legacyTarget("/voice/routing"), "/ai-phone/receptionists");
  assert.equal(legacyTarget("/voice/providers"), "/ai-phone/providers");
  assert.equal(legacyTarget("/voice/anything"), "/ai-phone");
  assert.equal(legacyTarget("/businesses"), null);
  assert.equal(legacyTarget("/voicemail"), null);
});

const today = {
  me: "owner",
  waiting: { total: 6, items: [
    { kind: "number_order", id: "o1", business_name: "Paws and Whiskers Vet", what: "purchase of the number ending 0142", asked_by_email: "sam@example.com", mine: false, can_decide: true, reminded: false, created_at: "2026-12-02T10:10:00Z", waiting_hours: 5 },
    { kind: "switch_on", id: "s1", business_name: "Lakeview Pet Care", what: "switch on setup_test_calls_live", asked_by_email: "sam@example.com", mine: false, can_decide: true, reminded: false, created_at: "2026-12-01T15:10:00Z", waiting_hours: 24 },
    { kind: "switch_on", id: "s2", business_name: null, what: "switch on sms_live", asked_by_email: "owner@example.com", mine: true, can_decide: false, reminded: false, created_at: "2026-12-01T15:10:00Z", waiting_hours: 24 },
    { kind: "ai_rollout", id: "r1", business_name: null, what: "approve for one pilot: voice_llm_model", asked_by_email: "jordan@example.com", mine: false, can_decide: true, reminded: false, created_at: "2026-11-30T15:10:00Z", waiting_hours: 48 },
    { kind: "wrong_fact", id: "w1", business_name: "Studio Nine Hair", what: "a sampled call gave a wrong fact", asked_by_email: null, mine: false, can_decide: true, reminded: false, created_at: "2026-12-02T09:00:00Z", waiting_hours: 6 },
    { kind: "number_move", id: "m1", business_name: "Glow Studio", what: "move the number ending 0196 to Blue Fern Salon", asked_by_email: "sam@example.com", mine: false, can_decide: false, reminded: false, created_at: "2026-12-02T09:00:00Z", waiting_hours: 6 },
  ] },
};

test("badges count only what waits for this viewer, by view", () => {
  assert.deepEqual(viewBadges(today), { numbers: 1, receptionists: 1, quality: 1, switches: 1 });
  assert.deepEqual(viewBadges(null), {});
  assert.deepEqual(viewBadges({ waiting: { items: "nope" } }), {});
});

test("a waiting card says what changes, who asked and who approves (AA1, AA2, AA15)", () => {
  const order = waitingCard(today.waiting.items[0], { me: "owner", now: NOW });
  assert.equal(order.title, "Buy the number ending 0142 for Paws and Whiskers Vet");
  assert.equal(order.kindLabel, "Number order");
  assert.equal(order.asked, "Asked by sam@example.com, 5 hours ago.");
  assert.equal(order.decide, "number_order_decide");
  assert.equal(order.canDecide, true);
  assert.equal(order.note, "");
  const sw = waitingCard(today.waiting.items[1], { me: "owner", now: NOW });
  assert.equal(sw.title, "Switch on Setup test calls for Lakeview Pet Care only");
  assert.equal(sw.decide, "live_switch_decide");
  assert.equal(sw.word, "ON");
  const mine = waitingCard(today.waiting.items[2], { me: "owner", now: NOW });
  assert.equal(mine.canDecide, false);
  assert.equal(mine.note, "You asked for this, so the other Zella Voice owner approves.");
  assert.equal(mine.title, "Switch on Texts for every business");
  const admin = waitingCard({ ...today.waiting.items[0], can_decide: false }, { me: null, now: NOW });
  assert.equal(admin.note, "Only the two Zella Voice owners approve.");
  const ai = waitingCard(today.waiting.items[3], { me: "partner", now: NOW });
  assert.equal(ai.open, "receptionists");
  assert.equal(ai.decide, null);
  assert.equal(ai.title, "Platform AI change to one pilot business: Phone assistant AI model");
  assert.equal(ai.waitingLong, "Waiting 2 days. You're both reminded again; nothing approves itself.");
  const fact = waitingCard(today.waiting.items[4], { me: "owner", now: NOW });
  assert.equal(fact.open, "quality");
  assert.equal(fact.title, "A sampled call at Studio Nine Hair gave a wrong fact");
  const move = waitingCard(today.waiting.items[5], { me: "owner", now: NOW });
  assert.equal(move.decide, "number_move_decide");
  assert.equal(move.title, "Move the number ending 0196 from Glow Studio to Blue Fern Salon");
  assert.equal(move.note, "You approved this or can't decide it. The other Zella Voice owner decides.");
  const stop = waitingCard({ kind: "stop_ask", id: "x", what: "switch off calls_live", asked_by_email: "sam@example.com", can_decide: true, created_at: "2026-12-02T15:00:00Z" }, { me: "owner", now: NOW });
  assert.equal(stop.title, "Asked to stop: Outbound AI calls");
  assert.equal(stop.open, "switches");
  for (const it of today.waiting.items) assert.doesNotMatch(words(waitingCard(it, { me: null, now: NOW })), BANNED);
});

test("approver note in words for the person looking", () => {
  assert.equal(approverNote({ can_decide: true }, "owner"), "");
  assert.equal(approverNote({ mine: true }, "partner"), "You asked for this, so the other Zella Voice owner approves.");
  assert.equal(approverNote({}, null), "Only the two Zella Voice owners approve.");
});

test("hero numbers: honest minimums, comparisons that say what they compare, nothing invented (NN-11)", () => {
  const hero = {
    answer_rate: { calls: 1239, answered: 1194, minimum: 20, not_enough: false, rate: 96.4, previous_rate: 97.4 },
    failed_calls: { count: 45, top_reason: "minutes_used_up" },
    tool_p95: { tool_calls: 3870, failed: 14, minimum: 100, not_enough: false, target_ms: 800, p95_ms: 612, within_target: true },
    numbers_needing_attention: 23,
  };
  const t = heroTiles(hero, "10:10 AM");
  assert.deepEqual(t.map((x) => x.key), ["answer", "failed", "tools", "numbers"]);
  assert.equal(t[0].value, "96.4%");
  assert.deepEqual(t[0].lines, ["1,194 of 1,239 calls that reached Zella Voice.", "Down 1.0 points vs the 24 h before", "As of 10:10 AM"]);
  assert.equal(t[0].warn, false);
  assert.equal(t[1].value, "45");
  assert.equal(t[1].lines[0], "Most: Minutes used up");
  assert.equal(t[2].value, "612 ms");
  assert.equal(t[2].bar, 612 / 1600);
  assert.equal(t[2].lines[0], "Within the 800 ms target. 14 of 3,870 tool calls failed.");
  assert.equal(t[3].value, "23");
  assert.equal(t[3].need, true);
  const few = heroTiles({ ...hero, answer_rate: { calls: 8, answered: 8, minimum: 20, not_enough: true, rate: null, previous_rate: null },
    tool_p95: { tool_calls: 40, failed: 0, minimum: 100, not_enough: true, p95_ms: null } }, "10:10 AM");
  assert.equal(few[0].value, null);
  assert.equal(few[0].grey, "Not enough calls yet");
  assert.equal(few[0].lines[0], "8 so far; a rate shows from 20.");
  assert.equal(few[2].grey, "Not enough tool calls yet");
  assert.equal(few[2].lines[0], "40 so far; a time shows from 100.");
  const up = heroTiles({ ...hero, answer_rate: { ...hero.answer_rate, rate: 99, previous_rate: 96.5 } }, "")[0];
  assert.equal(up.lines[1], "Up 2.5 points vs the 24 h before");
  const down = heroTiles({ ...hero, answer_rate: { ...hero.answer_rate, rate: 93, previous_rate: 96 } }, "")[0];
  assert.equal(down.warn, true);
  const same = heroTiles({ ...hero, answer_rate: { ...hero.answer_rate, previous_rate: 96.4 } }, "")[0];
  assert.equal(same.lines[1], "Same as the 24 h before");
  const noPrev = heroTiles({ ...hero, answer_rate: { ...hero.answer_rate, previous_rate: null } }, "")[0];
  assert.equal(noPrev.lines[1], "Not enough calls the 24 h before to compare");
  const over = heroTiles({ ...hero, tool_p95: { ...hero.tool_p95, p95_ms: 2400, within_target: false } }, "")[2];
  assert.equal(over.bar, 1);
  assert.match(over.lines[0], /^Over the 800 ms target\./);
  assert.equal(over.warn, true);
  const none = heroTiles({ ...hero, failed_calls: { count: 0, top_reason: null }, numbers_needing_attention: 0 }, "")[1];
  assert.equal(none.lines[0], "No failed calls");
  assert.deepEqual(heroTiles(null, ""), []);
  assert.doesNotMatch(words(t), BANNED);
});

test("needs attention rows: one status word, a plain sentence, an age and one action", () => {
  const e = attentionRow({ kind: "emergency_not_acknowledged", business_name: "Quick Flow Plumbing", id: "c1", since: "2026-12-02T14:28:00Z", minutes: 42 }, NOW);
  assert.deepEqual([e.word, e.tone, e.action, e.view], ["Emergency", "red", "Open call", "calls"]);
  assert.equal(e.sentence, "No one acknowledged the emergency call in 42 min. On call was alerted again.");
  assert.equal(e.age, "42 min");
  const n = attentionRow({ kind: "number_not_linked", business_name: "Golden Hour Beauty", id: "n1", since: "2026-12-02T13:10:00Z" }, NOW);
  assert.deepEqual([n.word, n.tone, n.action, n.view], ["Not linked to voice", "amb", "Open number", "numbers"]);
  assert.equal(n.age, "2 h");
  const c = attentionRow({ kind: "number_on_closed_business", business_name: "Glow Studio", id: "n2", since: "2026-11-15T15:10:00Z" }, NOW);
  assert.equal(c.word, "On a closed business");
  assert.equal(c.age, "17 days");
  const u = attentionRow({ kind: "something_new", business_name: null, id: "z" }, NOW);
  assert.equal(u.word, "Something new");
  assert.equal(u.title, "No business");
});

test("a number's one main status, worst first, in words (design 2.5)", () => {
  assert.deepEqual(numberStatus({ status: "active", vapi_linked: true, business_state: "cancelled", agent: { status: "active" } }).word, "On a closed business");
  assert.deepEqual(numberStatus({ status: "active", vapi_linked: true, business_state: "suspended", agent: {} }).word, "On a closed business");
  assert.deepEqual(numberStatus({ status: "paused", vapi_linked: true, business_state: "active", agent: {} }), { word: "Paused", tone: "grey", sentence: "Paused on purpose. Callers go to the business's fallback number, else hear a short message." });
  assert.deepEqual(numberStatus({ status: "active", vapi_linked: false, business_state: "active", agent: {} }).word, "Not linked to voice");
  assert.deepEqual(numberStatus({ status: "active", vapi_linked: true, business_state: "active", agent: null }).word, "No receptionist");
  assert.deepEqual(numberStatus({ status: "active", vapi_linked: true, business_state: "setup", agent: {} }).word, "In setup");
  assert.deepEqual(numberStatus({ status: "active", vapi_linked: true, business_state: "active", agent: {} }), { word: "Working", tone: "ok", sentence: "Linked to voice, with a receptionist." });
});

test("number chips: counts the server gave, nothing made up", () => {
  const chips = numberChips({ numbers_active: 1201, numbers_paused: 9, numbers_without_vapi: 23 }, 3);
  assert.deepEqual(chips.map((c) => [c.key, c.label, c.count]), [["all", "All", 1210], ["active", "Active", 1201], ["paused", "Paused", 9], ["orders", "Orders and moves", 3]]);
  assert.deepEqual(numberChips(null, null).map((c) => c.count), [null, null, null, null]);
});

test("number panel actions follow the status and the server's facts", () => {
  assert.deepEqual(numberPanelActions({ status: "active" }, { manage: true }).map((a) => a.key), ["pause", "move", "release"]);
  assert.equal(numberPanelActions({ status: "active" }, { manage: true }).find((a) => a.key === "release").disabled, "Pause the number first, then release it.");
  assert.deepEqual(numberPanelActions({ status: "paused" }, { manage: true }).map((a) => a.key), ["resume", "move", "release"]);
  assert.equal(numberPanelActions({ status: "paused" }, { manage: true }).find((a) => a.key === "release").disabled, "");
  assert.deepEqual(numberPanelActions({ status: "active" }, { manage: false }).map((a) => a.key), []);
});

test("receptionist status from the server's one definition of live and answering", () => {
  assert.deepEqual(receptionistStatus({ live: true, answering: true }), { word: "Answering", tone: "ok" });
  assert.deepEqual(receptionistStatus({ live: true, answering: false }), { word: "Live, no calls 7 days", tone: "amb" });
  assert.deepEqual(receptionistStatus({ live: false, answering: false }), { word: "Not live", tone: "grey" });
  assert.deepEqual(receptionistStatus({ live: null }, false), { word: "Unknown", tone: "grey" });
  const chips = receptionistChips([{ live: true, answering: true, checks: { knowledge: true } }, { live: true, answering: false, checks: { knowledge: false } }, { live: false, answering: false, checks: { knowledge: true } }]);
  assert.deepEqual(chips.map((c) => [c.key, c.count]), [["all", 3], ["answering", 1], ["quiet", 1], ["off", 1], ["missing", 1]]);
});

const live = {
  approver: true, approver_kind: "owner", can_turn_off: true, can_ask_stop: true, can_request: true, partner_set: true,
  switches: [
    { key: "calls_live", on: true, set: true, updated_at: "2026-11-03T15:00:00Z" },
    { key: "sms_live", on: false, set: true, updated_at: "2026-11-10T15:00:00Z" },
    { key: "setup_test_calls_live", on: false, set: true, updated_at: null },
    { key: "number_orders_enabled", on: false, set: false, updated_at: null },
    { key: "brand_new_live", on: false, set: false, updated_at: null },
  ],
  requests: [{ id: "q1", key: "setup_test_calls_live", business_id: "b1", status: "requested", can_decide: true, approvals: [] }],
  stop_asks: [],
  message_only: [],
};

test("switches in groups, each with its state word and the one action this person can ask for (AA2, AA12)", () => {
  const g = switchGroups(live);
  assert.deepEqual(g.map((x) => x.title), ["Calls and AI", "Phone", "Texts and email", "Other"]);
  const rows = g.flatMap((x) => x.rows);
  const calls = rows.find((r) => r.key === "calls_live");
  assert.deepEqual([calls.word, calls.tone, calls.action?.kind, calls.action?.label], ["On", "on", "off", "Turn off"]);
  assert.equal(calls.since, "On since Nov 3");
  // review 6182355085 (Live switches): an off switch with a request waiting to turn it on can still be turned off by
  // whoever may switch off, which cancels that request; for someone who can't switch off it has no action
  const test1 = rows.find((r) => r.key === "setup_test_calls_live");
  assert.deepEqual([test1.action?.kind, test1.action?.label], ["off", "Turn off"]);
  assert.equal(test1.tag, "Request waiting");
  const noOff = switchGroups({ ...live, can_turn_off: false }).flatMap((x) => x.rows).find((r) => r.key === "setup_test_calls_live");
  assert.equal(noOff.action, null);
  assert.equal(rows.find((r) => r.key === "sms_live").action.label, "Ask to turn on");
  assert.equal(rows.find((r) => r.key === "number_orders_enabled").since, "Never set, so it is off");
  const admin = switchGroups({ ...live, approver: false, approver_kind: null, can_turn_off: false, can_ask_stop: true, can_request: true }).flatMap((x) => x.rows);
  assert.deepEqual([admin.find((r) => r.key === "calls_live").action.kind, admin.find((r) => r.key === "calls_live").action.label], ["ask_stop", "Ask to stop"]);
  const viewer = switchGroups({ ...live, approver: false, can_turn_off: false, can_ask_stop: false, can_request: false }).flatMap((x) => x.rows);
  assert.equal(viewer.find((r) => r.key === "calls_live").action, null);
  const asked = switchGroups({ ...live, stop_asks: [{ id: "a1", key: "calls_live", business_id: null }] }).flatMap((x) => x.rows);
  assert.equal(asked.find((r) => r.key === "calls_live").tag, "Asked to stop");
  assert.deepEqual(switchGroups(null), []);
});

test("Stop something goes to the first switch this person can turn off or ask to stop", () => {
  assert.equal(stopTarget(live), "calls_live");
  assert.equal(stopTarget({ ...live, switches: [{ key: "sms_live", on: false }] }), null);
  assert.equal(stopTarget({ ...live, can_turn_off: false, can_ask_stop: false }), null);
});

test("emergency acknowledgement within 15 minutes (AP9)", () => {
  assert.deepEqual(emergencyAck({ acknowledged_after_minutes: 6 }), { word: "In 6 min", tone: "ok" });
  assert.deepEqual(emergencyAck({ acknowledged_after_minutes: 22 }), { word: "In 22 min, later than 15", tone: "amb" });
  assert.deepEqual(emergencyAck({ waiting_minutes: 42, times_alerted: 2 }), { word: "Not yet, 42 min. On call alerted again.", tone: "red" });
  assert.deepEqual(emergencyAck({ waiting_minutes: 4, times_alerted: 0 }), { word: "Not yet, 4 min", tone: "amb" });
  assert.deepEqual(emergencyAck({ resolved: true }), { word: "Resolved", tone: "ok" });
  assert.deepEqual(emergencyCounts({ total: 3, not_acknowledged: 1, late: 1 }), { value: "3", line: "1 not acknowledged within 15 min", need: true });
  assert.deepEqual(emergencyCounts({ total: 0, not_acknowledged: 0, late: 0 }), { value: "0", line: "None this week", need: false });
});

test("a call's result in words; failure reasons read as words, never codes", () => {
  assert.deepEqual(callResult({ status: "completed" }), { word: "Answered", tone: "ok" });
  assert.deepEqual(callResult({ status: "answered" }), { word: "Answered", tone: "ok" });
  assert.deepEqual(callResult({ status: "failed" }), { word: "Failed", tone: "red" });
  assert.deepEqual(callResult({ status: "missed" }), { word: "Missed", tone: "amb" });
  assert.deepEqual(callResult({ status: "completed", transfer_status: "failed" }), { word: "Transfer didn't connect", tone: "amb" });
  assert.deepEqual(callResult({ status: "ringing" }), { word: "In progress", tone: "grey" });
  assert.equal(failureWords("minutes_used_up"), "Minutes used up");
  assert.equal(failureWords("assistant-request-failed"), "Assistant request failed");
  assert.equal(failureWords(null), "");
  assert.deepEqual(CALL_FILTERS.map(([k]) => k), ["all", "completed", "failed", "missed", "inbound", "outbound"]);
  assert.deepEqual(callFilterArgs("failed"), { p_status: null, p_failed_only: true, p_direction: null });
  assert.deepEqual(callFilterArgs("completed"), { p_status: "completed", p_failed_only: false, p_direction: null });
  assert.deepEqual(callFilterArgs("inbound"), { p_status: null, p_failed_only: false, p_direction: "inbound" });
});

test("a platform AI change as steps: evaluation, owner, one pilot, 5% for 48 h, owner again, every business (AA4)", () => {
  const steps = (status) => rolloutSteps({ status }).map((s) => s.state);
  assert.deepEqual(rolloutSteps({ status: "proposed" }).map((s) => s.label), ["Evaluation passes", "Either owner approves", "One pilot business", "5% for 48 h", "Approved again", "Every business"]);
  assert.deepEqual(steps("proposed"), ["now", "todo", "todo", "todo", "todo", "todo"]);
  assert.deepEqual(rolloutSteps({ status: "proposed", evaluation: { passed: true } }).map((s) => s.state), ["ok", "now", "todo", "todo", "todo", "todo"]);
  assert.deepEqual(steps("approved_for_pilot"), ["ok", "ok", "now", "todo", "todo", "todo"]);
  assert.deepEqual(steps("pilot"), ["ok", "ok", "now", "todo", "todo", "todo"]);
  assert.deepEqual(steps("canary"), ["ok", "ok", "ok", "now", "todo", "todo"]);
  assert.deepEqual(steps("awaiting_owner"), ["ok", "ok", "ok", "ok", "now", "todo"]);
  assert.deepEqual(steps("done"), ["ok", "ok", "ok", "ok", "ok", "ok"]);
  assert.deepEqual(steps("held"), ["ok", "ok", "ok", "bad", "todo", "todo"]);
  const off = rolloutApproval({ status: "proposed", can_approve: true, evaluation: null }, false);
  assert.deepEqual(off, { show: true, enabled: false, why: "Not built yet: no evaluation runner, so nothing can pass and no change can be approved." });
  assert.deepEqual(rolloutApproval({ status: "proposed", can_approve: true, evaluation: { passed: false, failed: 3, cases: 40 } }, true),
    { show: true, enabled: false, why: "The latest evaluation failed 3 of 40 cases." });
  assert.deepEqual(rolloutApproval({ status: "proposed", can_approve: true, evaluation: { passed: true } }, true), { show: true, enabled: true, why: "" });
  assert.deepEqual(rolloutApproval({ status: "proposed", can_approve: false }, true), { show: false, enabled: false, why: "" });
});

test("call samples: the reviewed share and verdict words (AP12, AA5)", () => {
  assert.deepEqual(VERDICTS.map(([k]) => k), ["right", "wrong_fact", "should_take_message", "other"]);
  assert.deepEqual(sampleTile({ total: 200, reviewed: 38, by_verdict: { right: 31, wrong_fact: 1, should_take_message: 4, other: 2 } }),
    { value: "38 of 200", bar: 0.19, line: "31 right, 1 wrong fact, 4 should have taken a message, 2 other" });
  assert.deepEqual(sampleTile({ total: 0, reviewed: 0, by_verdict: {} }), { value: "0 of 0", bar: 0, line: "No samples this week yet" });
});

test("knowledge gaps across businesses are counts only (AA9)", () => {
  const bars = gapBars([{ industry: "Home services", open_gaps: 14 }, { industry: "Fitness", open_gaps: 7 }]);
  assert.deepEqual(bars, [{ label: "Home services", count: 14, share: 1, text: "14 open" }, { label: "Fitness", count: 7, share: 0.5, text: "7 open" }]);
  assert.deepEqual(gapBars([]), []);
});

test("money as the server gave it, in US dollars; nothing shown as $0.00 when unknown", () => {
  assert.equal(moneyText({ USD: 12140.8 }), "$12,140.80");
  assert.equal(moneyText({}), "");
  assert.equal(moneyText(null), "");
  assert.equal(moneyText({ USD: 1, CAD: 2 }), "$1.00 and CA$2.00");
});

test("provider keys only as Added or Not added, never their values (AP1)", () => {
  const rows = keyRows([{ key: "VAPI_API_KEY", label: "Vapi (voice agents)", set: true, group: "providers" },
    { key: "TELNYX_API_KEY", label: "Telnyx (phone numbers)", set: false, group: "providers" },
    { key: "RESEND_API_KEY", label: "Resend", set: true, group: "email" }]);
  assert.deepEqual(rows, [{ key: "TELNYX_API_KEY", label: "Telnyx (phone numbers)", state: "Not added", tone: "grey" },
    { key: "VAPI_API_KEY", label: "Vapi (voice agents)", state: "Added", tone: "ok" }]);
  assert.deepEqual(keyRows(null), []);
});

test("provider cards: unknown while checks are off, never green by default", () => {
  const cards = providerCards({ providers: [{ provider: "vapi", ok: true, checked_at: "2026-12-02T15:05:00Z", last_ok_at: "2026-12-02T15:05:00Z" }], checks_live: true }, { vapi: true, telnyx: false });
  assert.deepEqual(cards.map((c) => [c.key, c.name, c.word, c.tone, c.key_state]), [
    ["vapi", "Vapi", "Working", "ok", "Key added"], ["telnyx", "Telnyx", "Unknown", "grey", "Key not added"],
    ["speech", "Speech provider", "Unknown", "grey", "No check exists yet"], ["model", "AI model provider", "Unknown", "grey", "No check exists yet"]]);
  const off = providerCards({ providers: [{ provider: "vapi", ok: true }], checks_live: false }, { vapi: true, telnyx: true });
  assert.equal(off[0].word, "Unknown");
  assert.equal(off[0].detail, "Provider checks are off, so health is unknown.");
  const down = providerCards({ providers: [{ provider: "telnyx", ok: false, detail: "timeout", checked_at: "2026-12-02T15:05:00Z" }], checks_live: true }, {});
  assert.equal(down[1].word, "Down");
  assert.equal(down[1].tone, "red");
});

test("a number's setup test call switch that couldn't be read says so with Try again, never that it is off (UX-1)", async () => {
  const { readFileSync } = await import("node:fs");
  const view = readFileSync(new URL("../src/admin/aiphone/NumbersView.jsx", import.meta.url), "utf8");
  assert.match(view, /tests\.data\?\.switch_on === false \? <span className="zp-muted">Setup test calls is off\./, "off only after a read that says off");
  assert.match(view, /Couldn&apos;t check the setup test calls switch\./);
  assert.match(view, /onClick=\{tests\.reload\}>Try again</);
});

// ---------- CodeRabbit review of PR #181 ----------
test("a missing price is never formatted as money", () => {
  assert.equal(moneyText({ USD: null }), "");
  assert.equal(moneyText({ USD: undefined }), "");
  assert.equal(moneyText({ USD: "" }), "");
  assert.equal(moneyText({ USD: 0 }), "$0.00");
  assert.equal(moneyText({ USD: "1.5" }), "$1.50");
});

test("a rollout approved for every business is finished: last step, not open, nothing to cancel (AA4)", () => {
  assert.deepEqual(rolloutSteps({ status: "approved_all" }).map((s) => s.state), ["ok", "ok", "ok", "ok", "ok", "ok"]);
  for (const s of ["approved_all", "rejected", "cancelled"]) assert.equal(rolloutOpen({ status: s }), false);
  for (const s of ["proposed", "approved_for_pilot", "pilot", "canary", "held", "awaiting_owner"]) assert.equal(rolloutOpen({ status: s }), true);
});

test("Cancel shows for the proposer and for the owner or the partner in every open state", () => {
  const r = { status: "canary", proposed_by_email: "admin@example.com", can_approve: false, can_widen: false, can_choose_pilot: false };
  assert.equal(rolloutCanCancel(r, { approver: true, email: "owner@example.com" }), true);
  assert.equal(rolloutCanCancel(r, { approver: false, email: "admin@example.com" }), true);
  assert.equal(rolloutCanCancel(r, { approver: false, email: "other@example.com" }), false);
  assert.equal(rolloutCanCancel({ ...r, status: "approved_all" }, { approver: true }), false);
  assert.equal(rolloutCanCancel({ ...r, can_cancel: false }, { approver: true }), false);   // the server's own answer wins
  assert.equal(rolloutCanCancel({ ...r, can_cancel: true }, { approver: false, email: "x@example.com" }), true);
});

test("an open number move can be canceled, so a stale approved move never blocks the number", () => {
  const m = { status: "approved", prepared_by_email: "admin@example.com", can_complete: false };
  assert.equal(moveCanCancel(m, { approver: true, email: "owner@example.com" }), true);
  assert.equal(moveCanCancel(m, { approver: false, email: "admin@example.com" }), true);
  assert.equal(moveCanCancel(m, { approver: false, email: "other@example.com" }), false);
  assert.equal(moveCanCancel({ ...m, status: "completed" }, { approver: true }), false);
  assert.equal(moveCanCancel({ ...m, can_cancel: false }, { approver: true }), false);
});

test("each number move dialog names the action it sends: cancel never reads as decline", () => {
  assert.deepEqual(moveDialogWords({ cancel: true }), { title: "Cancel the move", confirmLabel: "Cancel the move", cancelLabel: "Go back", danger: true, reason: true });
  assert.deepEqual(moveDialogWords({ approve: false }), { title: "Decline the move", confirmLabel: "Decline", cancelLabel: "Cancel", danger: true, reason: true });
  assert.deepEqual(moveDialogWords({ approve: true }), { title: "Approve the move", confirmLabel: "Approve", cancelLabel: "Cancel", danger: false, reason: true });
  assert.deepEqual(moveDialogWords({ complete: true }), { title: "Complete the move", confirmLabel: "Complete", cancelLabel: "Cancel", danger: false, reason: false });
  assert.doesNotMatch(words([{ cancel: true }, { approve: false }, { approve: true }, { complete: true }].map(moveDialogWords)), BANNED);
});

test("the sample tile never says no samples beside a nonzero count, and a missing count is not zero", () => {
  assert.deepEqual(sampleTile({ total: 4, reviewed: 1 }), { value: "1 of 4", bar: 0.25, line: "" });
  assert.equal(sampleTile({}).value, null);
  assert.equal(sampleTile({ total: 0, reviewed: 0 }).line, "No samples this week yet");
});

test("a missing switch list is refused, never counted as zero", () => {
  assert.equal(switchSummary(null), null);
  assert.equal(switchSummary({}), null);
  assert.equal(switchSummary({ switches: "x" }), null);
  assert.deepEqual(switchSummary({ switches: [], requests: [] }), { listed: 0, on: 0, off: 0, waiting: 0 });
  assert.deepEqual(switchSummary({ switches: [{ key: "sms_live", on: true }, { key: "email_live", on: false }] }), { listed: 2, on: 1, off: 1, waiting: null });
  assert.deepEqual(switchSummary({ switches: [{ key: "sms_live", on: false }], requests: [{ status: "requested" }, { status: "applied" }] }), { listed: 1, on: 0, off: 1, waiting: 1 });
});

test("usage tiles say unavailable for a missing number and mark retained numbers as stale", () => {
  assert.deepEqual(usageTile({ status: "ok", data: { voice: { minutes: 12, calls: 3 } } }), { value: "12", grey: undefined, lines: ["3 calls answered by AI"] });
  assert.deepEqual(usageTile({ status: "ok", data: { voice: {} } }), { value: null, grey: "Not available", lines: [] });
  assert.deepEqual(usageTile({ status: "ok", data: { voice: { minutes: 12 } } }), { value: "12", grey: undefined, lines: ["Calls not available"] });
  assert.deepEqual(usageTile({ status: "loading", data: null }), { value: null, grey: "Loading", lines: [] });
  assert.deepEqual(usageTile({ status: "refused", data: null }), { value: null, grey: "Not for your role", lines: [] });
  assert.deepEqual(usageTile({ status: "stale", data: { voice: { minutes: 0, calls: 0 } }, asOf: "3:10 PM" }),
    { value: "0", grey: undefined, lines: ["0 calls answered by AI", "Refresh failed. As of 3:10 PM, may be out of date."] });
});

test("call periods read as words: never \"last 1 days\"", () => {
  assert.equal(periodWords(1), "last 24 hours");
  assert.equal(periodWords(7), "last 7 days");
  assert.equal(periodWords(30), "last 30 days");
});

test("a read keeps its states apart: no answer is a failure, a refusal drops what was shown, a failed refresh keeps it", () => {
  const prev = { key: "a#0", depsKey: "a", data: { x: 1 }, error: "", refused: false, notInstalled: false, okAt: 5 };
  const ok = readSuccess(prev, { key: "a#1", depsKey: "a", data: { x: 2 }, now: 9 });
  assert.equal(ok.data.x, 2); assert.equal(ok.error, ""); assert.equal(ok.okAt, 9);
  assert.deepEqual(readSuccess(prev, { key: "a#1", depsKey: "a", data: [], now: 9 }).data, []);
  for (const missing of [null, undefined]) {
    const s = readSuccess({ ...prev, depsKey: "b" }, { key: "a#1", depsKey: "a", data: missing, now: 9 });
    assert.equal(s.data, null); assert.ok(s.error); assert.equal(s.refused, false);
  }
  const refused = readFailure(prev, { key: "a#1", depsKey: "a", error: "Not allowed", refused: true, notInstalled: false });
  assert.equal(refused.data, null); assert.equal(refused.refused, true); assert.equal(refused.okAt, null);
  const stale = readFailure(prev, { key: "a#1", depsKey: "a", error: "Network", refused: false, notInstalled: false });
  assert.deepEqual(stale.data, { x: 1 }); assert.equal(stale.okAt, 5);
  assert.equal(readFailure(prev, { key: "b#0", depsKey: "b", error: "Network", refused: false, notInstalled: false }).data, null);
});

// Ported from the old Live switches and AI models screens (review fixes of PR #176): a list the server didn't send is
// unavailable, the decide answer comes from decideOutcome, an ask to stop says when it repeats, a failed cancel is honest.
test("lists the server didn't send beside the switches are unavailable, never empty (UX-1)", () => {
  assert.deepEqual(switchLists({ switches: [] }), { asks: null, messageOnly: null, requests: null });
  assert.deepEqual(switchLists(null), { asks: null, messageOnly: null, requests: null });
  assert.deepEqual(switchLists({ stop_asks: "x", message_only: {}, requests: 3 }), { asks: null, messageOnly: null, requests: null });
  const sent = switchLists({ stop_asks: [], message_only: [{ business_id: "b1" }], requests: [] });
  assert.deepEqual(sent.asks, []);
  assert.equal(sent.messageOnly.length, 1);
  assert.deepEqual(sent.requests, []);
});

test("an ask-only admin sees Ask to stop, and an asked switch shows Asked to stop instead (AA12)", () => {
  const askOnly = { ...live, approver: false, approver_kind: null, can_turn_off: false, can_ask_stop: true };
  const rows = switchGroups(askOnly).flatMap((x) => x.rows);
  assert.equal(rows.find((r) => r.key === "calls_live").action.label, "Ask to stop");
  assert.ok(rows.every((r) => r.action?.kind !== "off"));
  const asked = switchGroups({ ...askOnly, stop_asks: [{ id: "a1", key: "calls_live", business_id: null }] }).flatMap((x) => x.rows);
  assert.equal(asked.find((r) => r.key === "calls_live").action, null);
  assert.equal(asked.find((r) => r.key === "calls_live").tag, "Asked to stop");
  // an ask for one business doesn't mark the switch for everyone
  const oneBiz = switchGroups({ ...askOnly, stop_asks: [{ id: "a2", key: "calls_live", business_id: "b1" }] }).flatMap((x) => x.rows);
  assert.equal(oneBiz.find((r) => r.key === "calls_live").action.label, "Ask to stop");
});

test("a decision says what the server did: a first yes waits, an unknown answer is never called done (decideOutcome)", () => {
  assert.equal(switchDecideWords({ status: "applied" }, true), "Approved and on.");
  assert.equal(switchDecideWords({ status: "waiting", waiting_for: "partner" }, true), "Your yes is saved. It switches on once the other Zella Voice owner says yes too.");
  assert.equal(switchDecideWords({ status: "waiting", waiting_for: "owner" }, true), "Your yes is saved. It switches on once the other Zella Voice owner says yes too.");
  assert.equal(switchDecideWords({ status: "waiting" }, true), "Your yes is saved. It switches on once the other Zella Voice owner says yes too.");
  assert.equal(switchDecideWords({ status: "expired" }, true), "That request had expired. Nothing was changed.");
  assert.equal(switchDecideWords({ status: "rejected" }, false), "Declined. Nothing was changed.");
  assert.equal(switchDecideWords(null, true), "Sent. Refresh the page to see where the request stands.");
  assert.equal(switchDecideWords({ status: "something_new" }, false), "Sent. Refresh the page to see where the request stands.");
  assert.doesNotMatch(switchDecideWords(undefined, true), /recorded|approved/i);
});

test("an ask to stop says when someone had already asked; nothing has stopped either way", () => {
  assert.equal(askStopWords({ id: "a1" }), "Sent to the two Zella Voice owners. Nothing has stopped yet.");
  assert.match(askStopWords({ id: "a1", repeated: true }), /^Someone had already asked\. .*alerted again\. Nothing has stopped yet\.$/);
  assert.match(askStopWords(null), /Nothing has stopped yet/);
});

test("a failed cancel says nothing changed only for a server refusal", () => {
  assert.equal(cancelFailWords(Object.assign(new Error("Not allowed."), { status: 403 })), "Not allowed. Nothing was changed.");
  assert.match(cancelFailWords(Object.assign(new Error("Network down."), { status: 0 })), /^Network down\. We couldn't confirm whether it was saved\./);
  assert.doesNotMatch(cancelFailWords(new Error("Timed out.")), /Nothing was changed/);
  assert.match(cancelFailWords(null), /^The request couldn't be canceled\. /);
});

test("platform AI changes the server didn't send are unavailable, never \"none open\" (UX-1)", () => {
  assert.equal(openRollouts({}), null);
  assert.equal(openRollouts(null), null);
  assert.equal(openRollouts({ rollouts: "x" }), null);
  assert.deepEqual(openRollouts({ rollouts: [] }), []);
  assert.deepEqual(openRollouts({ rollouts: [{ id: 1, status: "proposed" }, { id: 2, status: "cancelled" }] }).map((r) => r.id), [1]);
});

test("the ported words keep the house style", () => {
  for (const t of [askStopWords({}), askStopWords({ repeated: true }), switchDecideWords({ status: "rejected" }, false), cancelFailWords(null)]) {
    assert.doesNotMatch(t, BANNED);
  }
});

// review 6176095590: a guarded form with its own fields tells the pop-up when they hold unsaved input, so Escape and
// Close open the unsaved guard; an untouched form still closes at once
test("number, rollout and transfer forms pass their dirty state to the guarded confirm", async () => {
  const { readFileSync } = await import("node:fs");
  const read = (f) => readFileSync(new URL(`../src/admin/aiphone/${f}`, import.meta.url), "utf8");
  const numbers = read("NumbersView.jsx");
  assert.match(numbers, /import \{[^}]*\bisDirty\b[^}]*\} from "\.\.\/\.\.\/ui\/popupLogic\.js";/);
  assert.match(numbers, /<GuardConfirm tint="core" icon="link"[^\n]*dirty=\{isDirty\(\{ vapi: "" \}, \{ vapi \}\)\}/, "link");
  assert.match(numbers, /<GuardConfirm tint="core" icon="add_call"[^\n]*dirty=\{isDirty\(assignStart, assign\)\}/, "assign");
  assert.match(numbers, /const \[assignStart\] = useState\(\(\) => \(\{ e164: "", businessId: row\.business_id \?\? "", vapi: "", label: "" \}\)\);/);
  assert.match(numbers, /const \[assign, setAssign\] = useState\(assignStart\);/);
  assert.match(numbers, /<GuardConfirm tint="core" icon="swap_horiz" title=\{`Prepare a move[^\n]*dirty=\{isDirty\(\{ to: "", note: "", at: "" \}, \{ to, \.\.\.consent \}\)\}/, "move");
  const receptionists = read("ReceptionistsView.jsx");
  assert.match(receptionists, /import \{[^}]*\bisDirty\b[^}]*\} from "\.\.\/\.\.\/ui\/popupLogic\.js";/);
  assert.match(receptionists, /const \[start\] = useState\(\(\) => \(\{ key: settings\[0\]\?\.key \?\? "", value: "", biz: "" \}\)\);/);
  assert.match(receptionists, /title="Propose a platform AI change"[^\n]*dirty=\{isDirty\(start, \{ key, value, biz \}\)\}/, "propose");
  assert.match(receptionists, /title=\{`Choose one pilot business for \$\{what\}`\}[^\n]*dirty=\{isDirty\(start, \{ key, value, biz \}\)\}/, "pilot");
  assert.match(receptionists, /const \[start\] = useState\(\(\) => routingForm\(rt\)\);/);
  assert.match(receptionists, /title="Edit transfers"[^\n]*dirty=\{isDirty\(start, f\)\}/, "transfers");
});

// #401 screen team N1 (UX-1): the Orders and moves chip counts the rows that view lists, from the same reads, so a
// count never sits over a list that disagrees; unknown until both reads answered.
test("the Orders and moves chip counts exactly the orders and moves its view lists (UX-1)", async () => {
  const { ordersChipCount } = await import("../src/admin/aiPhone.js");
  const { readFileSync } = await import("node:fs");
  assert.equal(ordersChipCount({ orders: [{ status: "cancelled" }, { status: "requested" }] }, [{ status: "completed" }]), 3);
  assert.equal(ordersChipCount({ orders: [] }, []), 0);
  assert.equal(ordersChipCount(null, []), null);
  assert.equal(ordersChipCount({ orders: [] }, null), null);
  assert.equal(ordersChipCount({ orders: "x" }, []), null);
  const view = readFileSync(new URL("../src/admin/aiphone/NumbersView.jsx", import.meta.url), "utf8");
  assert.equal((view.match(/callOwnerFunction\("number_moves_list"/g) ?? []).length, 1);
  assert.match(view, /numberChips\(o, ordersChipCount\(orders\.data, moves\.data\)\)/);
  // CodeAnt on #401 (P2): the orders table renders the same provider_overview read the chip counts, and the page's
  // Refresh reloads that one read, so the count and the rows never come from two answers
  assert.equal((view.match(/callOwnerFunction\("provider_overview"/g) ?? []).length, 1);
  assert.match(view, /<OrdersAndMoves ctx=\{ctx\} moves=\{moves\} orders=\{orders\} \/>/);
  assert.match(view, /<ProviderOrders me=\{ctx\.me\} read=\{orders\}/);
  const po = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(po, /const own = useLoad\(\(\) => \(read \? Promise\.resolve\(null\) : callOwnerFunction\("provider_overview"\)\), \[Boolean\(read\)\]\);/);
  assert.match(po, /const data = read \?\? own;/);
});
