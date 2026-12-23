// Honest numbers on the admin (ADMIN_GAPS #10; NN-11, UX-1): no answer rate without a completed call, "Sent" counts
// only messages the provider accepted, Missing routing never claims receptionists that don't exist, and the bell's
// count comes from a count query, not a list capped at 40 rows.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { alertTotal, answerRateNote, bellPanelState, bellRetry, countBadge, bellCount, routingEmptyWords, sentCount } from "../src/admin/honestNumbers.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("answer rate: a rate only when the server gives one; otherwise why not, never 100%", () => {
  assert.equal(answerRateNote({ answer_rate: 80, answer_rate_reason: null }, (v) => `${v}%`), "Answer rate 80%");
  assert.equal(answerRateNote({ answer_rate: null, answer_rate_reason: "not_enough_calls" }), "Not enough calls for an answer rate");
  assert.equal(answerRateNote({ answer_rate: null, answer_rate_reason: "no_calls" }), "No calls yet");
  assert.equal(answerRateNote({ answer_rate: null }), "No answer rate yet");
  assert.match(src("admin/aiphone/CallsView.jsx"), /answerRateNote\(o, pct\)/);
});

test("Sent: only messages the provider accepted (sent or delivered), never every outbound row", () => {
  assert.equal(sentCount({ outbound: 2, sent: 0, failed: 2 }), 0);
  assert.equal(sentCount({ outbound: 5, accepted: 3 }), 3);
  assert.equal(sentCount({ outbound: 5 }), null);
  // the Messaging page in the UI Kit (owner, 20 Dec 2026): its overview tiles
  const page = src("admin/messaging/OverviewTab.jsx");
  assert.doesNotMatch(page, /label="Sent" value=\{num\(o\.(sms|email)\.outbound\)\}/);
  assert.match(page, /label="Sent" value=\{num\(sentCount\(o\.sms\)\)\}/);
  assert.match(page, /label="Sent" value=\{num\(sentCount\(o\.email\)\)\}/);
});

test("Missing routing: with no receptionist it says so, it never claims every receptionist is routed", () => {
  assert.equal(routingEmptyWords({ total: 0, receptionists: 0 }), "No business has an AI receptionist yet.");
  assert.equal(routingEmptyWords({ total: 0, receptionists: 3 }), "All 3 AI receptionists have a transfer and a fallback number.");
  assert.equal(routingEmptyWords({ total: 0, receptionists: 1 }), "The 1 AI receptionist has a transfer and a fallback number.");
  assert.equal(routingEmptyWords({ total: 0 }), "None missing. Checking how many receptionists exist needs the latest Zella Voice update.");
  assert.match(src("admin/aiphone/ReceptionistsView.jsx"), /routingEmptyWords\(d\)/);
});

test("the bell's count: the server's count of open alerts, not the length of a 40 row list", () => {
  assert.equal(bellCount({ count: 57 }, 40), 57);
  assert.equal(bellCount({ count: null }, 12), 12);
  assert.equal(bellCount({ error: { message: "x" } }, 12), 12);
  const bell = src("AdminAlertsBell.jsx");
  assert.match(bell, /count: "exact", head: true/);
  assert.match(bell, /bellCount\(/);
});

test("the bell when the exact count fails: a lower bound or the full list's own count, never a full list's length as exact", () => {
  // counted: exact, whatever the list shows
  assert.deepEqual(alertTotal({ count: 57 }, 40, true), { value: 57, atLeast: false });
  assert.deepEqual(alertTotal({ count: 0 }, 0, false), { value: 0, atLeast: false });
  // not counted, the list came back full (40 of possibly more): only a lower bound
  assert.deepEqual(alertTotal({ error: { message: "x" } }, 40, true), { value: 40, atLeast: true });
  assert.deepEqual(alertTotal({ count: null }, 12, true), { value: 12, atLeast: true });
  assert.deepEqual(alertTotal(undefined, 3, true), { value: 3, atLeast: true });
  // not counted, the list wasn't full: the list is every open alert, so its length is exact
  assert.deepEqual(alertTotal({ error: { message: "x" } }, 12, false), { value: 12, atLeast: false });
  const bell = src("AdminAlertsBell.jsx");
  assert.match(bell, /exact count unavailable/);
  assert.match(bell, /alertTotal\(/);
});

test("the bell's badge and the tab keep a lower bound: never an exact looking number, never silence for an unknown count", () => {
  assert.equal(countBadge({ value: 3, atLeast: false }), "3");
  assert.equal(countBadge({ value: 12, atLeast: false }), "9+");
  assert.equal(countBadge({ value: 0, atLeast: false }), "");
  assert.equal(countBadge({ value: 3, atLeast: true }), "3+");
  assert.equal(countBadge({ value: 12, atLeast: true }), "9+");
  assert.equal(countBadge({ value: 0, atLeast: true }), "?");   // a full list with no loud alerts: older ones may exist
  const bell = src("AdminAlertsBell.jsx");
  assert.match(bell, /tabCount\(countBadge\(/);
  assert.match(bell, /\{badge\}/);
  assert.match(bell, /count unavailable/);
});

test("the bell's panel: calm only when the list and all three counts are zero; a count above zero beside an empty list is 'updating'", () => {
  const zero = { count: 0 }, one = { count: 1 }, failed = { error: { message: "x" } };
  const st = (shown, counts, extra = {}) => bellPanelState({ loaded: true, loadFailed: false, shown, counts, ...extra });
  assert.equal(bellPanelState({ loaded: false, loadFailed: false, shown: 0, counts: null }), "loading");
  assert.equal(st(2, null), "list");   // the list shows without waiting for the counts
  assert.equal(st(0, { all: zero, loud: zero, urgent: zero }), "calm");
  // the list and the all count were read before an urgent alert opened; the urgent count saw it
  assert.equal(st(0, { all: zero, loud: one, urgent: one }), "updating");
  assert.equal(st(0, { all: one, loud: zero, urgent: zero }), "updating");
  assert.equal(st(0, { all: zero, loud: zero, urgent: one }), "updating");
  assert.equal(st(0, null), "checking");   // counts still on their way: not calm yet
  assert.equal(st(0, { all: zero, loud: zero, urgent: failed }), "uncounted");   // can't confirm zero: not calm
  assert.equal(st(0, { all: zero, loud: zero, urgent: failed }, { loadFailed: true }), "failed");
  assert.equal(bellPanelState({ loaded: false, loadFailed: true, shown: 0, counts: null }), "failed");
  const bell = src("AdminAlertsBell.jsx");
  assert.match(bell, /bellPanelState\(/);
  assert.match(bell, /Updating the list/);
});

test("the bell's re-reads after 'updating' stop at three, even when each re-read passes through 'checking'", () => {
  // the list and the counts keep disagreeing: each re-read starts a new refresh, so the panel says "checking" until
  // that refresh's counts arrive, then "updating" again
  let tries = 0, reloads = 0;
  for (let i = 0; i < 10; i++) {
    for (const panel of ["checking", "updating"]) {
      const r = bellRetry(panel, tries); tries = r.tries; if (r.reload) reloads += 1;
    }
  }
  assert.equal(reloads, 3);
  // "uncounted", "loading" and "failed" keep the count too
  for (const panel of ["uncounted", "loading", "failed"]) assert.deepEqual(bellRetry(panel, 3), { tries: 3, reload: false });
  // a load that agrees resets it
  assert.deepEqual(bellRetry("calm", 3), { tries: 0, reload: false });
  assert.deepEqual(bellRetry("list", 3), { tries: 0, reload: false });
  assert.deepEqual(bellRetry("updating", 0), { tries: 1, reload: true });
  const bell = src("AdminAlertsBell.jsx");
  assert.match(bell, /bellRetry\(panel, retries\.current\)/);
  // the 30 second refresh starts a new round of re-reads
  assert.match(bell, /setInterval\(\(\) => \{ retries\.current = 0; load\(\); \}, 30000\)/);
});

test("the bell shows the list before the counts arrive, and only the latest refresh's counts are used", () => {
  const bell = src("AdminAlertsBell.jsx");
  const load = bell.slice(bell.indexOf("async function load()"), bell.indexOf("useEffect("));
  assert.ok(load.indexOf("setRows(list)") > 0 && load.indexOf("setRows(list)") < load.indexOf("Promise.all"), "setRows comes before the counts are awaited");
  assert.doesNotMatch(load, /await Promise\.all/);
  assert.match(load, /gen !== refresh\.current/);
});

test("the tab title shows the label it is given, a lower bound or an unknown count included", async () => {
  globalThis.document = { title: "Zella Voice" };
  const { tabCount } = await import("../src/liveAlerts.js");
  tabCount("3+"); assert.equal(document.title, "(3+) Zella Voice");
  tabCount("?"); assert.equal(document.title, "(?) Zella Voice");
  tabCount(4); assert.equal(document.title, "(4) Zella Voice");
  tabCount(12); assert.equal(document.title, "(9+) Zella Voice");
  tabCount(""); assert.equal(document.title, "Zella Voice");
  tabCount(0); assert.equal(document.title, "Zella Voice");
  delete globalThis.document;
});
