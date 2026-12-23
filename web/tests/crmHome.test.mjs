// Home's figures (22 Dec 2026, D-359): the days a range covers in the business's own time zone, the comparison, the rows a
// person should handle, the calls by day and the opening hours line. Pure functions; every number comes from its rows.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  attentionRows, callbacksOverdue, callsByDay, comparison, messagesWaiting, nameOr, openNow, openRecords, presetRange, previousRange, rangeBounds, sumCalls, trend, withoutHelp,
} from "../src/home/homeReads.js";

const NY = "America/New_York", LA = "America/Los_Angeles";
const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("ranges are the business's own calendar days", () => {
  assert.deepEqual(presetRange("today", "2026-12-22"), { from: "2026-12-22", to: "2026-12-22" });
  assert.deepEqual(presetRange("28", "2026-12-22"), { from: "2026-11-25", to: "2026-12-22" });
  assert.deepEqual(presetRange("month", "2026-12-22"), { from: "2026-12-01", to: "2026-12-22" });
  assert.deepEqual(presetRange("last-month", "2026-01-05"), { from: "2025-12-01", to: "2025-12-31" }, "over the new year");
  const b = rangeBounds({ from: "2026-12-22", to: "2026-12-22" }, LA);
  assert.deepEqual([b.start.toISOString(), b.end.toISOString()], ["2026-12-22T08:00:00.000Z", "2026-12-23T08:00:00.000Z"], "midnight in the business's zone, not the viewer's");
  // the day the clocks go back is 25 hours long
  const d = rangeBounds({ from: "2026-11-01", to: "2026-11-01" }, NY);
  assert.equal((d.end - d.start) / 3600000, 25);
});

test("one day is compared with the same day last week, more days with as many just before", () => {
  assert.deepEqual(previousRange({ from: "2026-12-22", to: "2026-12-22" }), { from: "2026-12-15", to: "2026-12-15", against: "last week", none: "None last week" });
  assert.deepEqual(previousRange({ from: "2026-12-16", to: "2026-12-22" }), { from: "2026-12-09", to: "2026-12-15", against: "the 7 days before", none: "None in the 7 days before" });
});

test("the change says which way in words, and nothing when there is nothing to compare", () => {
  assert.equal(trend(0, 0), null);
  assert.equal(trend(4, null), null, "the earlier count couldn't be read");
  assert.equal(trend(4, 4).text, "Same as last week");
  assert.equal(trend(3, 0).text, "None last week");
  assert.deepEqual(trend(6, 4), { text: "Up 50% vs last week", tone: "up" });
  assert.deepEqual(trend(6, 4, false), { text: "Up 50% vs last week", tone: "down" }, "more missed calls is worse");
  assert.equal(trend(2, 4, true, { against: "the 7 days before" }).text, "Down 50% vs the 7 days before");
});

test("a day that isn't over is held against the same hours last week, never against a whole day", () => {
  const now = new Date("2026-12-22T19:05:00Z");   // 2:05 PM in New York
  const today = { from: "2026-12-22", to: "2026-12-22" };
  const c = comparison(today, NY, { toNow: true, now });
  assert.deepEqual([c.start.toISOString(), c.end.toISOString(), c.against, c.none], ["2026-12-15T05:00:00.000Z", "2026-12-15T19:05:00.000Z", "this time last week", "None by this time last week"]);
  // bookings are on the calendar for the whole day already, and a day that is over compares whole days
  assert.equal(comparison(today, NY, { now }).end.toISOString(), "2026-12-16T05:00:00.000Z");
  const over = comparison({ from: "2026-12-21", to: "2026-12-21" }, NY, { toNow: true, now });
  assert.deepEqual([over.end.toISOString(), over.against], ["2026-12-15T05:00:00.000Z", "last week"]);
  // seven days ending now: the seven before also stop at the same time of day
  assert.equal(comparison({ from: "2026-12-16", to: "2026-12-22" }, NY, { toNow: true, now }).end.toISOString(), "2026-12-15T19:05:00.000Z");
  const page = read("BusinessToday.jsx");
  for (const id of ["answered", "missed"]) assert.match(page, new RegExp(`<CountStat id="${id}"[^\\n]*toNow`), `${id} counts things as they happen`);
  assert.doesNotMatch(page, /<CountStat id="booked"[^\n]*toNow/);
});

const CALLS = [
  { created_at: "2026-12-22T04:30:00Z", ai_handled: true, status: "completed" },   // 11:30 PM on the 21st in New York
  { created_at: "2026-12-22T15:00:00Z", ai_handled: true, status: "completed" },
  { created_at: "2026-12-22T16:00:00Z", ai_handled: false, status: "missed" },
  { created_at: "2026-12-22T17:00:00Z", ai_handled: false, status: "completed" },
  { created_at: "2026-12-10T17:00:00Z", ai_handled: true, status: "completed" },   // before the range
];
test("calls are counted on the business's own day, every day drawn, none invented", () => {
  const days = callsByDay(CALLS, { from: "2026-12-20", to: "2026-12-22" }, NY);
  assert.deepEqual(days, [
    { date: "2026-12-20", answered: 0, missed: 0, total: 0 }, { date: "2026-12-21", answered: 1, missed: 0, total: 1 }, { date: "2026-12-22", answered: 1, missed: 1, total: 3 },
  ]);
  assert.deepEqual(sumCalls(days), { answered: 2, missed: 1, total: 4 });
});

test("Needs attention: urgent first, plain words, no phone number, and only pages this person can open", () => {
  const input = {
    waiting: [{ id: 1, name: "+1 (555) 555-0142", since: "2026-12-22T15:00:00Z", summary: "Wants a refund" }],
    callbacks: [{ id: 2, customer_id: "c", reason: "missed_call", due_at: "2026-12-22T12:00:00Z" }],
    messages: [{ id: 3, channel: "sms", customer_id: "c", handover_at: "2026-12-22T14:00:00Z" }, { id: 4, channel: "email", customer_id: null, subject: "Gift card" }],
    missed: [{ id: 5, customer_id: null, created_at: "2026-12-22T13:00:00Z" }],
    others: [{ key: "spam", icon: "gpp_maybe", title: "3 calls to review in Spam protection", sub: "x", page: "spam" }],
    who: (id) => (id === "c" ? "Ana Example" : null), reasons: { missed_call: "Missed call" },
  };
  const rows = attentionRows(input);
  assert.deepEqual(rows.map((r) => [r.title, r.word, r.page]), [
    ["A caller asked for a person", "Urgent", "attention"], ["Callback overdue: Ana Example", "Urgent", "callbacks"], ["Text waiting: Ana Example", "Reply", "inbox"],
    ["Email waiting: an unknown contact", "Reply", "inbox"], ["Missed call: unknown caller", "Call back", "calls"], ["3 calls to review in Spam protection", "Review", "spam"],
  ]);
  assert.doesNotMatch(JSON.stringify(rows), /555/);
  const staff = attentionRows({ ...input, can: (p) => !["spam", "calls"].includes(p) });
  assert.equal(staff.some((r) => r.page === "spam"), false);
  assert.equal(staff.find((r) => r.key === "missed-5").page, "callbacks", "without the Calls page a missed call opens Callbacks");
  assert.deepEqual(attentionRows({}), []);
  assert.equal(nameOr("Ana", "x"), "Ana");
  assert.equal(nameOr("555 0142", "x"), "x");
});

test("the menu's counts ask for this business only, with the Callbacks page's and the Inbox's own rules", () => {
  const calls = [];
  const q = new Proxy({}, { get: (_, fn) => (...a) => { calls.push([fn, ...a]); return q; } });
  callbacksOverdue(q, "biz", ["completed", "cancelled"], Date.parse("2026-12-22T15:00:00Z"));
  assert.deepEqual(calls, [["eq", "business_id", "biz"], ["not", "status", "in", "(completed,cancelled,needs_review,escalated)"], ["lt", "due_at", "2026-12-22T14:00:00.000Z"]]);
  calls.length = 0;
  messagesWaiting(q, "biz");
  assert.deepEqual(calls, [["eq", "business_id", "biz"], ["eq", "ai_handled", false], ["not", "handover_at", "is", null], ["neq", "status", "closed"], ["neq", "channel", "call"]]);
  assert.match(read("BusinessCallbacks.jsx"), /return now - due > HOUR \? "overdue" : "now";/, "the page's own rule is still one hour");
  // the Messages page's own rule is the same (web/tests/messages.test.mjs)
  assert.match(read("messages/messageModel.js"), /needsPerson = \(c\) => !c\.ai_handled && Boolean\(c\.handover_at\) && c\.status !== "closed"/);
});

test("answered without help is only said when there were calls", () => {
  assert.equal(withoutHelp(0, 0), null);
  assert.equal(withoutHelp(11, 1), "91%");
});

test("the opening hours line follows the weekly hours, late nights and closures, in the business's zone", () => {
  const hours = [{ weekday: 2, opens: "09:00:00", closes: "19:00:00" }, { weekday: 1, opens: "18:00:00", closes: "02:00:00" }];   // Tuesday; Monday past midnight
  const at = (iso, closures) => openNow(hours, closures, NY, new Date(iso)).replace(/\s?[EP][SD]?T$/, "");
  assert.equal(at("2026-12-22T15:00:00Z"), "Open until 7:00 PM");
  assert.equal(at("2026-12-22T06:00:00Z"), "Open until 2:00 AM", "Monday's late hours");
  assert.equal(at("2026-12-22T12:00:00Z"), "Closed, opens at 9:00 AM");
  assert.equal(at("2026-12-23T15:00:00Z"), "Closed now");
  assert.equal(at("2026-12-22T15:00:00Z", [{ starts_on: "2026-12-22", ends_on: "2026-12-26" }]), "Closed now", "a holiday");
  assert.equal(openNow([], [], NY), null, "no hours set: nothing is claimed");
});

test("Home: one card's failure never hides another, each with words and Try again", () => {
  const cards = read("home/HomeCards.jsx");
  const hook = read("home/useCard.js");
  assert.match(hook, /if \(mine === latest\.current\)/, "an older answer never replaces a newer one");
  for (const card of ["CountStat", "NeedsAttentionCard", "AvaCard", "CallsCard", "ActivityCard"]) {
    const body = cards.slice(cards.indexOf(`export function ${card}(`), cards.indexOf("\n}\n", cards.indexOf(`export function ${card}(`)));
    assert.match(body, /useCard\(/, `${card} reads for itself`);
    assert.match(body, /retry/, `${card} offers Try again`);
  }
  assert.doesNotMatch(cards, /from_number/, "no phone number is even read for these lists");
  const home = read("BusinessToday.jsx");
  assert.match(home, /<SpamRow /);
  assert.match(cards, /\["Texts this period", usedOf\(texts\)\], \["Emails this period", usedOf\(emails\)\]/, "texts and emails stay, beside the minutes");
  assert.doesNotMatch(home, /from_number/);
  assert.match(home, /data-home-setup-slot/, "the Finish setting up place is kept, with nothing in it yet");
});

test("Home never reads the hours or closures tables, which the browser may not: it asks the function every member may use", () => {
  const CARDS = read("home/HomeCards.jsx");
  assert.doesNotMatch(CARDS, /from\("business_(hours|closures)"\)/);
  assert.match(CARDS, /rpc\("zella_business_settings", \{ p_business_id: id \}\)/);
});

// A stand in for the database client that filters the way the real one would.
function fakeClient(tables) {
  return { from(table) {
    let rows = [...tables[table]];
    const q = {
      select: () => q, order: () => q,
      eq: (k, v) => { rows = rows.filter((r) => r[k] === v); return q; },
      in: (k, vs) => { rows = rows.filter((r) => vs.includes(r[k])); return q; },
      is: (k, v) => { rows = rows.filter((r) => (r[k] ?? null) === v); return q; },
      not: (k, op, list) => { assert.equal(op, "in"); const out = JSON.parse(`[${list.slice(1, -1)}]`); rows = rows.filter((r) => !out.includes(r[k])); return q; },
      limit: (n) => { rows = rows.slice(0, n); return q; },
      then: (ok, bad) => Promise.resolve({ data: rows, error: null }).then(ok, bad),
    };
    return q;
  } };
}

test("a record card's list agrees with its count: no type crowds out another, and a closed status is not open", async () => {
  const rec = (type_key, n, status = "open") => ({ id: `${type_key}${n}`, business_id: "b", type_key, status, closed_at: null, archived_at: null });
  const client = fakeClient({
    crm_record_types: [{ business_id: "b", key: "cards", closed_statuses: ["done"] }, { business_id: "b", key: "memberships", closed_statuses: ["ended"] }],
    crm_records: [...Array.from({ length: 14 }, (_, n) => rec("cards", n)), rec("memberships", 1), rec("memberships", 2), rec("memberships", 3, "ended")],
  });
  const { data } = await openRecords(client, "b", ["cards", "memberships"]);
  assert.equal(data.filter((r) => r.type_key === "cards").length, 5);
  assert.deepEqual(data.filter((r) => r.type_key === "memberships").map((r) => r.id), ["memberships1", "memberships2"], "listed even after 14 client cards, without the ended one");
});

test("record types that can't be read fail the cards, never show them empty", async () => {
  const broken = { from: () => { const q = { select: () => q, eq: () => q, in: () => Promise.resolve({ data: null, error: new Error("no") }) }; return q; } };
  await assert.rejects(openRecords(broken, "b", ["cards"]));
});

test("on a phone a booking is a simple row: name first, then the facts on one line, status, and the actions together", () => {
  const today = read("BusinessToday.jsx");
  const row = today.slice(today.indexOf("rows.length && phoneRows"), today.indexOf(") : rows.length ? ("));
  const at = ["{who}", "{facts}", "{status}", "{actions}"].map((x) => row.indexOf(x));
  assert.ok(at.every((n, i) => n > 0 && (i === 0 || n > at[i - 1])), String(at));
  assert.match(row, /size-\[var\(--zella-tap-min\)\]">\{actions\}/);
});
