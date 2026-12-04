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
  assert.deepEqual(pauseLines("Bayview", t, { tier: "apex", included: 3 }), {
    yes: ["Calls are still answered: callers hear Bayview is closed for now and can leave a message.", "Future appointments stay, and their reminders still go out."],
    no: ["No new appointments at Bayview."], counts: "Bayview still counts as one of the 3 locations Apex includes." });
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

test("a paused location's resume date is the location's own date, whatever the browser's zone", async () => {
  const { openNowView } = await import("../src/business/locations.js");
  const was = process.env.TZ;
  process.env.TZ = "America/Los_Angeles";   // a browser west of the location
  try {
    // Chicago resumes at midnight on December 20: 06:00 UTC, still December 19 in Los Angeles
    assert.equal(openNowView({ reason: "paused", next_open: "2026-12-20T06:00:00Z", time_zone: "America/Chicago" }).note, "Paused, resumes Dec 20");
  } finally { if (was === undefined) delete process.env.TZ; else process.env.TZ = was; }
});

test("after the move, the words are the server's counts, not the preview's", async () => {
  const { closeMoveWords } = await import("../src/business/locations.js");
  const terms = { appointments: "appointments", appointment: "appointment", customers: "clients" };
  assert.equal(closeMoveWords({ moved: 3, cancelled: 1, left: 0, callbacks_moved: 2, messages_queued: 4, drafts: 0 }, "Main", terms),
    "3 appointments moved to Main, 1 canceled, 2 callbacks moved.");
  assert.equal(closeMoveWords({ moved: 1, cancelled: 0, left: 2, callbacks_moved: 0, messages_queued: 0, drafts: 1 }, "Main", terms),
    "1 appointment moved to Main. 2 still at this location: they clash, so closing is refused until they're moved or canceled. The messages are drafts for a person to approve.");
  assert.equal(closeMoveWords({ moved: 0, cancelled: 0, left: 0, callbacks_moved: 1, messages_queued: 0, drafts: 0 }, "Main", terms), "1 callback moved to Main.");
  assert.equal(closeMoveWords(null, "Main", terms), "Saved. Read the list again to see what moved.");
});

test("the desk preview's locations: a list kept after a failed refresh is marked out of date, never shown as current", async () => {
  const { previewLocations } = await import("../src/business/locations.js");
  const two = { items: [{ id: "a", name: "Main", is_main: true, status: "active" }, { id: "b", name: "Uptown", status: "active" }] };
  assert.deepEqual(previewLocations({ list: two, error: "" }), { list: two, state: "ready" });
  assert.deepEqual(previewLocations({ list: two, error: "network" }), { list: two, state: "stale" }, "the retained list says it may be out of date");
  assert.deepEqual(previewLocations({ list: null, error: "network" }), { list: null, state: "error" });
  assert.deepEqual(previewLocations({ list: { items: [two.items[0]] }, error: "" }), { list: null, state: null }, "one location: nothing to show");
  assert.deepEqual(previewLocations(null), { list: null, state: null });
  const page = (await import("node:fs")).readFileSync(new URL("../src/admin/spaces/BusinessPreview.jsx", import.meta.url), "utf8");
  assert.match(page, /locationsState === "stale"/, "the preview shows the out of date warning with Try again");
});

test("the wizard's Locations step: hidden only when a valid answer says it doesn't apply, else unavailable", async () => {
  const { locationsStepState } = await import("../src/business/locations.js");
  const one = { all_locations: 1 };
  assert.equal(locationsStepState({ feature_on: true, most: 1 }, one), "off", "Core, answered: no step");
  assert.equal(locationsStepState({ feature_on: true, most: 3 }, one), "on");
  assert.equal(locationsStepState(null, one), "unavailable", "the allowance read answered null");
  assert.equal(locationsStepState({}, one), "unavailable", "an allowance without its switch is not an answer");
  assert.equal(locationsStepState({ feature_on: true, most: 1 }, null), "unavailable", "the list read failed");
  assert.equal(locationsStepState({ feature_on: true, most: null }, null), "on", "the allowance alone says it applies");
  assert.equal(locationsStepState(null, { all_locations: 2 }), "on", "two already: always shown");
});

test("the wizard's Locations step: an answer missing a field it relies on is unavailable, never off", async () => {
  const { locationsStepState } = await import("../src/business/locations.js");
  assert.equal(locationsStepState({ feature_on: true }, { all_locations: 1 }), "unavailable", "no most");
  assert.equal(locationsStepState({ feature_on: true, most: "many" }, { all_locations: 1 }), "unavailable", "most not a number");
  assert.equal(locationsStepState({ feature_on: false }, {}), "unavailable", "no all_locations");
  assert.equal(locationsStepState({ feature_on: false }, { all_locations: "1" }), "unavailable", "all_locations not a number");
  assert.equal(locationsStepState({ feature_on: false }, { all_locations: 1 }), "off", "switch off, one location: a full answer");
  assert.equal(locationsStepState({ feature_on: true, most: 1 }, { all_locations: 1 }), "off");
});

test("the wizard's Locations step: only real integers turn it on; a number sent as text is unavailable", async () => {
  const { locationsStepState } = await import("../src/business/locations.js");
  assert.equal(locationsStepState({ feature_on: false }, { all_locations: "2" }), "unavailable");
  assert.equal(locationsStepState({ feature_on: true, most: "3" }, { all_locations: 1 }), "unavailable");
  assert.equal(locationsStepState({ feature_on: false }, { all_locations: 2 }), "on");
  assert.equal(locationsStepState({ feature_on: true, most: 3 }, { all_locations: 1 }), "on");
});

// Replaces the earlier name-based reconciliation tests (a lost answer counted as saved by name): a lost answer is now
// never counted as saved, by design; a retry of a save that went through gets the server's LOCATION_NAME_TAKEN.
test("adding locations: a refusal keeps its form; two forms with one name, the second is the server's refusal", async () => {
  const { addLocations } = await import("../src/business/locations.js");
  const forms = [{ name: "Westside" }, { name: "westside" }];
  let n = 0, reads = 0;
  const add = async () => { n += 1; if (n === 2) throw Object.assign(new Error("LOCATION_NAME_TAKEN"), { code: "LOCATION_NAME_TAKEN" }); return { result: "added" }; };
  const r = await addLocations(forms, { add, read: async () => { reads += 1; } });
  assert.equal(r.done.length, 1);
  assert.equal(r.failed, forms[1]);
  assert.equal(r.lost, false);
  assert.equal(r.error.code, "LOCATION_NAME_TAKEN");
  assert.equal(reads, 1, "the list is read again so the screen shows what is saved now");
});

test("adding locations: a concurrent creation followed by a network error keeps the form", async () => {
  const { addLocations } = await import("../src/business/locations.js");
  // someone else created Eastside meanwhile, and this add's answer was lost: the list now shows the name, the form stays
  const lostAdd = async () => { throw Object.assign(new Error("network"), { code: "network" }); };
  const r = await addLocations([{ name: "Eastside" }, { name: "Northside" }], { add: lostAdd, read: async () => ({ items: [{ name: "Main" }, { name: "Eastside" }] }) });
  assert.equal(r.failed?.name, "Eastside");
  assert.equal(r.done.length, 0, "never cleared on a name match");
  assert.equal(r.lost, true);
});

test("adding locations: a lost answer always keeps the form and says it couldn't be confirmed", async () => {
  const { addLocations, addFailureWords, LOST_SAVE } = await import("../src/business/locations.js");
  assert.equal(LOST_SAVE, "We couldn't confirm whether this location was saved. Check the saved locations and the requests waiting for approval on this step, then try again if it isn't there.");
  for (const code of ["network", "timeout"]) {
    let reads = 0;
    const r = await addLocations([{ name: "Eastside" }], { add: async () => { throw Object.assign(new Error(code), { code }); }, read: async () => { reads += 1; } });
    assert.equal(r.failed?.name, "Eastside", code);
    assert.equal(r.lost, true, code);
    assert.equal(reads, 1, "the list is reloaded so the admin can check it");
    assert.equal(addFailureWords(r, () => "refused words"), `Eastside: ${LOST_SAVE}`);
  }
  const refused = await addLocations([{ name: "Westside" }, { name: "Eastside" }], {
    add: async (f) => { if (f.name === "Eastside") throw Object.assign(new Error("LOCATION_NAME_TAKEN"), { code: "LOCATION_NAME_TAKEN" }); return { result: "requested" }; }, read: async () => {} });
  assert.equal(addFailureWords(refused, (c) => `words for ${c}`), "Westside sent for approval. Eastside: words for LOCATION_NAME_TAKEN");
});

test("a lost paid request answer: the form stays and the requests waiting for approval are shown, or said to be unread", async () => {
  const { addLocations, pendingRequestsView } = await import("../src/business/locations.js");
  // the paid request was saved but its answer was lost: the form stays (never cleared on a name)
  const r = await addLocations([{ name: "Eastside" }], { add: async () => { throw Object.assign(new Error("network"), { code: "network" }); }, read: async () => {} });
  assert.equal(r.failed?.name, "Eastside");
  assert.equal(r.lost, true);
  // the requests read after it: the ones still waiting, by name
  assert.deepEqual(pendingRequestsView({ items: [{ id: "1", name: "Eastside", status: "requested" }, { id: "2", name: "Old", status: "rejected" }, { id: "3", name: "Late", status: "expired" }] }),
    { state: "ready", items: [{ id: "1", name: "Eastside" }] });
  assert.deepEqual(pendingRequestsView({ items: [] }), { state: "ready", items: [] });
  // the requests read failed: said so, never shown as none waiting
  assert.deepEqual(pendingRequestsView(null), { state: "error", items: [] });
  assert.deepEqual(pendingRequestsView(undefined), { state: "unread", items: [] });
  const step = (await import("node:fs")).readFileSync(new URL("../src/wizard/LocationsStep.jsx", import.meta.url), "utf8");
  assert.match(step, /if \(r\.lost\) readRequests\(\);/);
  assert.match(step, /latestReads\(\(\) => api\.requests\(businessId\), setRequests\)/);
  assert.match(step, /Waiting for approval/);
  assert.match(step, /The requests waiting for approval couldn't be loaded/);
});

test("the requests waiting for approval: a read in progress says so, and only the newest read is shown", async () => {
  const { latestReads } = await import("../src/business/locations.js");
  const shown = [];
  const later = () => { let done; const p = new Promise((r) => { done = r; }); return { p, done }; };
  // a delayed read: while it runs the old answer is not shown as current
  const a = later();
  const read = latestReads(() => a.p, (s) => shown.push(s));
  const first = read();
  assert.deepEqual(shown.at(-1), { status: "loading" });
  a.done({ items: [] });
  await first;
  assert.deepEqual(shown.at(-1), { status: "done", value: { items: [] } });
  // two reads that finish out of order: the older answer, arriving last, is ignored
  const slow = later(), fast = later();
  const calls = [slow, fast];
  const shown2 = [];
  const read2 = latestReads(() => calls.shift().p, (s) => shown2.push(s));
  const r1 = read2(), r2 = read2();
  fast.done({ items: [{ id: "n", name: "Northside", status: "requested" }] }); await r2;
  slow.done({ items: [] }); await r1;
  assert.deepEqual(shown2.at(-1), { status: "done", value: { items: [{ id: "n", name: "Northside", status: "requested" }] } });
  assert.equal(shown2.filter((s) => s.status === "done").length, 1, "the older read never published");
  // a failed newest read is shown as failed (value null), never as none waiting
  const shown3 = [];
  const read3 = latestReads(() => Promise.reject(new Error("x")), (s) => shown3.push(s));
  await read3();
  assert.deepEqual(shown3.at(-1), { status: "done", value: null });
  // after the step is gone nothing is published
  const gone = later(), shown4 = [];
  const read4 = latestReads(() => gone.p, (s) => shown4.push(s));
  const r4 = read4(); read4.stop(); gone.done({ items: [] }); await r4;
  assert.deepEqual(shown4, [{ status: "loading" }]);
  const step = (await import("node:fs")).readFileSync(new URL("../src/wizard/LocationsStep.jsx", import.meta.url), "utf8");
  assert.match(step, /Checking requests waiting for approval…/);
});

// review 6176877194 (PR #189): the same behavior as PR #184's fixes, so the two branches agree
import { collectPages, holdTarget, addGate, addGuardText, addUnknownWords, readChecked, outcomeUnknown } from "../src/business/locations.js";
import { readFileSync as readSrc189 } from "node:fs";
const src189 = (f) => readSrc189(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Arizona keeps its own time: Phoenix differs from Denver during daylight time (as on #184)", () => {
  assert.equal(zoneDiffers("America/Phoenix", "America/Denver"), true);
  assert.equal(zoneDiffers("US/Arizona", "America/Phoenix"), false);
  assert.equal(zoneDiffers("America/Detroit", "America/New_York"), false, "equivalent cities still group");
  assert.equal(zoneWord("America/Phoenix"), "Arizona time");
  assert.equal(zoneAbbr("America/Phoenix"), "MST");
  assert.equal(zoneWord("America/Denver"), "Mountain time");
});

test("the list reads every page until the server's total, and a short or missing answer is a failed read (as on #184)", async () => {
  const all = Array.from({ length: 230 }, (_, k) => ({ id: `l${k}` }));
  const calls = [];
  const page = async (limit, offset) => { calls.push([limit, offset]); return { business_id: "b", total: all.length, all_locations: all.length, items: all.slice(offset, offset + limit) }; };
  const r = await collectPages(page);
  assert.equal(r.items.length, 230);
  assert.deepEqual(calls, [[100, 0], [100, 100], [100, 200]]);
  await assert.rejects(collectPages(async () => null), { code: "BAD_RESPONSE" });
  await assert.rejects(collectPages(async (limit, offset) => ({ total: 500, items: offset < 200 ? all.slice(offset, offset + limit) : [] })), { code: "LIST_INCOMPLETE" });
  for (const total of [undefined, null, "", "many", -1, false, " "]) {
    await assert.rejects(collectPages(async () => ({ total, items: [{ id: "a" }] })), { code: "LIST_INCOMPLETE" }, JSON.stringify(total));
  }
  assert.deepEqual((await collectPages(async () => ({ total: 0, items: [] }))).items, []);
  assert.match(src189("business/locationsApi.js"), /list: \(b\) => collectPages\(\(limit, offset\) => locRpc\("zella_locations_list", \{ p_business: b, p_limit: limit, p_offset: offset \}\)\)/);
});

test("the number hold's Move to starts on an option the select lists (as on #184)", () => {
  assert.equal(holdTarget([{ id: "m", is_main: true }, { id: "b", is_main: false }]), "b");
  assert.equal(holdTarget([{ id: "m", is_main: true }]), "m");
  assert.equal(holdTarget([]), "");
  assert.match(src189("business/LocationsTab.jsx"), /useState\(holdTarget\(open\)\)/);
});

test("close screen: callbacks alone still choose a destination (as on #184)", () => {
  assert.match(src189("business/LocationClose.jsx"), /!bookings\.length && <>\{destSelect\}/);
});

test("Add location: a lost answer is Not confirmed, Add waits for a checked list, and the guard never says nothing was sent (as on #184)", () => {
  assert.equal(outcomeUnknown("network"), true);
  assert.equal(outcomeUnknown("LOCATION_NAME_TAKEN"), false);
  assert.deepEqual(addGate(null), { canAdd: true, note: "", retry: false });
  assert.equal(addGate("checking").canAdd, false);
  assert.deepEqual(addGate("failed"), { canAdd: false, note: "The Locations list couldn't be checked. Try again before adding.", retry: true });
  assert.match(addGuardText(true), /may already have been added or sent/);
  assert.match(addGuardText(false), /Nothing was sent\./);
  assert.match(addUnknownWords(true), /refreshed: check it before trying again/);
  assert.match(addUnknownWords(false), /couldn't be refreshed either/);
  assert.equal(readChecked({ list: { items: [] }, requests: { items: [] } }), true);
  assert.equal(readChecked({ list: { items: [] }, requests: null }), false);
  const pop = src189("business/LocationPopups.jsx"), tab = src189("business/LocationsTab.jsx"), apiSrc = src189("business/locationsApi.js");
  assert.match(pop, /check = null, setCheck = /);
  assert.match(pop, /text: addGuardText\(check !== null\)/);
  assert.match(pop, /title=\{err\.unknown \? "Not confirmed" : "Not sent"\}/);
  assert.match(pop, /\$\{err\.unknown \? "Not confirmed" : "Not sent"\}\. See the note above\./);
  assert.match(tab, /check=\{locs\.addCheck \?\? null\} setCheck=\{locs\.setAddCheck\}/);
  assert.match(apiSrc, /return readChecked\(\{ list, requests \}\);/);
  assert.match(apiSrc, /addCheck, setAddCheck/);
});

test("Overview: a kept list of fewer than 2 locations whose refresh failed says so with Try again (as on #184)", () => {
  const ov = src189("business/LocationsOverview.jsx");
  assert.match(ov, /if \(!c && s\?\.pilot && s\.list && s\.error\)[\s\S]{0,400}Couldn't refresh the Locations pilot's list\./);
  assert.ok(ov.indexOf("Couldn't refresh the Locations pilot's list.") < ov.indexOf("if (!c) return null;"), "before the card-less return");
});

test("one location's page says when the list couldn't refresh, with Try again, like the list does", () => {
  const tab = src189("business/LocationsTab.jsx");
  const detail = tab.slice(tab.indexOf("export function LocationDetail"), tab.indexOf("function History("));
  assert.match(detail, /locs\.status === "stale" && \(\s*<div className="lc-warnline" role="status">Couldn't refresh at \{timeAt\(locs\.failedAt\)\}\. Showing what loaded at \{timeAt\(locs\.at\)\}\. <button type="button" className="lc-link" onClick=\{refresh\}>Try again<\/button><\/div>/);
});

// review 6176877194 (major): a Locations eligibility refresh that fails keeps the last confirmed answer, and a confirmed
// "no" never removes a Locations step that holds unsaved forms (React would drop them without asking)
import { locationsAfterRead, locationsStepShown, locationsNotice } from "../src/business/locations.js";

test("the wizard's Locations step: a failed refresh keeps the last confirmed answer and says so", () => {
  const start = { confirmed: null, failed: false, hold: false };
  const on = locationsAfterRead(start, "on", false);
  assert.deepEqual(on, { confirmed: "on", failed: false, hold: false });
  assert.equal(locationsStepShown(on, false), true);
  // a refresh that fails, even with forms open: the step stays, the failure is said
  const failedAfterOn = locationsAfterRead(on, "unavailable", true);
  assert.deepEqual(failedAfterOn, { confirmed: "on", failed: true, hold: false });
  assert.equal(locationsStepShown(failedAfterOn, true), true);
  assert.match(locationsNotice(failedAfterOn, true), /Couldn't check again[\s\S]*stays as it was last checked/);
  // a first read that fails: no step (never a guess), said with Try again
  const firstFail = locationsAfterRead(start, "unavailable", false);
  assert.equal(locationsStepShown(firstFail, false), false);
  assert.match(locationsNotice(firstFail, false), /isn't shown/);
  // a confirmed "no" while the step holds unsaved forms: the step stays until they are saved or discarded
  const offDirty = locationsAfterRead(on, "off", true);
  assert.deepEqual(offDirty, { confirmed: "off", failed: false, hold: true });
  assert.equal(locationsStepShown(offDirty, true), true);
  assert.match(locationsNotice(offDirty, true), /can no longer have more than one location[\s\S]*Save or discard/);
  assert.equal(locationsStepShown(offDirty, false), false, "once clean, the step goes");
  // a confirmed "no" with nothing unsaved: the step goes, quietly
  const offClean = locationsAfterRead(on, "off", false);
  assert.equal(locationsStepShown(offClean, false), false);
  assert.equal(locationsNotice(offClean, false), "");
  const wiz = readSrc189(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(wiz, /locationsAfterRead\(x, st, locationsDirtyRef\.current\)/);
  assert.match(wiz, /locationsAfterRead\(x, "unavailable", locationsDirtyRef\.current\)/);
  assert.match(wiz, /const locationsOn = locationsStepShown\(locElig, locationsDirty\);/);
});

// review 6176877194: Save and continue clears the wizard's Locations unsaved flag itself, before the step changes, so a
// step that unmounts before its effect runs never leaves Review saying there are unsaved changes
test("a saved Locations step tells the wizard it has nothing unsaved in the save itself", () => {
  const step = readSrc189(new URL("../src/wizard/LocationsStep.jsx", import.meta.url), "utf8");
  const save = step.slice(step.indexOf("saveRef.current = async () => {"), step.indexOf("return () => { saveRef.current = null; };"));
  assert.match(save, /setForms\(\[\]\); setReason\(""\); onDirty\?\.\(false\);/);
  assert.match(step, /\}, \[saveRef, forms, reason, businessId, load, readRequests, onDirty\]\);/);
});

// review thread 4794445581: the total stays the same on every page and each page holds what its offset says, else the
// read failed (a later page with a smaller total never makes a short list look complete)
test("collectPages: a total that changes between pages, or a page that doesn't match its offset, is a failed read", async () => {
  // page 1: 50 of 200; page 2: none, now saying 50 in all
  await assert.rejects(collectPages(async (limit, offset) => (offset === 0 ? { total: 200, items: Array.from({ length: 50 }, (_, k) => ({ id: `a${k}` })) } : { total: 50, items: [] })), { code: "LIST_INCOMPLETE" });
  // a full first page, then a total that shrank so the second page looks like the last
  await assert.rejects(collectPages(async (limit, offset) => (offset === 0 ? { total: 230, items: Array.from({ length: 100 }, (_, k) => ({ id: `b${k}` })) } : { total: 130, items: Array.from({ length: 30 }, (_, k) => ({ id: `c${k}` })) })), { code: "LIST_INCOMPLETE" });
  // a short first page while more are said to exist
  await assert.rejects(collectPages(async () => ({ total: 230, items: Array.from({ length: 60 }, (_, k) => ({ id: `d${k}` })) })), { code: "LIST_INCOMPLETE" });
  // a last page with more than the total leaves room for
  await assert.rejects(collectPages(async () => ({ total: 1, items: [{ id: "a" }, { id: "b" }] })), { code: "LIST_INCOMPLETE" });
  // a page that answers for another offset
  const all = Array.from({ length: 150 }, (_, k) => ({ id: `e${k}` }));
  await assert.rejects(collectPages(async (limit, offset) => ({ total: 150, offset: 0, items: all.slice(offset, offset + limit) })), { code: "LIST_INCOMPLETE" });
  // pages that agree still read in full
  assert.equal((await collectPages(async (limit, offset) => ({ total: 150, offset, items: all.slice(offset, offset + limit) }))).items.length, 150);
});

// review thread 4794446232: a second "off" read while the forms are still unsaved keeps the hold, so the step and its
// draft stay until they are saved or discarded
test("two Locations \"off\" reads in a row keep the step while its forms are unsaved", () => {
  const on = locationsAfterRead({ confirmed: null, failed: false, hold: false }, "on", false);
  const off1 = locationsAfterRead(on, "off", true);
  const off2 = locationsAfterRead(off1, "off", true);
  assert.deepEqual(off2, { confirmed: "off", failed: false, hold: true });
  assert.equal(locationsStepShown(off2, true), true);
  // a failed read between them keeps it too
  assert.equal(locationsStepShown(locationsAfterRead(locationsAfterRead(off1, "unavailable", true), "off", true), true), true);
  // once saved or discarded, the next "off" read lets it go
  assert.equal(locationsAfterRead(off2, "off", false).hold, false);
});

// review 6176877194 (architecture finding) with the locations backend now on this branch: a move that cancels sends the
// clashes the preview showed, and the server cancels none if they changed (CLASHES_CHANGED), as on #184
import { clashIds } from "../src/business/locations.js";
test("the move binds to the clashes the preview showed: their ids, only when cancelling (as on #184)", () => {
  const pv = { bookings: [{ appointment_id: "a1", fits: true }, { appointment_id: "a2", fits: false }, { appointment_id: "a3", fits: false }] };
  assert.deepEqual(clashIds(pv, true), ["a2", "a3"]);
  assert.equal(clashIds(pv, false), null);
  assert.equal(clashIds(null, true), null);
  assert.match(src189("business/locationsApi.js"), /closeMove: \(l, target, cancelClashes, reason, clashes\) => locRpc\("zella_location_close_move", \{[^}]*p_clashes: clashes/);
  assert.match(src189("business/LocationClose.jsx"), /api\.closeMove\(l\.id, to, cancel === true && cancelClashes, moveReason\.trim\(\), clashIds\(preview, cancel === true && cancelClashes\)\)/);
  assert.match(errorWords("CLASHES_CHANGED"), /changed since the preview/);
  // clashes that changed: the preview is read again, so a new choice is made on what is shown now
  assert.match(src189("business/LocationClose.jsx"), /e\.code === "CLASHES_CHANGED"\) setPvTry\(\(t\) => t \+ 1\)/);
});

test("the backend's new refusals have words, as on #184", () => {
  assert.match(errorWords("STAFF_ONLY_HERE"), /staff/i);
  assert.match(errorWords("NUMBER_NOT_IN_BUSINESS"), /no longer belongs/);
});
