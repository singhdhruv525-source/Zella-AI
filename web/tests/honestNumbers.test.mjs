// Honest numbers on the admin (ADMIN_GAPS #10; NN-11, UX-1): no answer rate without a completed call, "Sent" counts
// only messages the provider accepted, Missing routing never claims receptionists that don't exist, and the bell's
// count comes from a count query, not a list capped at 40 rows.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ALERT_ACKNOWLEDGE_PERMISSION, alertTotal, answerRateNote, bellHead, bellPanelState, bellRetry, countBadge, bellCount, mayAcknowledgeAlerts, routingEmptyWords, sentCount } from "../src/admin/honestNumbers.js";
import { alertsLeftOutText } from "../src/copy/ticketWords.js";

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
  // the header's words are built by bellHead (honestNumbers.js) from that total: a lower bound still says so
  assert.equal(bellHead(alertTotal({ error: { message: "x" } }, 40, true), 40, 0), "At least 40 open, exact count unavailable");
  assert.match(bell, /bellHead\(total, list\.length, kept\)/);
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

// The header and the notice under it must add up for the reader: the header counts every open alert and says how many are listed, the notice says why
// the rest are not (owner's review of the picture, 25 Dec 2026: "4 open" over "2 ... are not listed" read as if 2 of the 4 were missing)
test("the bell's header counts every open alert and says how many are listed; with none kept back it reads as before", () => {
  const exact = (n) => ({ value: n, atLeast: false });
  // nothing kept from this admin (Support access, or a database before sql/zella_ticket_subjects.sql): the old words
  assert.equal(bellHead(exact(4), 4, 0), "4 open");
  assert.equal(bellHead(exact(57), 40, 0), "57 open, newest 40 shown");
  assert.equal(bellHead(exact(0), 0, 0), "");
  assert.equal(bellHead({ value: 40, atLeast: true }, 40, 0), "At least 40 open, exact count unavailable");
  // two alerts kept back: 4 listed + 2 not listed = 6 open
  assert.equal(bellHead(exact(4), 4, 2), "6 open, 4 listed here");
  assert.equal(bellHead(exact(1), 1, 1), "2 open, 1 listed here");
  assert.equal(bellHead(exact(0), 0, 2), "2 open, none listed here");
  assert.equal(bellHead(exact(50), 40, 2), "52 open, newest 40 of 50 listed here");
  assert.equal(bellHead({ value: 40, atLeast: true }, 40, 2), "At least 42 open, exact count unavailable");
  // the two numbers a reader sees add up to the header's: listed + the notice's count
  for (const [listed, kept] of [[4, 2], [1, 1], [9, 3], [0, 5]]) {
    const head = bellHead(exact(listed), listed, kept), notice = alertsLeftOutText(kept);
    assert.equal(Number(head.match(/^(\d+) open/)[1]), listed + Number(notice.match(/^(\d+) open alert/)[1]), `${head} | ${notice}`);
  }
  // the kept count of this refresh has not come yet: no total is said that might leave some out
  assert.equal(bellHead(exact(4), 4, null), "");
  assert.equal(bellHead(exact(4), 4, undefined), "");
  // anything but a whole number above zero is none kept
  for (const k of [-1, 1.5, "2", NaN]) assert.equal(bellHead(exact(4), 4, k), "4 open");
  const bell = src("AdminAlertsBell.jsx");
  assert.match(bell, /const head = bellHead\(total, list\.length, kept\);/);
  assert.doesNotMatch(bell, /\$\{openTotal\} open/, "the header's words are built in one place");
});

// "Got it" acknowledges an alert, and the database lets only support.manage do that, for every kind of alert. An admin without it was shown the button
// on every alert and refused on pressing it.
test("Got it is offered only to an admin who may acknowledge alerts: support.manage, as the database and the edge function ask", () => {
  assert.equal(ALERT_ACKNOWLEDGE_PERMISSION, "support.manage");
  const canOf = (perms) => (p) => perms.includes(p);
  assert.equal(mayAcknowledgeAlerts(canOf(["support.manage"])), true);
  assert.equal(mayAcknowledgeAlerts(canOf(["businesses.view", "audit.view", "support.manage"])), true);
  assert.equal(mayAcknowledgeAlerts(canOf(["businesses.view", "businesses.manage", "audit.view", "security.view"])), false);
  assert.equal(mayAcknowledgeAlerts(canOf([])), false);
  assert.equal(mayAcknowledgeAlerts(undefined), false, "no permission check: no button (fails closed)");
  assert.equal(mayAcknowledgeAlerts(() => "yes"), false, "only a plain true");
  // the rule is the database's: one permission for the function, whatever the alert's kind
  const sql = readFileSync(new URL("../../sql/zella_admin_permissions.sql", import.meta.url), "utf8");
  assert.match(sql, /\('public\.zella_admin_acknowledge_alert\(uuid\)', 'support\.manage',/);
  const settings = readFileSync(new URL("../supabase/functions/owner-provision-business/settings.ts", import.meta.url), "utf8");
  assert.match(settings, /alert_set: "support\.manage"/);
  const bell = src("AdminAlertsBell.jsx");
  assert.match(bell, /export default function AdminAlertsBell\(\{ onOpenMonitoring, canAcknowledge = false \}\)/, "without being told, no button");
  assert.match(bell, /\{canAcknowledge && <>\{" "\}<button type="button" className="zp-link" disabled=\{busy\} onClick=\{\(\) => acknowledge\(a\)\} title="Acknowledge">Got it<\/button><\/>\}/);
  assert.equal(bell.match(/>Got it</g).length, 1, "the one button, inside the check");
  const shell = src("OwnerDashboard.jsx");
  assert.equal(shell.match(/<AdminAlertsBell /g).length, 2);
  assert.equal(shell.match(/<AdminAlertsBell onOpenMonitoring=\{\(\) => goTo\("Platform operations"\)\} canAcknowledge=\{mayAcknowledgeAlerts\(can\)\} \/>/g).length, 2, "both places the bell is shown");
});
