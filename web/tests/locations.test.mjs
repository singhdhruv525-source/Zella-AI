// The Locations screens' pure rules (approved mock-up MA2, owner decisions LO1 to LO15, AA3, AA6, AA10, AA11): what the
// screens show from what the server sent, never a decision of their own (NN-6, ARC-2, UX-1).
import test from "node:test";
import assert from "node:assert/strict";
import {
  STATE_WORD, stateOf, sortForAction, showLocations, railHint, allowanceView, slotsOf, addMode, zoneWord, zoneAbbr,
  zoneDiffers, settingChip, goLiveView, nextStepView, textingWord, timeText, hoursText, weekRows, todayHours,
  errorWords, zoneMidnight, notLiveTooLong, termsOf, deskLocations, overviewCard, pauseLines, closeBilling, holdLine, cardRows,
} from "../src/business/locations.js";

const loc = (o) => ({ id: o.id ?? o.name, name: o.name, is_main: false, status: "active", time_zone: "America/New_York", numbers: [], changed_settings: [], ...o });

test("state words: one label per state, closed kept apart", () => {
  assert.equal(stateOf(loc({ name: "A", status: "active" })), "live");
  assert.equal(stateOf(loc({ name: "A", status: "setting_up" })), "setup");
  assert.equal(stateOf(loc({ name: "A", status: "paused" })), "paused");
  assert.equal(stateOf(loc({ name: "A", status: "closed" })), "closed");
  assert.equal(stateOf(loc({ name: "A", status: "something_new" })), "unknown");
  assert.deepEqual(STATE_WORD, { live: "Live", setup: "Setting up", need: "Needs you", paused: "Paused", closed: "Closed", unknown: "Not known" });
});

test("cards sort by what needs action first, keeping the server's order inside a group", () => {
  const list = [loc({ name: "Main", is_main: true }), loc({ name: "Bayview" }), loc({ name: "Westside", status: "setting_up" }),
    loc({ name: "Old", status: "paused" }), loc({ name: "Gone", status: "closed" })];
  assert.deepEqual(sortForAction(list).map((l) => l.name), ["Westside", "Main", "Bayview", "Old"]);
  assert.deepEqual(sortForAction([]), []);
  assert.deepEqual(sortForAction(null), []);
});

test("the Locations section shows only when the server says the business can have more than one (REQ-LOC-01, Core shows nothing)", () => {
  assert.equal(showLocations(null, null), false, "nothing read: no item, never a guess");
  assert.equal(showLocations({ feature_on: true, most: 1 }, { all_locations: 1 }), false, "Core");
  assert.equal(showLocations({ feature_on: false, most: null }, { all_locations: 1 }), false, "switch off");
  assert.equal(showLocations({ feature_on: true, most: 3 }, { all_locations: 1 }), true, "Nova, pilot");
  assert.equal(showLocations({ feature_on: true, most: null }, null), true, "Apex, no limit");
  assert.equal(showLocations({ feature_on: false, most: 1 }, { all_locations: 2 }), true, "two already: always shown");
  assert.equal(showLocations(null, { all_locations: 3 }), true);
});

test("rail hint only from what the server sent", () => {
  assert.equal(railHint(null, null), null);
  const al = { included: 3, most: null, used: 3 };
  assert.deepEqual(railHint(al, [loc({ name: "A", is_main: true }), loc({ name: "B", status: "setting_up" })]), { text: "1 not live", tone: "warn" });
  assert.deepEqual(railHint(al, [loc({ name: "A", is_main: true }), loc({ name: "B" })]), null);
  assert.deepEqual(railHint({ included: 1, most: 3, used: 1 }, [loc({ name: "A", is_main: true })]), { text: "1 of 3", tone: "quiet" });
  assert.deepEqual(railHint({ included: 3, most: null, used: 1 }, [loc({ name: "A", is_main: true })]), { text: "1 of 3", tone: "quiet" });
});

test("allowance in words, from the server's numbers", () => {
  const apex = { tier: "apex", included: 3, extras_allowed: true, extra_price_cents: 3900, extra_max: null, most: null, used: 3, currency: "USD" };
  assert.deepEqual(allowanceView(apex), { plan: "Apex", value: "3 of 3", note: "Apex includes 3, more at $39 a month each",
    strip: "3 used of 3 included. More at $39 a month each.", extra: 0 });
  assert.deepEqual(allowanceView({ ...apex, used: 4 }).note, "1 extra at $39 a month");
  assert.equal(allowanceView({ ...apex, used: 4 }).strip, "3 used of 3 included, 1 extra. More at $39 a month each.");
  const nova = { tier: "nova", included: 1, extras_allowed: true, extra_price_cents: 3900, extra_max: 2, most: 3, used: 1, currency: "USD" };
  assert.equal(allowanceView(nova).note, "Nova includes 1, up to 3");
  assert.equal(allowanceView(nova).strip, "1 used of 1 included. Up to 2 more at $39 a month each.");
  const core = { tier: "core", included: 1, extras_allowed: false, most: 1, used: 1, currency: "USD" };
  assert.equal(allowanceView(core).note, "Core includes 1");
  assert.equal(allowanceView(core).strip, "1 used of 1 included.");
  assert.equal(allowanceView(null), null);
});

test("allowance slots: used, extra, free, then the more slot", () => {
  assert.deepEqual(slotsOf({ included: 3, used: 2, extras_allowed: true, extra_price_cents: 3900, most: null, currency: "USD" }),
    { slots: ["used", "used", "free"], more: "+ $39" });
  assert.deepEqual(slotsOf({ included: 3, used: 4, extras_allowed: true, extra_price_cents: 3900, most: null, currency: "USD" }),
    { slots: ["used", "used", "used", "extra"], more: "+ $39" });
  assert.deepEqual(slotsOf({ included: 1, used: 1, extras_allowed: true, extra_price_cents: 3900, most: 3, currency: "USD" }),
    { slots: ["used", "free", "free"], more: null });
  assert.deepEqual(slotsOf({ included: 1, used: 1, extras_allowed: false, most: 1 }), { slots: ["used"], more: null });
});

test("Add location follows the server's next and the role (AA3, LO9); hidden is still refused by the server", () => {
  assert.deepEqual(addMode(null, true), { mode: "unknown", text: "" });
  assert.equal(addMode({ next: "included" }, true).mode, "included");
  assert.equal(addMode({ next: "paid" }, true).mode, "paid");
  assert.match(addMode({ next: "limit_reached", tier: "nova", most: 3 }, true).text, /^Nova allows up to 3 locations\. A bigger plan is set on Billing\.$/);
  assert.match(addMode({ next: "not_enabled" }, true).text, /isn't switched on for this business/);
  assert.match(addMode({ next: "included" }, false).text, /^Your admin role doesn't allow adding a location\.$/);
});

test("zones: a word, an abbreviation, and only shown when it differs from Main's", () => {
  assert.equal(zoneWord("America/Chicago"), "Central time");
  assert.equal(zoneWord("America/New_York"), "Eastern time");
  assert.equal(zoneWord("America/Denver"), "Mountain time");
  assert.equal(zoneWord("America/Los_Angeles"), "Pacific time");
  assert.equal(zoneWord(null), "");
  assert.equal(zoneAbbr("America/Chicago"), "CT");
  assert.equal(zoneAbbr("America/New_York"), "ET");
  assert.equal(zoneDiffers("America/Chicago", "America/New_York"), true);
  assert.equal(zoneDiffers("America/New_York", "America/New_York"), false);
  assert.equal(zoneDiffers("America/Detroit", "America/New_York"), false, "same zone, another city");
  assert.equal(zoneDiffers(null, "America/New_York"), false);
});

test("each setting says Same as the business or Changed here (AA10)", () => {
  assert.deepEqual(settingChip("same_as_business"), { text: "Same as the business", changed: false });
  assert.deepEqual(settingChip("changed_here"), { text: "Changed here", changed: true });
  assert.equal(settingChip(undefined), null);
});

test("go-live steps in the server's order with a word each (SUP-4, AA6, LO7)", () => {
  const st = { uses_business_checklist: false, done: 4, total: 10, ready: false, next: "texting", test_calls_on: false, steps: [
    { step: "number", blocking: true, state: "done" }, { step: "hours", blocking: true, state: "done" },
    { step: "transfers", blocking: true, state: "done" }, { step: "greeting", blocking: true, state: "done" },
    { step: "texting", blocking: true, state: "to_do", detail: "not_started" }, { step: "services", blocking: true, state: "to_do" },
    { step: "knowledge", blocking: true, state: "to_do" }, { step: "staff", blocking: false, state: "warning", count: 0 },
    { step: "test_call", blocking: true, state: "to_do", detail: "none" }, { step: "owner_signoff", blocking: true, state: "to_do" }] };
  const v = goLiveView(st);
  assert.equal(v.label, "4 of 10 done");
  assert.deepEqual(v.steps.map((s) => [s.label, s.word, s.tone]), [
    ["Number", "Done", "done"], ["Hours", "Done", "done"], ["Transfers", "Done", "done"], ["Greeting", "Done", "done"],
    ["Texting", "Next", "next"], ["Services offered", "To do", "todo"], ["Location knowledge", "To do", "todo"],
    ["Staff", "Warning", "warn"], ["Test call", "Blocked, switch off", "blocked"], ["Owner sign off", "To do", "todo"]]);
  assert.equal(goLiveView({ uses_business_checklist: true }).main, true);
  assert.equal(goLiveView(null), null);
  const on = goLiveView({ ...st, test_calls_on: true });
  assert.equal(on.steps[8].word, "To do");
});

test("next step in words, with an action only where a backend function exists", () => {
  const ctx = { name: "Westside", number: "+15555550161", testCallsOn: false };
  assert.equal(nextStepView({ next: "texting", ready: false }, ctx).title, "Texting isn't approved for this number yet");
  assert.equal(nextStepView({ next: "test_call", ready: false }, ctx).action, null);
  assert.match(nextStepView({ next: "test_call", ready: false }, ctx).body, /Setup test calls/);
  assert.equal(nextStepView({ next: "test_call", ready: false }, { ...ctx, testCallsOn: true }).action, "test_call");
  assert.equal(nextStepView({ next: "owner_signoff", ready: false }, ctx).action, null);
  assert.equal(nextStepView({ next: null, ready: true }, ctx).action, "go_live");
  assert.equal(nextStepView({ next: "number", ready: false }, { ...ctx, number: null }).title, "Westside has no number yet");
  // a number that is there but not active: the card says so, matching the hero (UX-1)
  const inactive = nextStepView({ next: "number", ready: false }, { ...ctx, numberActive: false });
  assert.equal(inactive.title, "Westside's number isn't active yet");
  assert.match(inactive.body, /^\(555\) 555 0161 is assigned to Westside but isn't active, so it can't take calls yet\./);
  assert.equal(inactive.action, "phone");
  assert.equal(nextStepView({ next: "knowledge", ready: false }, ctx).action, "knowledge");
});

test("texting state words (LO12)", () => {
  assert.equal(textingWord({ state: "done", detail: "approved" }), "Texting approved");
  assert.equal(textingWord({ state: "to_do", detail: "not_started" }), "Not on the business's texting registration yet");
  assert.equal(textingWord({ state: "to_do", detail: "pending" }), "Waiting for the carrier");
  assert.equal(textingWord({ state: "to_do", detail: "not_recorded" }), "Not recorded yet");
  assert.equal(textingWord(null), "");
});

test("hours: 12 hour times, Monday first, today in the location's own zone", () => {
  assert.equal(timeText("08:00"), "8:00 AM");
  assert.equal(timeText("17:30"), "5:30 PM");
  assert.equal(timeText("12:00"), "12:00 PM");
  assert.equal(timeText("00:15"), "12:15 AM");
  const hours = [{ weekday: 1, opens: "08:00", closes: "17:00" }, { weekday: 3, opens: "08:00", closes: "12:00" }, { weekday: 3, opens: "13:00", closes: "17:00" }];
  assert.equal(hoursText(hours, 3), "8:00 AM to 12:00 PM and 1:00 PM to 5:00 PM");
  assert.equal(hoursText(hours, 0), "Closed");
  const rows = weekRows(hours, "CT");
  assert.deepEqual(rows.map((r) => r.day), ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]);
  assert.equal(rows[0].text, "8:00 AM to 5:00 PM CT");
  assert.equal(rows[1].text, "Closed");
  // Wednesday 2 Dec 2026, 10:12 AM Eastern = 15:12 UTC; 1:00 AM Thursday in Tokyo
  const now = Date.UTC(2026, 11, 2, 15, 12);
  assert.equal(todayHours(hours, "America/New_York", now), "Today 8:00 AM to 12:00 PM and 1:00 PM to 5:00 PM");
  assert.equal(todayHours(hours, "Asia/Tokyo", now), "Closed today");
  assert.equal(todayHours(null, "America/New_York", now), "");
});

test("refusals in plain words, always saying nothing changed (UX-10, DB-12)", () => {
  assert.equal(errorWords("LOCATION_LIMIT_REACHED"), "The plan allows no more locations. Nothing was changed.");
  assert.equal(errorWords("PAID_LOCATION_NEEDS_OWNER"), "A paid extra location needs the business's owner. Nothing was changed.");
  assert.equal(errorWords("FUTURE_BOOKINGS", { appointments: "appointments" }), "It still has future appointments. Move or cancel them first. Nothing was changed.");
  assert.equal(errorWords("CONFIRM_NAME_MISMATCH"), "The name you typed doesn't match. Nothing was changed.");
  assert.equal(errorWords("SOMETHING_ELSE"), "That didn't work (code SOMETHING_ELSE). Nothing was changed.");
  assert.equal(errorWords(""), "That didn't work. Nothing was changed.");
  assert.match(errorWords("network"), /Couldn't reach the server/);
});

test("a lost answer is never described as nothing changed (UX-2, NN-11)", () => {
  // the change may have been saved before the answer was lost: say it can't be confirmed and to refresh first
  assert.doesNotMatch(errorWords("network"), /Nothing was changed/);
  assert.match(errorWords("network"), /can't confirm/);
  assert.match(errorWords("network"), /Refresh/);
  assert.doesNotMatch(errorWords("Failed to fetch"), /Nothing was changed/);
});

test("Central Indiana zones read as Central time, the rest of Indiana as Eastern", () => {
  assert.equal(zoneWord("America/Indiana/Knox"), "Central time");
  assert.equal(zoneWord("America/Indiana/Tell_City"), "Central time");
  assert.equal(zoneWord("America/Indiana/Indianapolis"), "Eastern time");
  assert.equal(zoneDiffers("America/Indiana/Knox", "America/New_York"), true);
  assert.equal(zoneDiffers("America/Indiana/Indianapolis", "America/New_York"), false);
});

test("not live too long means 7 days (D3)", () => {
  const now = Date.UTC(2026, 11, 2, 15, 0);
  const day = 86400000;
  const list = [loc({ name: "Fresh", status: "setting_up", created_at: new Date(now - 2 * day).toISOString() }),
    loc({ name: "Old", status: "setting_up", created_at: new Date(now - 9 * day).toISOString() }),
    loc({ name: "Edge", status: "setting_up", created_at: new Date(now - 7 * day - 1000).toISOString() }),
    loc({ name: "Live", status: "active", created_at: new Date(now - 30 * day).toISOString() })];
  assert.deepEqual(notLiveTooLong(list, now).map((x) => [x.name, x.days]), [["Old", 9], ["Edge", 7]]);
});

test("industry words for clients and appointments (BIZ-10)", () => {
  const term = (k) => ({ customers: "Clients", appointments: "Appointments", appointment: "Appointment" }[k] ?? k);
  assert.deepEqual(termsOf(term), { customers: "clients", appointments: "appointments", appointment: "appointment" });
  assert.deepEqual(termsOf(null), { customers: "customers", appointments: "appointments", appointment: "appointment" });
});

test("desk row and preview words only for a business with 2 or more", () => {
  const list = { all_locations: 3, items: [loc({ name: "Main", is_main: true }), loc({ name: "B" }), loc({ name: "W", status: "setting_up" })] };
  assert.deepEqual(deskLocations(list), { count: 3, notLive: 1, countText: "3 locations", statusText: "Live, 1 location not live" });
  assert.equal(deskLocations({ all_locations: 1, items: [loc({ name: "Main", is_main: true })] }), null);
  assert.equal(deskLocations(null), null);
});

test("a paused location counts as not live on the desk, and still counts as a location", () => {
  const list = { all_locations: 2, items: [loc({ name: "Main", is_main: true }), loc({ name: "Old", status: "paused" })] };
  assert.deepEqual(deskLocations(list), { count: 2, notLive: 1, countText: "2 locations", statusText: "Live, 1 location not live" });
});

test("platform Overview card from the pilot business's list", () => {
  const now = Date.UTC(2026, 11, 2, 15, 0);
  const list = { all_locations: 4, items: [loc({ name: "Main", is_main: true }), loc({ name: "B" }),
    loc({ name: "W", status: "setting_up", created_at: new Date(now - 9 * 86400000).toISOString() }), loc({ name: "Gone", status: "closed" })] };
  const c = overviewCard({ business_name: "Harbor Hair Studio", business_id: "b1" }, list, now);
  assert.equal(c.several, 1);
  assert.equal(c.live, "2 of 3");
  assert.equal(c.tooLong, 1);
  assert.deepEqual(c.rows, [{ title: "W, Harbor Hair Studio", days: "9 days", id: "W", businessId: "b1" }]);
  assert.equal(overviewCard({ business_id: "b1" }, { all_locations: 1, items: [loc({ name: "Main", is_main: true })] }, now), null);
  assert.equal(overviewCard(null, null, now), null);
});

test("pause, close billing and number hold lines", () => {
  const t = { appointments: "appointments" };
  assert.deepEqual(pauseLines("Bayview", t, { tier: "apex", included: 3 }, false), {
    yes: ["Calls are still answered: callers hear Bayview is closed for now and can leave a message.", "Future appointments stay, and their reminders still go out."],
    no: ["No new appointments at Bayview."], counts: "Bayview still counts as one of the 3 locations Apex includes." });
  // a paid extra location is never called included; when the server doesn't say which it is, neither is claimed
  assert.equal(pauseLines("Bayview", t, { tier: "apex", included: 3 }, true).counts, "Bayview still counts as a paid extra location while it's paused.");
  assert.equal(pauseLines("Bayview", t, { tier: "apex", included: 3 }).counts, "Bayview still counts toward the business's locations while it's paused.");
  assert.equal(closeBilling({}, "Bayview", { tier: "apex", included: 3 }), "If Bayview is a paid extra location, its charge stops at the end of this billing period. If it's included, the bill doesn't change.");
  assert.equal(closeBilling({ is_extra: false }, "Bayview", { tier: "apex", included: 3 }), "Bayview is one of the 3 locations Apex includes. The bill doesn't change.");
  assert.equal(closeBilling({ is_extra: true }, "Bayview", { tier: "apex", included: 3 }), "The extra location charge stops at the end of this billing period.");
  assert.equal(holdLine({ status: "held", e164: "+15555550177", held_until: "2026-12-20T15:00:00Z" }), "Number (555) 555 0177 held until Dec 20, then the owner chooses to keep, move or release it.");
  assert.equal(holdLine({ status: "decision_due", e164: "+15555550177", held_until: "2026-12-20T15:00:00Z" }), "Number (555) 555 0177: the 30 days are over. The owner chooses to keep, move or release it.");
  assert.equal(holdLine({ status: "kept", e164: "+15555550177" }), "Number (555) 555 0177 kept as an extra number.");
});

test("a card's rows come from the server; a failed read says Couldn't load, never 0 (UX-1)", () => {
  const rows = cardRows({ loc: loc({ name: "W", status: "setting_up" }), goLive: null, goLiveError: true, card: null, cardError: true, mainTz: "America/New_York" });
  assert.deepEqual(rows.map((r) => [r.label, r.text]), [["Today", "Couldn't load"], ["Staff", "Couldn't load"], ["Go live", "Couldn't load"], ["Waiting", "Couldn't load"]]);
  const st = { done: 4, total: 10, next: "number", steps: [{ step: "number", blocking: true, state: "to_do" }, { step: "texting", blocking: true, state: "to_do", detail: "not_started" }] };
  const card = { open_now: { open: false, reason: "closed_hours", next_open: "2026-12-02T16:00:00Z", time_zone: "America/Chicago", local_time: "2026-12-02T08:30" },
    staff: { staff: 0, bookable: 0 }, waiting: { callbacks_due: 0, calls_need_person: 0, overdue: 0 } };
  const w = cardRows({ loc: loc({ name: "W", status: "setting_up", time_zone: "America/Chicago" }), goLive: st, card, mainTz: "America/New_York" });
  assert.deepEqual(w.map((r) => [r.label, r.text]), [["Today", "Closed now, opens 10:00 AM CT"], ["Staff", "No one can be booked here yet"],
    ["Go live", "4 of 10 done, next: number"], ["Waiting", "Nothing waiting"], ["Texting", "Not on the business's texting registration yet"]]);
  const live = cardRows({ loc: loc({ name: "B" }), goLive: st, card: { waiting: { callbacks_due: 2, calls_need_person: 1, overdue: 1 } }, mainTz: "America/New_York" });
  assert.equal(live.find((r) => r.label === "Go live").text, "4 of 10 done", "a live location shows no next");
  assert.ok(live.find((r) => r.label === "Go live").bar.every((x) => x.tone !== "next"));
  assert.deepEqual(live.find((r) => r.label === "Waiting"), { label: "Waiting", text: "2 callbacks due, 1 call needs a person, 1 overdue", tone: "hot", small: "" });
});

// ---- the backend's screen reads (sql/zella_location_screens.sql, zella_location_close_choices.sql, zella_location_numbers.sql)
import { openNowView, waitingView, staffView, callsView, numberModeWord, historyRow, clashWord, sortCards, closeTiles, numberNext } from "../src/business/locations.js";

test("open now in words, on the location's own clock, with its zone only when it differs (AA21, D1)", () => {
  assert.deepEqual(openNowView({ open: true, reason: "open", closes_at: "2026-12-02T22:00:00Z", time_zone: "America/New_York", today_hours: [{ opens: "08:00", closes: "17:00" }] }, ""),
    { value: "Open", note: "Open now, closes 5:00 PM", open: true });
  assert.deepEqual(openNowView({ open: false, reason: "closed_hours", next_open: "2026-12-03T16:00:00Z", time_zone: "America/Chicago", local_time: "2026-12-02T19:30", today_hours: [] }, "CT"),
    { value: "Closed", note: "Closed now, opens 10:00 AM CT tomorrow", open: false });
  assert.equal(openNowView({ open: false, reason: "closed_hours", next_open: "2026-12-02T16:00:00Z", time_zone: "America/Chicago", local_time: "2026-12-02T08:30" }, "CT").note, "Closed now, opens 10:00 AM CT");
  assert.equal(openNowView({ open: false, reason: "closed_day", label: "Holiday", time_zone: "America/New_York", local_time: "2026-12-25T10:00" }, "").note, "Closed today (Holiday)");
  assert.equal(openNowView({ open: false, reason: "paused", time_zone: "America/New_York" }, "").value, "Paused");
  assert.equal(openNowView({ open: true, reason: "no_hours_set", time_zone: "America/New_York" }, "").note, "No hours set, so it counts as open");
  assert.equal(openNowView(null, ""), null);
});

test("waiting counts only, overdue called out, and rows with no location said so (UX-1, PRV-7)", () => {
  assert.deepEqual(waitingView({ callbacks_due: 2, calls_need_person: 1, overdue: 1, unassigned_counted_as_main: 0 }),
    { total: 3, text: "2 callbacks due, 1 call needs a person", overdue: 1, overdueText: "1 overdue", backfill: "" });
  assert.equal(waitingView({ callbacks_due: 0, calls_need_person: 0, overdue: 0 }).text, "Nothing waiting");
  assert.equal(waitingView({ callbacks_due: 3, calls_need_person: 2, overdue: 0, unassigned_counted_as_main: 1 }).backfill,
    "Includes 1 with no location yet, counted for Main until older records are sorted by location.");
  assert.equal(waitingView(null), null);
});

test("staff and calls today", () => {
  assert.deepEqual(staffView({ staff: 6, bookable: 5, staff_only_here: 2, members_only_here: 1 }), { value: 6, text: "6 staff, 5 can be booked", note: "5 can be booked", onlyHere: 3 });
  assert.equal(staffView({ staff: 0, bookable: 0 }).text, "No one can be booked here yet");
  assert.deepEqual(callsView({ today: 9, same_day_last_week: 7, time_zone: "America/New_York", compared_until: "10:41" }, Date.UTC(2026, 11, 2, 15, 41)),
    { value: 9, note: "7 last Wednesday by 10:41 AM" });
});

test("cards: overdue work first among live ones (mock-up order)", () => {
  const list = [loc({ id: "m", name: "Main", is_main: true }), loc({ id: "b", name: "Bayview" }), loc({ id: "w", name: "Westside", status: "setting_up" })];
  const cards = { b: { waiting: { overdue: 1 } }, m: { waiting: { overdue: 0 } } };
  assert.deepEqual(sortCards(list, cards).map((l) => l.name), ["Westside", "Bayview", "Main"]);
  assert.deepEqual(sortCards(list, {}).map((l) => l.name), ["Westside", "Main", "Bayview"]);
});

test("number choice words and its next step (COM-11)", () => {
  assert.equal(numberModeWord("forward_unverified"), "Your number, forwarded, not verified yet");
  assert.equal(numberModeWord("forward_verified"), "Your number, forwarded, verified");
  assert.equal(numberModeWord("waiting_for_order"), "New Zella Voice number, waiting for its order");
  assert.equal(numberModeWord("ordered"), "New Zella Voice number, ordered, waiting for approval");
  assert.equal(numberModeWord("assigned"), "New Zella Voice number");
  assert.equal(numberModeWord(undefined), "");
  assert.equal(numberNext("forward_unverified", { name: "Westside", number: "+15555550161", testCallsOn: false }).title, "Forwarding isn't verified yet");
  assert.equal(numberNext("forward_unverified", { name: "Westside", number: "+15555550161", testCallsOn: true }).action, "test_call");
  assert.equal(numberNext("waiting_for_order", { name: "Westside" }).action, "order");
  assert.equal(numberNext(undefined, { name: "Westside" }).action, "choose");
});

test("history rows: what, when in the location's zone, who and why", () => {
  const r = historyRow({ at: "2026-12-01T21:20:00Z", action: "location.setting_changed", by_name: "Sam Okafor", by: "platform", reason: "Owner asked by phone", after: { key: "transfers" } }, "America/Chicago", "CT");
  assert.deepEqual(r, { title: "Changed a setting for one location: transfers", meta: "Dec 1, 3:20 PM CT. Sam Okafor, Zella Voice team. Reason: Owner asked by phone." });
  assert.equal(historyRow({ at: "2026-12-01T21:20:00Z", action: "location.resumed", by: "schedule" }, "America/New_York", "").meta, "Dec 1, 4:20 PM. On its scheduled date.");
});

test("why a booking can't move, and the close flow's tiles", () => {
  assert.equal(clashWord("target_closed_then", "Main"), "Main is closed then");
  assert.equal(clashWord("staff_not_at_target", "Main"), "Its staff member doesn't work at Main");
  assert.equal(clashWord("resource_at_another_location", "Main"), "Its room or chair belongs to another location");
  const t = closeTiles({ bookings: [{ fits: true }, { fits: false }], open_callbacks: 3 }, { staff_only_here: 2, members_only_here: 1 }, 1);
  assert.deepEqual(t, { future: 2, fits: 1, clashes: 1, callbacks: 3, peopleOnly: 3, numbers: 1 });
  assert.deepEqual(closeTiles(null, null, 1), { future: null, fits: null, clashes: null, callbacks: null, peopleOnly: null, numbers: 1 });
});

test("a pause date resumes at midnight in the location's own time zone, whatever the browser's zone", () => {
  assert.equal(zoneMidnight("2026-12-20", "America/Chicago"), "2026-12-20T06:00:00.000Z");
  assert.equal(zoneMidnight("2026-07-04", "America/New_York"), "2026-07-04T04:00:00.000Z", "daylight saving time");
  assert.equal(zoneMidnight("2026-12-20", "Pacific/Honolulu"), "2026-12-20T10:00:00.000Z");
  assert.equal(zoneMidnight("2026-03-08", "America/New_York"), "2026-03-08T05:00:00.000Z", "the day clocks change, before 2 AM");
  assert.equal(zoneMidnight("", "America/Chicago"), null);
  assert.equal(zoneMidnight("not a date", "America/Chicago"), null);
});

// PR 184 review: truthful outcomes on the Locations screens (UX-1, UX-2, UX-10, NN-11)
import { outcomeUnknown, readErrorWords, moveResultWords, addResultOf, slotNote, resumeDay, collectPages, historyCursor, historyArgs, failTitle, partialStopWords, addUnknownWords, previewKey, teamGate, numberRoute, pilotAfterPilotFail, overviewView, readChecked, addGate, addGuardText, locConfirmError, locConfirmTitle, requestsNotice, pilotAfterAnswer, afterTeamSave, itemsOrNull } from "../src/business/locations.js";

test("a lost reply is an unknown outcome; a failed read says nothing about saving", () => {
  for (const c of ["network", "Failed to fetch", "timed out"]) assert.equal(outcomeUnknown(c), true);
  assert.equal(outcomeUnknown("NOT_ALLOWED"), false);
  assert.equal(readErrorWords("network"), "Couldn't reach the server. Check your connection and try again.");
  assert.equal(readErrorWords("NOT_ALLOWED"), errorWords("NOT_ALLOWED"));
});

test("a paused location's resume day is on the location's own clock", () => {
  // 05:00 UTC on Dec 4 is midnight Dec 4 in New York and still Dec 3 in Los Angeles
  assert.equal(resumeDay("2026-12-04T05:00:00Z", "America/New_York"), "Dec 4");
  assert.equal(resumeDay("2026-12-04T05:00:00Z", "America/Los_Angeles"), "Dec 3");
  assert.equal(openNowView({ open: false, reason: "paused", next_open: "2026-12-04T05:00:00Z", time_zone: "America/New_York" }, "").note, "Paused, resumes Dec 4");
  assert.equal(resumeDay("not a date", "America/New_York"), "");
});

test("the move result comes from the server's counts, not the preview", () => {
  const t = { appointments: "appointments" };
  assert.equal(moveResultWords({ moved: 3, cancelled: 1, left: 0, callbacks_moved: 2, drafts: 0 }, { toName: "Bayview", terms: t }),
    "3 appointments moved to Bayview, 1 canceled. 2 open callbacks moved.");
  assert.equal(moveResultWords({ moved: 1, cancelled: 0, left: 2, callbacks_moved: 0, drafts: 1 }, { toName: "Bayview", terms: t }),
    "1 appointment moved to Bayview. 2 left in place. 1 message is a draft for a person to approve.");
  assert.equal(moveResultWords(null, { toName: "Bayview", terms: t }), "The move to Bayview isn't confirmed. Its result didn't come back, so the list below is read again.");
});

test("Add location reports added or sent only when the server says so", () => {
  assert.deepEqual(addResultOf({ result: "added", number: { status: "waiting_for_order" } }), { ok: true, requested: false, number: { status: "waiting_for_order" } });
  assert.deepEqual(addResultOf({ result: "requested" }), { ok: true, requested: true, number: undefined });
  assert.equal(addResultOf(null).ok, false);
  assert.equal(addResultOf({ result: "something" }).ok, false);
});

test("the receipt's slots use each location's own billing, never its place in the list", () => {
  assert.equal(slotNote({ is_extra: true }, "$49"), "Paid, $49 a month");
  assert.equal(slotNote({ is_extra: false }, "$49"), "Included");
  assert.equal(slotNote({}, "$49"), "In use");
});

test("a location in a state the screens don't know isn't counted as live on the desk", () => {
  const list = { items: [loc({ name: "Main", is_main: true }), loc({ name: "P", status: "paused" }), loc({ name: "X", status: "odd" }), loc({ name: "Gone", status: "closed" })] };
  assert.deepEqual(deskLocations(list), { count: 3, notLive: 2, countText: "3 locations", statusText: "Live, 2 locations not live" });
});

test("the list reads every page, and a missing answer is a failed read, never an empty list", async () => {
  const all = Array.from({ length: 230 }, (_, k) => ({ id: `l${k}` }));
  const calls = [];
  const page = async (limit, offset) => { calls.push([limit, offset]); return { business_id: "b", total: all.length, all_locations: all.length, items: all.slice(offset, offset + limit) }; };
  const r = await collectPages(page);
  assert.equal(r.items.length, 230);
  assert.equal(r.total, 230);
  assert.deepEqual(calls, [[100, 0], [100, 100], [100, 200]]);
  await assert.rejects(collectPages(async () => null), { code: "BAD_RESPONSE" });
  await assert.rejects(collectPages(async () => ({ total: 0 })), { code: "BAD_RESPONSE" });
  assert.deepEqual((await collectPages(async () => ({ total: 0, items: [] }))).items, []);
});

test("History pages back with both parts of the server's cursor, so rows at the same moment are never skipped or repeated", () => {
  const at = "2026-11-20T15:00:00Z";
  assert.deepEqual(historyCursor({ items: [{}], next_before: at, next_before_id: "a1" }), { before: at, beforeId: "a1" });
  assert.equal(historyCursor({ items: [], next_before: null, next_before_id: null }), null);
  assert.equal(historyCursor(null), null);
  // an older server without the id still pages by time alone
  assert.deepEqual(historyCursor({ next_before: at }), { before: at, beforeId: null });
  assert.deepEqual(historyArgs("L1", null), { p_location: "L1", p_limit: 10, p_before: null, p_before_id: null });
  assert.deepEqual(historyArgs("L1", { before: at, beforeId: "a1" }), { p_location: "L1", p_limit: 10, p_before: at, p_before_id: "a1" });
});

test("History paging with tied timestamps: every change once, none skipped", () => {
  // a stand in for zella_location_history: newest first by (at, id), the cursor is the last row's (at, id)
  const t1 = "2026-11-20T15:00:00Z", t2 = "2026-11-19T15:00:00Z";
  const rows = [...Array.from({ length: 13 }, (_, k) => ({ at: t1, id: `a${String(k).padStart(2, "0")}` })), { at: t2, id: "b00" }, { at: t2, id: "b01" }]
    .sort((x, y) => (y.at.localeCompare(x.at)) || y.id.localeCompare(x.id));
  const server = ({ p_limit, p_before, p_before_id }) => {
    const older = rows.filter((r) => !p_before || r.at < p_before || (r.at === p_before && p_before_id !== null && r.id < p_before_id));
    const items = older.slice(0, p_limit), last = items[items.length - 1];
    return { items, next_before: older.length > p_limit ? last.at : null, next_before_id: older.length > p_limit ? last.id : null };
  };
  const seen = [];
  let cursor = null, pages = 0;
  do { const r = server(historyArgs("L1", cursor)); seen.push(...r.items.map((x) => x.id)); cursor = historyCursor(r); pages += 1; } while (cursor && pages < 10);
  assert.equal(pages, 2);
  assert.deepEqual(seen, rows.map((r) => r.id));
  assert.equal(new Set(seen).size, rows.length);
});

test("a lost pause reply is titled as not confirmed, never 'Not paused'", () => {
  assert.equal(failTitle("network", "Not paused"), "Not confirmed");
  assert.equal(failTitle("Failed to fetch", "Not sent"), "Not confirmed");
  assert.equal(failTitle("NOT_ACTIVE", "Not paused"), "Not paused");
  assert.doesNotMatch(errorWords("network"), /Nothing was changed|Not paused/);
});

test("a partial staff update whose next reply was lost never says the others weren't saved", () => {
  const refused = partialStopWords(1, 3, "NOT_ALLOWED", {}, "people", "work");
  assert.match(refused, /^Saved where 1 of 3 people work, then this stopped: Your admin role doesn't allow this/);
  assert.match(refused, /The others weren't saved\./);
  const lost = partialStopWords(1, 3, "network", {}, "people", "work");
  assert.match(lost, /^Saved where 1 of 3 people work\./);
  assert.doesNotMatch(lost, /weren't saved|Nothing was changed/);
  assert.match(lost, /may have been saved/);
});

test("Add location: an unknown outcome says whether the list could be checked", () => {
  assert.match(addUnknownWords(true), /may have been added or sent\. The Locations list is refreshed: check it before trying again\./);
  assert.match(addUnknownWords(false), /couldn't be refreshed either/);
  assert.doesNotMatch(addUnknownWords(true) + addUnknownWords(false), /Not sent|Nothing was/);
});

test("the close preview's key holds the location and each read: A to B and back to A never reuses the first A read", () => {
  const a1 = previewKey({ locationId: "L2", to: "A", pick: 0 }), b = previewKey({ locationId: "L2", to: "B", pick: 1 }), a2 = previewKey({ locationId: "L2", to: "A", pick: 2 });
  assert.notEqual(a1, b);
  assert.notEqual(a1, a2);
  // another location closing toward the same destination is another preview
  assert.notEqual(previewKey({ locationId: "L2", to: "A", pick: 0 }), previewKey({ locationId: "L3", to: "A", pick: 0 }));
  // read again after a saved change
  assert.notEqual(previewKey({ locationId: "L2", to: "A", rev: 0 }), previewKey({ locationId: "L2", to: "A", rev: 1 }));
});

test("after a partial team save, Save waits for the team to be read again, and a failed read doesn't claim nothing changed", () => {
  // delayed: the read for the save (tick 1) hasn't answered yet
  assert.deepEqual(teamGate({ tick: 1, readTick: 0, failed: false, savedSome: true }), { canSave: false, note: "Reading the team again", tone: "status" });
  // failed after some were saved
  const f = teamGate({ tick: 1, readTick: 1, failed: true, savedSome: true });
  assert.equal(f.canSave, false);
  assert.doesNotMatch(f.note, /Nothing has changed/);
  assert.match(f.note, /may be out of date/);
  // answered: Save again
  assert.equal(teamGate({ tick: 1, readTick: 1, failed: false, savedSome: true }).canSave, true);
  // a first read that failed, before any save
  assert.match(teamGate({ tick: 0, readTick: 0, failed: true, savedSome: false }).note, /Nothing has changed/);
});

test("the list keeps paging past 10,000 until the total is covered, and a short list is a failed read", async () => {
  const all = Array.from({ length: 10050 }, (_, k) => ({ id: `l${k}` }));
  const page = async (limit, offset) => ({ total: all.length, items: all.slice(offset, offset + limit) });
  assert.equal((await collectPages(page)).items.length, 10050);
  await assert.rejects(collectPages(page, 100, 50), { code: "LIST_TOO_LONG" });
  await assert.rejects(collectPages(async (limit, offset) => ({ total: 500, items: offset < 200 ? all.slice(offset, offset + limit) : [] })), { code: "LIST_INCOMPLETE" });
});

test("the number step goes to numberNext only for the choice states it has words for", () => {
  for (const c of ["forward_unverified", "waiting_for_order", "ordered"]) assert.equal(numberRoute(c, true), "numberNext");
  assert.equal(numberRoute(undefined, false), "numberNext");
  // a chosen number that isn't active yet: "isn't active yet", never "has no number yet"
  assert.equal(numberRoute("assigned", true), "nextStepView");
  assert.equal(numberRoute("forward_verified", true), "nextStepView");
  assert.equal(numberRoute(undefined, true), "nextStepView");
  assert.match(nextStepView({ next: "number" }, { name: "Bayview", number: "+15555550102", numberActive: false }).title, /isn't active yet/);
});

test("the Overview card's clock is the last good snapshot, so Refresh shows a location newly over 7 days", () => {
  const day = 86400000, t0 = Date.UTC(2026, 11, 2, 15, 0);
  const pilot = { business_id: "b1", business_name: "Harbor Hair Studio" };
  const list = { items: [loc({ name: "Main", is_main: true }), loc({ name: "W", status: "setting_up", created_at: new Date(t0 - 6.5 * day).toISOString() })] };
  assert.equal(overviewView({ pilot, list, at: t0, error: "" }, t0).card.tooLong, 0);
  // a refresh a day later: the same list, a newer snapshot
  assert.equal(overviewView({ pilot, list, at: t0 + day, error: "" }, t0).card.tooLong, 1);
  assert.equal(overviewView({ pilot, list, at: t0 + day, error: "network" }, t0).stale, true);
});

test("a first pilot read that fails shows an error, not 'no pilot'", () => {
  const failed = pilotAfterPilotFail(null, "network");
  assert.equal(failed.pilotFailed, true);
  assert.equal(overviewView(failed).kind, "pilot_error");
  // a refusal is shown as unavailable with no data (item 14), never hidden as "no pilot"
  assert.equal(overviewView(pilotAfterPilotFail(null, "NOT_ALLOWED")).kind, "unavailable");
  assert.equal(overviewView(null).kind, "hidden");
  // after a good read, a failure keeps the card, marked out of date
  const good = { pilot: { business_id: "b1" }, list: { items: [loc({ name: "Main", is_main: true }), loc({ name: "B" })] }, at: Date.now(), error: "" };
  const after = pilotAfterPilotFail(good, "network");
  assert.equal(overviewView(after).kind, "card");
  assert.equal(overviewView(after).stale, true);
  assert.equal(overviewView({ pilot: { business_id: "b1" }, list: null, error: "network" }).kind, "list_error");
});

test("Add location after an unknown outcome: Add waits for a checked list, and a failed check offers Try again", () => {
  // (b) the reload is checked only when the list and the requests were both read
  assert.equal(readChecked({ list: { items: [] }, requests: { items: [] } }), true);
  assert.equal(readChecked({ list: { items: [] }, requests: null }), false);
  assert.equal(readChecked({ list: null, requests: { items: [] } }), false);
  // (a) Add stays off while checking and after a failed check; the failed check offers Try again for the read
  assert.deepEqual(addGate("checking"), { canAdd: false, note: "Checking the Locations list", retry: false });
  assert.equal(addGate("failed").canAdd, false);
  assert.equal(addGate("failed").retry, true);
  assert.equal(addGate("ok").canAdd, true);
  assert.equal(addGate(null).canAdd, true);
  // (c) the leave guard never says nothing was sent after an unknown outcome
  assert.doesNotMatch(addGuardText(true), /Nothing was sent/);
  assert.match(addGuardText(true), /may already have been added or sent/);
  assert.match(addGuardText(false), /Nothing was sent/);
});

test("the close flow is keyed by its location, so a preview or clash choice from another location never comes back", async () => {
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/BusinessDetails.jsx", import.meta.url), "utf8");
  assert.match(src, /<LocationClose key=\{locId\} [^>]*locationId=\{locId\}/);
});

test("a lost reply in a Locations confirm pop-up is titled Not confirmed; a refusal keeps Not done", async () => {
  assert.equal(locConfirmTitle(locConfirmError({ code: "network" })), "Not confirmed");
  assert.equal(locConfirmTitle(locConfirmError({ code: "NOT_ALLOWED" })), "Not done");
  assert.match(locConfirmError({ code: "NOT_ALLOWED" }).message, /Nothing was changed/);
  assert.equal(locConfirmError({ code: "x", words: "Saved for 1 of 2." }).message, "Saved for 1 of 2.");
  // the shared pop-up keeps "Not done" for every other caller: the title is an opt in
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/ui/ConfirmPopup.jsx", import.meta.url), "utf8");
  assert.match(src, /errorTitle = null/);
  assert.match(src, /errorTitle\?\.\(e\) \?\? "Not done"/);
});

test("a list page with a missing, null or non-numeric total is a failed read", async () => {
  for (const total of [undefined, null, "", "many", -1]) {
    await assert.rejects(collectPages(async () => ({ total, items: [{ id: "a" }] })), { code: "LIST_INCOMPLETE" }, String(total));
  }
  assert.equal((await collectPages(async () => ({ total: "1", items: [{ id: "a" }] }))).items.length, 1);
});

test("team save: a lost reply is never counted as a confirmed save", () => {
  const unknownOnly = teamGate({ tick: 1, readTick: 1, failed: true, savedSome: false, unknown: true });
  assert.doesNotMatch(unknownOnly.note, /Some changes were saved/);
  assert.match(unknownOnly.note, /The last change may have been saved/);
  assert.match(teamGate({ tick: 1, readTick: 1, failed: true, savedSome: true, unknown: true }).note, /Some changes were saved, and the last one may have been too/);
  assert.match(teamGate({ tick: 1, readTick: 1, failed: true, savedSome: true }).note, /Some changes were saved\.$/);
});

test("Overview: a refused or missing pilot read is shown as unavailable with no data; a small list keeps its refresh error", () => {
  const denied = pilotAfterPilotFail(null, "NOT_ALLOWED");
  assert.equal(denied.pilot, null);
  assert.equal(denied.list, null);
  assert.deepEqual(overviewView(denied), { kind: "unavailable", text: "Your admin role can't see the Locations pilot." });
  assert.equal(overviewView(pilotAfterPilotFail(null, "PGRST202")).text, "The Locations pilot needs the latest Zella Voice update.");
  // after a refusal, another failure is still shown as an error, not as the earlier refusal's data
  assert.equal(overviewView(pilotAfterPilotFail(denied, "network")).kind, "pilot_error");
  // the last good list had 1 location and a refresh failed: an error with Try again, never a silent nothing
  const small = { pilot: { business_id: "b1" }, list: { items: [loc({ name: "Main", is_main: true })] }, at: Date.now(), error: "network" };
  assert.equal(overviewView(small).kind, "refresh_error");
  assert.equal(overviewView({ ...small, error: "" }).kind, "hidden");
});

test("Add location's gate lives with the page, not the panel, and a failed requests read is said on the list", async () => {
  const { readFileSync } = await import("node:fs");
  const pop = readFileSync(new URL("../src/business/LocationPopups.jsx", import.meta.url), "utf8");
  const tab = readFileSync(new URL("../src/business/LocationsTab.jsx", import.meta.url), "utf8");
  const apiSrc = readFileSync(new URL("../src/business/locationsApi.js", import.meta.url), "utf8");
  // the panel takes its gate from props (reopening it can't reset it) and the page's read holds it
  assert.doesNotMatch(pop, /const \[check, setCheck\] = useState/);
  assert.match(pop, /check = null, setCheck = /);
  assert.match(tab, /check=\{locs\.addCheck \?\? null\} setCheck=\{locs\.setAddCheck\}/);
  assert.match(apiSrc, /addCheck, setAddCheck/);
  assert.match(requestsNotice(null), /couldn't load/);
  assert.equal(requestsNotice({ items: [] }), "");
});

test("a list total that is a boolean or a blank string is a failed read; a numeric string still works", async () => {
  for (const total of [false, true, " ", "\t", "  \n"]) {
    await assert.rejects(collectPages(async () => ({ total, items: [{ id: "a" }] })), { code: "LIST_INCOMPLETE" }, JSON.stringify(total));
  }
  assert.equal((await collectPages(async () => ({ total: " 1 ", items: [{ id: "a" }] }))).items.length, 1);
  assert.equal((await collectPages(async () => ({ total: 0, items: [] }))).items.length, 0);
});

test("with is_extra from zella_locations_list, the slot bar and the pause and close lines say included or paid", () => {
  const t = { appointments: "appointments" }, al = { tier: "apex", included: 2 };
  const list = [loc({ name: "Main", is_main: true, is_extra: false }), loc({ name: "Bayview", is_extra: false }), loc({ name: "Westside", is_extra: true })];
  assert.deepEqual(list.map((l) => slotNote(l, "$30")), ["Included", "Included", "Paid, $30 a month"]);
  assert.equal(pauseLines("Westside", t, al, list[2].is_extra).counts, "Westside still counts as a paid extra location while it's paused.");
  assert.equal(pauseLines("Bayview", t, al, list[1].is_extra).counts, "Bayview still counts as one of the 2 locations Apex includes.");
  assert.equal(closeBilling(list[2], "Westside", al), "The extra location charge stops at the end of this billing period.");
  assert.equal(closeBilling(list[1], "Bayview", al), "Bayview is one of the 2 locations Apex includes. The bill doesn't change.");
});

test("Overview pilot read: loading while the first read is in flight, and a null or malformed answer is never 'no pilot'", () => {
  // (a) the first read in flight
  assert.equal(overviewView({ loading: true }).kind, "loading");
  // (b) the SQL function's "no pilot" is an object with a null business_id: hidden
  assert.equal(pilotAfterAnswer(null, { switch_on: false, business_id: null }).kind, "none");
  // a null or malformed answer with no earlier good read: an error with Try again, not "no pilot"
  for (const bad of [null, undefined, "x", 3, {}, { switch_on: true }]) {
    const r = pilotAfterAnswer({ loading: true }, bad);
    assert.equal(r.kind, "state", JSON.stringify(bad));
    assert.equal(overviewView(r.state).kind, "pilot_error", JSON.stringify(bad));
  }
  // the same after a good read: the last list stays, marked out of date
  const good = { pilot: { business_id: "b1" }, list: { items: [loc({ name: "Main", is_main: true }), loc({ name: "B" })] }, at: Date.now(), error: "" };
  const stale = pilotAfterAnswer(good, null);
  assert.equal(overviewView(stale.state).kind, "card");
  assert.equal(overviewView(stale.state).stale, true);
  // a real pilot: go on to read its list
  assert.deepEqual(pilotAfterAnswer(null, { business_id: "b1", business_name: "Harbor" }), { kind: "pilot", pilot: { business_id: "b1", business_name: "Harbor" } });
});

test("after any team save that reached the server, Save waits for a fresh team read and the saves are recorded", () => {
  // a full save: confirmed, and the team is read again (a new tick Save waits for)
  assert.deepEqual(afterTeamSave({ saved: 2, total: 2 }), { savedSome: true, unknown: false, reread: true });
  // part way then refused; part way then lost; lost on the first; refused on the first (nothing saved: no read needed)
  assert.deepEqual(afterTeamSave({ saved: 1, total: 2, code: "NOT_ALLOWED" }), { savedSome: true, unknown: false, reread: true });
  assert.deepEqual(afterTeamSave({ saved: 1, total: 2, code: "network" }), { savedSome: true, unknown: true, reread: true });
  assert.deepEqual(afterTeamSave({ saved: 0, total: 2, code: "network" }), { savedSome: false, unknown: true, reread: true });
  assert.deepEqual(afterTeamSave({ saved: 0, total: 2, code: "NOT_ALLOWED" }), { savedSome: false, unknown: false, reread: false });
  // after a full save: delayed read keeps Save off; a failed read says some changes were saved, never "Nothing has changed"
  const full = afterTeamSave({ saved: 2, total: 2 });
  assert.equal(teamGate({ tick: 1, readTick: 0, failed: false, savedSome: full.savedSome, unknown: full.unknown }).canSave, false);
  const failed = teamGate({ tick: 1, readTick: 1, failed: true, savedSome: full.savedSome, unknown: full.unknown });
  assert.equal(failed.canSave, false);
  assert.doesNotMatch(failed.note, /Nothing has changed/);
  assert.match(failed.note, /Some changes were saved\.$/);
});

test("is_extra from the list response reaches the pause lines, included and paid", async () => {
  // the shape zella_locations_list returns with is_extra (locations-backend cd1a8026)
  const page = async () => ({ business_id: "b", total: 2, all_locations: 2, limit: 100, offset: 0, items: [
    { id: "L1", name: "Main", is_main: true, is_extra: false, status: "active", time_zone: "America/New_York", numbers: [], changed_settings: [] },
    { id: "L4", name: "Harbor", is_main: false, is_extra: true, status: "active", time_zone: "America/New_York", numbers: [], changed_settings: [] }] });
  const list = await collectPages(page);
  const t = { appointments: "appointments" }, al = { tier: "apex", included: 1 };
  const [main, harbor] = list.items;
  // PausePopup passes the list item's is_extra (pauseLines(l.name, terms, al, l.is_extra))
  assert.equal(pauseLines(main.name, t, al, main.is_extra).counts, "Main still counts as one of the 1 locations Apex includes.");
  assert.equal(pauseLines(harbor.name, t, al, harbor.is_extra).counts, "Harbor still counts as a paid extra location while it's paused.");
});

test("a requests answer without an items list is unread: Add stays off and the list says so", () => {
  assert.equal(readChecked({ list: { items: [] }, requests: {} }), false);
  assert.equal(readChecked({ list: { items: [] }, requests: { items: "x" } }), false);
  assert.equal(readChecked({ list: {}, requests: { items: [] } }), false);
  assert.equal(readChecked({ list: { items: [] }, requests: { items: [] } }), true);
  assert.equal(itemsOrNull({}), null);
  assert.deepEqual(itemsOrNull({ items: [] }), { items: [] });
  assert.match(requestsNotice({}), /couldn't load/);
});

// review 6176171196 (PR #184) and the PR #188 review: the 3 Dec 2026 fixes
import { clashIds, holdTarget, closedAfterUnknown } from "../src/business/locations.js";
import { readFileSync } from "node:fs";
const srcOf = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Arizona keeps its own time: Phoenix differs from Denver during daylight time", () => {
  assert.equal(zoneDiffers("America/Phoenix", "America/Denver"), true);
  assert.equal(zoneDiffers("US/Arizona", "America/Phoenix"), false);
  assert.equal(zoneWord("America/Phoenix"), "Arizona time");
  assert.equal(zoneAbbr("America/Phoenix"), "MST");
  assert.equal(zoneWord("America/Denver"), "Mountain time");
});

test("the move binds to the clashes the preview showed: their ids, only when cancelling", () => {
  const pv = { bookings: [{ appointment_id: "a1", fits: true }, { appointment_id: "a2", fits: false }, { appointment_id: "a3", fits: false }] };
  assert.deepEqual(clashIds(pv, true), ["a2", "a3"]);
  assert.equal(clashIds(pv, false), null);
  assert.equal(clashIds(null, true), null);
  assert.match(srcOf("business/locationsApi.js"), /closeMove: \(l, target, cancelClashes, reason, clashes\) => locRpc\("zella_location_close_move", \{[^}]*p_clashes: clashes/);
  assert.match(srcOf("business/LocationClose.jsx"), /api\.closeMove\(l\.id, to, cancelClashes, moveReason\.trim\(\), clashIds\(preview, cancelClashes\)\)/);
  assert.match(errorWords("CLASHES_CHANGED"), /changed since the preview/);
});

test("new refusals have words: staff only here, a number another business has", () => {
  assert.match(errorWords("STAFF_ONLY_HERE"), /staff/i);
  assert.match(errorWords("NUMBER_NOT_IN_BUSINESS"), /no longer belongs/);
  assert.equal(holdLine({ status: "number_left", e164: "+15555550177" }), "Number (555) 555 0177 moved to another business.");
  assert.match(moveResultWords({ moved: 0, cancelled: 0, left: 0, callbacks_moved: 0, drafts: 0, staff_only_here: 1 }, { toName: "Bayview", terms: {} }), /1 staff member works only here/);
});

test("the number hold's Move to starts on an option the select lists", () => {
  assert.equal(holdTarget([{ id: "m", is_main: true }, { id: "b", is_main: false }]), "b");
  assert.equal(holdTarget([{ id: "m", is_main: true }]), "m");
  assert.equal(holdTarget([]), "");
  assert.match(srcOf("business/LocationsTab.jsx"), /useState\(holdTarget\(open\)\)/);
});

test("close screen: actions follow canManage, callbacks alone still choose a destination, a lost close reply is checked", () => {
  const s = srcOf("business/LocationClose.jsx");
  assert.match(s, /disabled=\{busy \|\| !canManage \|\| reason\.trim\(\)\.length < 3\}\s*onClick=\{\(\) => act\(\(\) => api\.makeMain/);
  assert.match(s, /disabled=\{busy \|\| !canManage \|\| !preview \|\| moveReason\.trim\(\)\.length < 3\}/);
  assert.match(s, /disabled=\{busy \|\| !canManage \|\| !gate\.canSave/);
  assert.match(s, /!bookings\.length && <>\{destSelect\}/);
  assert.equal(closedAfterUnknown(true, { status: "closed" }), true);
  assert.equal(closedAfterUnknown(true, { status: "active" }), false);
  assert.equal(closedAfterUnknown(false, { status: "closed" }), false);
  assert.match(s, /closedAfterUnknown\(closeTried, l\)/);
});

test("renaming the main location outside the pilot has its own words (owner decision, 3 Dec 2026)", () => {
  assert.equal(errorWords("MAIN_RENAME_NOT_ENABLED"), "The main location keeps its name until Locations is switched on for this business. Nothing was changed.");
});

// as on #189 (a581ebab): one location's name, state and number come from the list, so a failed list refresh is said on
// its page too, with Try again, the same line the list shows (UX-1)
test("one location's page says when the list couldn't refresh, with Try again, like the list does", async () => {
  const { readFileSync } = await import("node:fs");
  const tab = readFileSync(new URL("../src/business/LocationsTab.jsx", import.meta.url), "utf8");
  const detail = tab.slice(tab.indexOf("export function LocationDetail"), tab.indexOf("function History("));
  assert.match(detail, /locs\.status === "stale" && \(\s*<div className="lc-warnline" role="status">Couldn't refresh at \{timeAt\(locs\.failedAt\)\}\. Showing what loaded at \{timeAt\(locs\.at\)\}\. <button type="button" className="lc-link" onClick=\{refresh\}>Try again<\/button><\/div>/);
  assert.ok(detail.indexOf('locs.status === "stale"') < detail.indexOf('className={`lc-hero'), "above the location's name");
});

// review thread 4794445581 (PR #189, the same helper): the total stays the same on every page and each page holds what
// its offset says, else the read failed (a later page with a smaller total never makes a short list look complete)
test("collectPages: a total that changes between pages, or a page that doesn't match its offset, is a failed read", async () => {
  await assert.rejects(collectPages(async (limit, offset) => (offset === 0 ? { total: 200, items: Array.from({ length: 50 }, (_, k) => ({ id: `a${k}` })) } : { total: 50, items: [] })), { code: "LIST_INCOMPLETE" });
  await assert.rejects(collectPages(async (limit, offset) => (offset === 0 ? { total: 230, items: Array.from({ length: 100 }, (_, k) => ({ id: `b${k}` })) } : { total: 130, items: Array.from({ length: 30 }, (_, k) => ({ id: `c${k}` })) })), { code: "LIST_INCOMPLETE" });
  await assert.rejects(collectPages(async () => ({ total: 230, items: Array.from({ length: 60 }, (_, k) => ({ id: `d${k}` })) })), { code: "LIST_INCOMPLETE" });
  await assert.rejects(collectPages(async () => ({ total: 1, items: [{ id: "a" }, { id: "b" }] })), { code: "LIST_INCOMPLETE" });
  const all = Array.from({ length: 150 }, (_, k) => ({ id: `e${k}` }));
  await assert.rejects(collectPages(async (limit, offset) => ({ total: 150, offset: 0, items: all.slice(offset, offset + limit) })), { code: "LIST_INCOMPLETE" });
  assert.equal((await collectPages(async (limit, offset) => ({ total: 150, offset, items: all.slice(offset, offset + limit) }))).items.length, 150);
});
