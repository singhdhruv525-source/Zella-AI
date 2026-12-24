// The Staff page's words and rules (D-383): web/src/staff. The database side: tests/staff_page/run.sh.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { COLORS, accessOf, affectsWords, blocksOf, byWeekday, colorOf, datesWords, dayOf, durationWords, headline, hoursProblem, hrefOf, mayDeactivate, initialsOf, nextColor, offTimes, pick, placeIn, refused, rolesFor, rowsOf, statusOf, tabIn } from "../src/staff/staffModel.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8"), TZ = "America/New_York";
const at = (d, t) => new Date(`${d}T${t}:00-05:00`).toISOString(), DAY = "2027-01-14";   // a Thursday, in winter time
const open = (day, o = {}) => ({ day, closed: false, opens: "09:00", closes: "18:00", label: null, ...o });
const MAYA = { id: "m", name: "Maya Example", title: "Senior stylist", email: "maya@example.com", is_active: true, color: "#FF4F2E", role: "manager", user_id: "u1", joined_at: "2024-03-04T12:00:00Z", working_hours: { thu: { on: true, start: "09:00", end: "18:00", break_start: "12:00", break_end: "13:00" } } };
const THEO = { ...MAYA, id: "t", name: "Theo Example", title: null, email: "theo@example.com", role: null, user_id: null, joined_at: "2025-01-02T12:00:00Z", working_hours: {} };
const S = (o = {}) => ({ today: DAY, days: [open(DAY)], bookings: [], blocks: [], ...o });
const says = (p, t, s) => statusOf(p, s ?? S(), new Date(at(DAY, t)), TZ);

test("what somebody is doing now", () => {
  assert.deepEqual(["08:00", "10:00", "12:30", "17:59", "18:00"].map((t) => says(MAYA, t)), [["off", "Starts at 9 AM"], ["on", "Working until 6 PM"], ["break", "On break until 1 PM"], ["on", "Working until 6 PM"], ["off", "Finished for today"]]);
  assert.deepEqual(says({ ...MAYA, working_hours: { mon: { on: true, start: "09:00", end: "17:00" } } }, "10:00"), ["off", "Day off"]);
  assert.deepEqual(says(THEO, "17:00"), ["on", "Working until 6 PM"], "no hours of their own: the business's");
  assert.deepEqual(says(THEO, "10:00", S({ days: [open(DAY, { closed: true })] })), ["off", "Closed today"]);
  assert.deepEqual(says({ ...MAYA, is_active: false }, "10:00"), ["off", "Inactive"]);
  assert.deepEqual(statusOf(MAYA, null, new Date(), TZ), ["off", null], "not known yet: nothing is claimed");
  const off = { id: "b", staff_id: "m", start: at("2027-01-14", "00:00"), end: at("2027-01-18", "00:00"), all_day: true, time_off: true };
  assert.match(says(MAYA, "10:00", S({ blocks: [off] }))[1], /^On time off until .*18/);
  assert.deepEqual(says(THEO, "10:00", S({ blocks: [off] })), ["on", "Working until 6 PM"], "another person's time off isn't theirs");
  assert.deepEqual(says(THEO, "10:00", S({ blocks: [{ ...off, staff_id: null, end: at(DAY, "11:00"), time_off: false }] })), ["off", "Unavailable until 11 AM"], "a block on the whole business is everyone's");
  assert.equal(blocksOf([off], "t").length, 0);
});

test("a day: what is booked, how full, and two at the same time stand apart", () => {
  const job = (id, a, z, staff_id = "m") => ({ id, staff_id, start: at(DAY, a), end: at(DAY, z) });
  const d = dayOf(MAYA, S({ bookings: [job(1, "09:00", "11:00"), job(2, "10:00", "11:00"), job(3, "14:00", "16:00"), job(4, "14:00", "16:00", "t")] }), DAY, TZ);
  assert.deepEqual([d.booked, d.full, d.hours, d.jobs.map((j) => [j.id, j.lane, j.of])], [3, 63, 8, [[1, 0, 2], [2, 1, 2], [3, 0, 1]]]);
  const away = dayOf(MAYA, S({ blocks: [{ id: "b", staff_id: "m", start: at(DAY, "00:00"), end: at("2027-01-15", "00:00"), time_off: true }] }), DAY, TZ);
  assert.equal(away.whole.id, "b");
  assert.equal(dayOf(MAYA, S({ blocks: [{ id: "b", staff_id: "m", start: at(DAY, "09:00"), end: at(DAY, "10:00") }] }), DAY, TZ).whole, null, "an hour isn't a day");
});

test("the headline counts who works, who is off, and what is booked", () => {
  const w = { one: "Stylist", many: "Stylists", booking: "Appointment", bookings: "Appointments" }, page = { people: [MAYA, THEO, { ...MAYA, id: "x", is_active: false }] };
  const s = S({ bookings: [{ id: 1, staff_id: "m", start: at(DAY, "10:00"), end: at(DAY, "11:00") }], blocks: [{ id: "b", staff_id: "t", start: at(DAY, "00:00"), end: at("2027-01-16", "00:00"), time_off: true }] });
  assert.equal(headline(page, s, w, new Date(at(DAY, "10:00")), TZ), "1 working today, 1 on time off, 1 appointment");
  assert.equal(headline(page, null, w, new Date(at(DAY, "10:00")), TZ), "2 stylists");
});

test("one list: people, members not on the schedule, and invitations, each once", () => {
  const page = { people: [MAYA, THEO], members: [{ user_id: "o", name: "Olive Example", role: "owner" }], invitations: [{ id: "i1", staff_id: "t", email: "theo@example.com", name: "Theo", role: "staff", status: "pending" }, { id: "i2", staff_id: null, email: "ivy@example.com", name: "Ivy Example", role: "admin", status: "expired" }] };
  const rows = rowsOf(page);
  assert.deepEqual(rows.map((r) => [r.kind, r.name]), [["person", "Maya Example"], ["person", "Theo Example"], ["member", "Olive Example"], ["invite", "Ivy Example"]]);
  assert.deepEqual(rows.map((r) => { const a = accessOf(r); return [a.word, a.note]; }), [["Manager", undefined], ["Staff", "Invitation pending"], ["Owner", undefined], ["Admin", "Invitation expired"]]);
  assert.equal(accessOf({ ...THEO }).word, "No access");
  const by = (o) => pick(rows, o).map((r) => r.name.split(" ")[0]);
  assert.deepEqual([by({}), by({ sort: { key: "access", dir: "asc" } }), by({ words: "THEO@" }), by({ show: "pending" }), by({ show: "inactive" })], [["Ivy", "Maya", "Olive", "Theo"], ["Olive", "Ivy", "Maya", "Theo"], ["Theo"], ["Ivy", "Theo"], []]);
  assert.deepEqual(by({ sort: { key: "name", dir: "desc" } }), ["Theo", "Olive", "Maya", "Ivy"]);
});

test("time off in words, in the business's own days, the last day being the day it ends in", () => {
  const x = (a, b, c, d) => ({ start: at(a, b), end: at(c, d) });
  assert.doesNotMatch(datesWords(x("2027-01-22", "00:00", "2027-01-23", "00:00"), TZ), / to /, "one day");
  assert.match(datesWords(x("2027-01-22", "00:00", "2027-01-25", "00:00"), TZ), /22 to .*24/);
  assert.match(datesWords(x("2027-01-22", "09:00", "2027-01-22", "12:30"), TZ), /22, 9 AM to 12:30 PM/);
  assert.deepEqual([durationWords(x("2027-01-22", "00:00", "2027-01-23", "00:00"), TZ), durationWords(x("2027-01-22", "00:00", "2027-01-25", "00:00"), TZ), durationWords(x("2027-01-22", "09:00", "2027-01-22", "12:30"), TZ)], ["1 day", "3 days", "3.5 hours"]);
  assert.equal(durationWords({ start: "2027-03-13T05:00:00Z", end: "2027-03-15T04:00:00Z" }, TZ), "2 days", "a day the clock changes is still a day");
  assert.deepEqual([affectsWords(0, "Visit", "Visits"), affectsWords(1, "Visit", "Visits"), affectsWords(6, "Visit", "Visits")], ["No visits affected", "1 visit to reschedule", "6 visits to reschedule"]);
});

test("what the time off form asks for", () => {
  const f = { whole: true, day: "2027-01-22", last: "2027-01-24", from: "09:00", until: "12:00" }, t = (o) => offTimes({ ...f, ...o }, TZ, DAY);
  assert.deepEqual(t({}), { from: at("2027-01-22", "00:00"), to: at("2027-01-25", "00:00") });
  assert.deepEqual(t({ whole: false }), { from: at("2027-01-22", "09:00"), to: at("2027-01-22", "12:00") });
  for (const [o, said] of [[{ day: "" }, /start date/], [{ last: "2027-01-20" }, /before the start date/], [{ day: "2027-01-13" }, /from today on/], [{ whole: false, until: "08:00" }, /after the start time/], [{ last: "2027-05-01" }, /60 days/]]) assert.match(t(o).problem, said);
});

test("working hours are checked before saving", () => {
  const h = (d) => hoursProblem({ mon: { on: true, start: "09:00", end: "17:00", ...d } });
  assert.equal(h({}), null); assert.equal(h({ on: false, end: "01:00" }), null);
  assert.match(h({ end: "08:00" }), /^Monday: the end time/); assert.match(h({ break_start: "12:00" }), /break/); assert.match(h({ break_start: "16:30", break_end: "17:30" }), /break/);
});

test("addresses and tabs: a team member has the schedule and time off only", () => {
  assert.deepEqual([hrefOf("/app"), hrefOf("/app", { tab: "timeoff" }), hrefOf("/app", { person: "x" }), hrefOf("/app", { tab: "schedule", view: "week", day: DAY })], ["/app/team", "/app/team?tab=timeoff", "/app/team?person=x", `/app/team?tab=schedule&view=week&day=${DAY}`]);
  assert.deepEqual(["", "?tab=oncall", "?tab=timeoff", "?tab=x"].map((q) => [tabIn(q, true), tabIn(q, false)]), [["people", "schedule"], ["oncall", "schedule"], ["timeoff", "timeoff"], ["people", "schedule"]]);
  assert.deepEqual(placeIn("?view=year&day=2027-02-31", DAY), { view: "day", day: DAY });
});

test("colors, names, roles and the on call week", () => {
  assert.equal(nextColor([{ color: "#ff4f2e" }]), COLORS[1][0]); assert.equal(colorOf("url(x)"), COLORS[6][0], "only a color reaches a style");
  assert.deepEqual(["Maya Example", "Cher", "", "Ana de la Example"].map(initialsOf), ["ME", "C", "–", "AE"]);
  assert.deepEqual(rolesFor(false).map((r) => r.value), ["manager", "staff", "viewer"]); assert.deepEqual(rolesFor(true).map((r) => r.value), ["admin", "manager", "staff", "viewer"]);
  const week = byWeekday([{ kind: "weekly", weekday: 0, starts: "08:00" }, { kind: "weekly", weekday: 1, starts: "18:00" }, { kind: "cover" }]);
  assert.deepEqual([week[0].name, week[0].shifts.length, week[6].name, week[6].shifts.length], ["Monday", 1, "Sunday", 1]);
});

test("a refusal is said in words, the longest code first", () => {
  assert.match(refused({ message: "ALREADY_INVITED" }, () => "x"), /pending invitation/); assert.match(refused({ message: "NOT_YOURSELF" }, () => "x"), /for yourself/); assert.match(refused({ message: "OWNER_ONLY" }, () => "x"), /Only the owner/); assert.equal(refused({ message: "else" }, () => "x"), "x");
});

test("the page uses professional words and never shows a stranger what a role can't have", () => {
  const all = ["StaffHub", "People", "Schedule", "TimeOff", "OnCall", "Person", "Panels"].map((f) => src(`staff/${f}.jsx`)).join("\n");
  assert.doesNotMatch(all, /Hand over|Nobody|Whoever|Works here|teammate|Oops/, "D-372");
  assert.match(src("staff/StaffHub.jsx"), /lead \|\| person\.id === page\.my_staff_id/);
  assert.match(src("staff/StaffHub.jsx"), /stopped \? \{ \.\.\.page, can_manage: false, can_access: false, can_set_roles: false, may_take: page\.can_access, may_take_admin: page\.can_set_roles \}/, "a payment stop is read only, but for taking access away (D-132)");
  assert.match(src("BusinessApp.jsx"), /\{STAFF_PAGES\.includes\(key\) && <StaffSection /);
  for (const f of ["BusinessSettings.jsx"]) assert.doesNotMatch(src(f), /AccessPage|TeamPage/, "one place for it");
});

test("no box around a section: only what is pressed or typed in has an outline (owner, 24 Dec 2026)", () => {
  assert.match(src("staff/parts.jsx"), /tw:border-0 tw:bg-transparent tw:py-0 tw:shadow-none/);
  for (const f of ["People", "Schedule", "TimeOff", "OnCall", "Person", "Panels", "StaffHub"]) {
    assert.doesNotMatch(src(`staff/${f}.jsx`), /import \{[^}]*\bCard\b[^}]*\} from "@\/components\/ui\/card"/, `${f} uses this page's own Card`);
    assert.doesNotMatch(src(`staff/${f}.jsx`), /border-dashed|tw:rounded-xl/, f);
  }
});

test("Deactivate is offered only for somebody the database lets this person take off the schedule (review of #1011)", () => {
  const page = (me, o = {}) => ({ me, can_manage: true, can_set_roles: false, ...o }), who = (role, user_id) => ({ role, user_id });
  const can = (p) => [who("owner", "o"), who("admin", "a"), who("manager", "m"), who("staff", "s"), who(null, null)].map((r) => mayDeactivate(r, p));
  assert.deepEqual(can(page("m")), [false, false, false, true, true], "a manager: not above them, not themselves");
  assert.deepEqual(can(page("a")), [false, false, true, true, true], "an Admin");
  assert.deepEqual(can(page("o", { can_set_roles: true })), [true, true, true, true, true], "the owner, themselves too");
  assert.deepEqual(can(page("s", { can_manage: false })), [false, false, false, false, false]);
  assert.match(src("staff/People.jsx"), /r\.is_active \? mayDeactivate\(r, page\) && \["person_off", "Deactivate"/);
});
