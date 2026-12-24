// Self sign-up step 9, the setup checklist and the Waiting screen (ARCHITECTURE §10.21.13; sql/zella_signup_checklist.sql):
// the routing, each row's state and words, the phone and notification rules, the Waiting states, and the wiring read
// from the source. node --test web/tests/selfSignupChecklist.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { publicRoute } from "../src/publicRoute.js";
import { CHECKLIST_STATES, FORWARD_WHEN, NOTIFY_DEFAULT, NOTIFY_EVENTS, REVIEW_MINUTES, WAITING_PATH, areaCodeFrom, checklistDone, checklistRows,
  decidePage, notificationProblem, notificationSummary, pathOf, phoneDigits, signupError, stepFromPath, usTime, validAreaCode, validPhone,
  waitingState, holdWords } from "../src/signup/signupModel.js";
import { CARRIERS } from "../src/wizard/forwardingCodes.js";
import { RECEPTIONIST } from "../src/receptionistName.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const checklist = src("signup/SignupChecklist.jsx"), waiting = src("signup/SignupWaiting.jsx"), api = src("signup/signupApi.js"),
  app = src("signup/SignupApp.jsx"), pay = src("signup/SignupPay.jsx");
const sql = readFileSync(new URL("../../sql/zella_signup_checklist.sql", import.meta.url), "utf8");
const at = (st, next = "wait") => ({ available: true, application: { status: st }, next });
const TODO = { id: { state: "todo" }, phone: { state: "todo" }, notifications: { state: "todo" }, test_call: { state: "todo" }, ready: false };

test("routes: /signup/checklist and /signup/status are sign-up pages", () => {
  for (const p of ["/signup/checklist", "/signup/status", "/signup/checklist/"]) assert.equal(publicRoute(p, "app.example.test"), "signup", p);
  assert.equal(stepFromPath("/signup/checklist"), "setup");
  assert.equal(stepFromPath("/signup/status"), "waiting");
  assert.equal(pathOf("setup"), "/signup/checklist");
  assert.equal(pathOf("waiting"), WAITING_PATH);
});

test("paid, all done and changes asked open the checklist; earlier steps stay open to read; the Waiting screen waits", () => {
  for (const st of CHECKLIST_STATES) {
    assert.deepEqual(decidePage("account", { signedIn: true, status: at(st) }), { page: "setup", redirect: "/signup/checklist" }, st);
    assert.deepEqual(decidePage("setup", { signedIn: true, status: at(st) }), { page: "setup" }, st);
    assert.deepEqual(decidePage("pay", { signedIn: true, status: at(st) }), { page: "pay" }, st);
    assert.deepEqual(decidePage("waiting", { signedIn: true, status: at(st) }), { page: "setup", redirect: "/signup/checklist" }, st);
  }
  // not paid yet: the checklist is not open
  assert.deepEqual(decidePage("setup", { signedIn: true, status: at("reviewed", "payment") }), { page: "pay", redirect: "/signup/pay" });
});

test("after Submit every address opens the Waiting screen", () => {
  for (const want of ["account", "teach", "pay", "setup"]) {
    assert.deepEqual(decidePage(want, { signedIn: true, status: at("submitted") }), { page: "waiting", redirect: WAITING_PATH }, want);
  }
  assert.deepEqual(decidePage("waiting", { signedIn: true, status: at("submitted") }), { page: "waiting" });
  // the decision closes the application: the Waiting screen still opens and reads its own answer
  assert.deepEqual(decidePage("waiting", { signedIn: true, status: { available: true, application: null } }), { page: "waiting" });
  assert.deepEqual(decidePage("waiting", { signedIn: true, status: { available: false } }), { page: "closed" });
  assert.deepEqual(decidePage("waiting", { signedIn: false, status: { available: true } }), { page: "account", redirect: "/signup/account" });
});

test("the five rows: payment done, the ID next to do, the phone and notifications required, the test call recommended", () => {
  const rows = checklistRows(TODO);
  assert.deepEqual(rows.map((r) => r[0]), ["payment", "id", "phone", "notifications", "test_call"]);
  assert.deepEqual(rows.map((r) => r[3]), ["done", "action", "todo", "todo", "todo"]);
  assert.deepEqual(rows.map((r) => r[6]), [null, "required", "required", "required", "recommended"]);
  assert.equal(checklistDone(rows), 1);
  assert.equal(rows[1][2], "A photo of your driver's license, state ID or passport.");
  assert.equal(rows[0][2], "Your payment went through. You'll see the receipt in Billing.", "no amount is made up, no email promised");
});

test("rows follow the server: a sent photo is being checked, a rejected one asks again with the reason, the next row moves", () => {
  const sent = checklistRows({ ...TODO, id: { state: "in_review" } });
  assert.equal(sent[1][3], "review");
  assert.equal(sent[1][2], "Sent. Zella Voice checks it by hand.");
  assert.equal(sent[2][3], "action", "the phone is next");
  const again = checklistRows({ ...TODO, id: { state: "needs_new", note: "The photo is blurry" } });
  assert.equal(again[1][2], "We need a new photo: The photo is blurry");
  assert.equal(again[1][4], "Add a new photo");
  const all = checklistRows({ id: { state: "in_review" }, phone: { state: "done", choice: "keep", number_masked: "•••0142" },
    notifications: { state: "done", prefs: { email: true, app: true, events: ["new_call", "urgent_call"] } }, test_call: { state: "requested" }, ready: true });
  assert.equal(all[2][2], "Keep my number •••0142 and forward calls.");
  assert.equal(all[3][2], "Email and in the app, for new calls and urgent calls.");
  assert.equal(all[4][3], "now");
  assert.equal(checklistDone(all), 4);
  const fresh = checklistRows({ ...TODO, phone: { state: "done", choice: "new", area_code: "512" } });
  assert.equal(fresh[2][2], "A new local number in area code 512, picked when you're approved.");
});

test("phone rules: 10 digit US numbers, 3 digit area codes, the business phone's area code as the start", () => {
  assert.equal(phoneDigits("+1 (512) 555 0142"), "5125550142");
  assert.equal(validPhone("(512) 555 0142"), true);
  assert.equal(validPhone("(112) 555 0142"), false);
  assert.equal(validPhone("555 0142"), false);
  assert.equal(validAreaCode("512"), true);
  assert.equal(validAreaCode("012"), false);
  assert.equal(validAreaCode("51"), false);
  assert.equal(areaCodeFrom("+15125550142"), "512");
  assert.equal(areaCodeFrom(""), "");
  assert.deepEqual(FORWARD_WHEN.map((w) => w[0]), ["always", "no_answer", "busy_or_no_answer"]);
  for (const [v] of FORWARD_WHEN) assert.match(sql, new RegExp(`'${v}'`), `the server accepts ${v}`);
  for (const [v] of CARRIERS) assert.match(sql, new RegExp(`'${v}'`), `the server accepts ${v}`);
});

test("notifications: email and the app now, texts coming soon, the events the server accepts", () => {
  assert.deepEqual(NOTIFY_DEFAULT, { email: true, app: true, texts: false, events: ["new_call", "new_booking", "urgent_call"] });
  assert.deepEqual(NOTIFY_EVENTS.map((e) => e[1]), ["New calls", "New bookings", "Urgent calls", "Messages"]);
  for (const [k] of NOTIFY_EVENTS) assert.match(sql, new RegExp(`'${k}'`), `the server accepts ${k}`);
  assert.equal(notificationProblem({ email: false, app: false, events: ["new_call"] }), "Turn on email or the app, so we can reach you.");
  assert.equal(notificationProblem({ email: true, events: [] }), "Choose at least one thing to hear about.");
  assert.equal(notificationProblem(NOTIFY_DEFAULT), null);
  assert.equal(notificationSummary({ email: true, app: false, events: ["new_call", "new_booking", "urgent_call"] }), "Email, for new calls, new bookings and urgent calls.");
  assert.match(checklist, /Text messages to you[\s\S]*Coming soon[\s\S]*<Switch id="ck-where-texts" checked=\{false\} disabled/);
  assert.match(checklist, /texts: false, events: p\.events/, "texts are never sent on");
});

test("the Waiting states: reviewing, changes asked, approved, declined, nothing", () => {
  assert.equal(waitingState(at("submitted")), "waiting");
  assert.equal(waitingState(at("changes_requested")), "changes");
  assert.equal(waitingState(at("paid")), "checklist");
  assert.equal(waitingState({ application: null, decided: { status: "approved" } }), "approved");
  assert.equal(waitingState({ application: null, decided: { status: "live" } }), "approved");
  assert.equal(waitingState({ application: null, decided: { status: "declined" } }), "declined");
  assert.equal(waitingState({ application: null, decided: { status: "refunded" } }), "declined");
  assert.equal(waitingState({ application: null }), "none");
  assert.equal(REVIEW_MINUTES, 10);
  assert.match(waiting, /This usually takes about \{REVIEW_MINUTES\} minutes\./);
  assert.match(waiting, /POLL_MS = 15_000/);
  assert.match(waiting, /document\.visibilityState === "visible"/, "checks only while the page is in view");
  assert.match(waiting, /if \(data && state !== "waiting"\) return undefined;/, "a decision stops the checks");
});

test("US times on the track", () => {
  const now = new Date("2026-12-22T02:49:00Z");   // Dec 21, 8:49 PM in Chicago
  assert.equal(usTime("2026-12-21T20:49:00Z", "America/Chicago", now), "Today, 2:49 PM");
  assert.equal(usTime("2026-12-20T15:05:00Z", "America/Chicago", now), "Dec 20, 9:05 AM");
  assert.equal(usTime("2026-12-21T20:49:00Z", "UTC", now), "Dec 21, 8:49 PM", "the day is the viewer's own");
  assert.equal(usTime(null, "UTC", now), null);
  assert.equal(usTime("not a date", "UTC", now), null);
  assert.match(waiting, /usTime\(data\.application\?\.submitted_at, viewerZone\(\)\)/);
});

test("refusals in words, never a code: the longest code wins", () => {
  assert.equal(signupError(new Error("UPLOAD_NOT_ALLOWED")), "Your ID is already checked. Nothing more to send.");
  assert.equal(signupError(new Error("NOT_ALLOWED")), "This upload isn't for your signup. Refresh the page and try again.");
  assert.equal(signupError(new Error("TEST_CALL_LIMIT")), "That's 3 test calls today. You can try again tomorrow, or submit without one.");
  assert.equal(signupError(new Error("TEST_CALLS_OFF")), "Test calls open soon. You can submit without one.");
  assert.equal(signupError(new Error("CHECKLIST_INCOMPLETE: id,phone")), "Finish your ID, phone and notifications first.");
  assert.equal(signupError({ code: "BAD_AREA_CODE", message: "request failed" }), "Enter a 3 digit US area code, like 512.");
  for (const code of ["ALREADY_SUBMITTED", "BAD_PHONE", "BAD_CARRIER", "BAD_FORWARD_WHEN", "BAD_CHOICE", "TEXTS_NOT_AVAILABLE", "CHANNEL_REQUIRED", "EVENTS_REQUIRED", "BAD_EVENT"]) {
    const w = signupError(new Error(code));
    assert.doesNotMatch(w, /[A-Z]{2,}_/, code);
    assert.doesNotMatch(w, /Something went wrong/, code);
  }
});

test("wiring: each save calls its own function, none names a business; the ID goes through the owner upload path in sign-up mode", () => {
  assert.match(api, /rpc\("zella_signup_checklist_status"\)/);
  assert.match(api, /rpc\("zella_signup_number_reserve", \{ p_choice: choice, p: details \}\)/);
  assert.match(api, /rpc\("zella_signup_notifications_save", \{ p: prefs \}\)/);
  assert.match(api, /rpc\("zella_signup_test_call_request"\)/);   // the owner calls the receptionist: no number
  assert.match(api, /rpc\("zella_signup_submit"\)/);
  assert.match(api, /invoke\("owner-onboarding", \{ body: \{ action, signup: true, \.\.\.payload \} \}\)/);
  assert.match(api, /kind: "owner_identity"/);
  assert.match(api, /uploadToSignedUrl\(path, token, file/);
  assert.match(app, /case "setup": return <SignupChecklist/);
  assert.match(app, /case "waiting": return <SignupWaiting/);
  // Continue reads the new status first, and a failed read is shown, never swallowed (CodeAnt #925)
  assert.match(pay, /try \{ await refresh\(\); go\("setup"\); \}/, "Continue to setup reads the new status first");
  assert.doesNotMatch(pay, /refresh\(\)\.catch\(\(\) => null\); go\("setup"\)/, "a failed read before the checklist is never swallowed");
  assert.doesNotMatch(pay, /SignupSetupNext/);
});

test("honest states: number search and test calls say they open soon; nothing fake is shown", () => {
  assert.match(checklist, /Number search opens soon/);
  assert.match(checklist, /Test calls open soon/);
  assert.match(checklist, /open=\{data\.test_calls_open === true\}/);
  assert.match(checklist, /searchOpen=\{data\.number_search_open === true\}/);
  assert.doesNotMatch(checklist + waiting, /transcript/i, "no transcript until a real call has one");
  assert.doesNotMatch(checklist, /555 01(88|37|64|21|75|99)/, "no made up numbers to pick");
  // the saved number never comes back: only the last four, and the field starts empty
  assert.match(checklist, /useState\(item\?\.choice === "keep" \? "" : businessPhone/);
  assert.match(checklist, /Submit for approval/);
  assert.match(checklist, /Opens when your ID, phone, notifications and Teach \$\{RECEPTIONIST\} are done\./);
});

test("screen text: no dashes, Zella Voice in full, 44px targets on buttons", () => {
  for (const [name, s] of [["checklist", checklist], ["waiting", waiting]]) {
    // the words on screen: JSX text that starts like a sentence, and quoted sentences (check-dashes.mjs checks the whole app)
    const words = [...s.matchAll(/>\s*([A-Z][^<>{}=]*?)\s*</g)].map((m) => m[1]).join(" ") + [...s.matchAll(/"([A-Z][^"]*[a-z] [^"]*)"/g)].map((m) => m[1]).join(" ");
    assert.doesNotMatch(words, /[—–]| - /, `${name}: no dashes`);
    assert.doesNotMatch(words, /\bZella\b(?! Voice)/, `${name}: Zella Voice in full`);
  }
  for (const m of checklist.matchAll(/<Button [^>]*>/g)) assert.match(m[0], /TAP/, m[0]);
});

test("D-340: the card hold and the seven the Teach step cards on the checklist", () => {
  const now = new Date("2026-12-21T15:00:00Z");
  const items = { ...TODO, hold: { state: "held", deadline: "2026-12-27T15:00:00Z", amount_minor: 124800 }, teach: { state: "todo", confirmed: 3, total: 7 } };
  const rows = checklistRows(items, "America/Chicago");
  assert.deepEqual(rows.map((r) => r[0]), ["payment", "teach", "id", "phone", "notifications", "test_call"]);
  assert.equal(rows[0][1], "Card held, not charged");
  assert.match(rows[0][2], /^\$1,248 held on your card, not charged\. Finish and send your checklist by Sunday, Dec 27\. It's charged only when Zella Voice approves your business\.$/);
  assert.equal(rows[1][2], `${RECEPTIONIST} knows 3 of 7 things. Confirm each part with That's right.`);
  assert.equal(rows[1][6], "required");
  assert.equal(rows[1][3], "action", "the cards are the first open required row");
  const done = checklistRows({ ...items, teach: { state: "done", confirmed: 7, total: 7 } }, "America/Chicago");
  assert.equal(done[1][3], "done");
  assert.match(holdWords({ state: "ending", deadline: "2026-12-22T15:00:00Z", amount_minor: 1000 }, "America/Chicago", now), /, soon\./);
  assert.match(holdWords({ state: "released", released_reason: "review_timeout" }), /We couldn't review your business in time, so we released the hold on your card\. You weren't charged\./);
  assert.match(holdWords({ state: "released", released_reason: "hold_lapsed", approved: true }), /Pay again and we charge it right away\./);
  assert.equal(waitingState({ application: { status: "hold_released" } }), "released");
  assert.ok(CHECKLIST_STATES.includes("held"));
});

// #929 review: the payment row's state, label and badge come from the row model, and the checklist renders them
// (a released hold was demoted to "todo" and still showed "Held", with no way to pay again)
test("D-340: the payment row: held, ending, released (pay again) and paid, rendered from the row model", () => {
  const row = (hold) => checklistRows({ ...TODO, hold, teach: { state: "done", confirmed: 7, total: 7 } }, "America/Chicago")[0];
  const held = row({ state: "held", deadline: "2026-12-27T15:00:00Z", amount_minor: 124800 });
  assert.deepEqual([held[1], held[3], held[7]], ["Card held, not charged", "done", { tone: "success", label: "Held" }]);
  const ending = row({ state: "ending", deadline: "2026-12-22T15:00:00Z", amount_minor: 124800 });
  assert.deepEqual([ending[3], ending[7]], ["done", { tone: "warning", label: "Held" }]);
  const released = row({ state: "released", released_reason: "review_timeout" });
  assert.equal(released[1], "Hold released, pay again");
  assert.equal(released[3], "action", "a released hold is the row to do now, never demoted to todo");
  assert.equal(released[4], "Pay again");
  assert.equal(released[6], "required");
  assert.equal(released[7], null);
  const paid = row({ state: "paid" });
  assert.deepEqual([paid[1], paid[3], paid[7]], ["Payment received", "done", { tone: "success", label: "Done" }]);
  // the first open required row keeps its badge field when it becomes the action row
  const open = checklistRows({ ...TODO, hold: { state: "held", deadline: "2026-12-27T15:00:00Z", amount_minor: 100 } }, "America/Chicago");
  assert.equal(open.every((r) => r.length === 8), true);
  // the checklist reads the row: its badge for a status, its label and Pay again for the action
  assert.doesNotMatch(checklist, /items\.hold && items\.hold\.state !== "paid" \? "Held" : "Done"/);
  assert.match(checklist, /key === "payment" && s !== "done" \? <Button[^>]*onClick=\{\(\) => go\("pay"\)\}>\{label\}<\/Button>/);
  assert.match(checklist, /key === "payment" \? <StatusBadge tone=\{rowBadge\?\.tone\}>\{rowBadge\?\.label\}<\/StatusBadge>/);
});

// #929 review: reopening the Teach step cards after a save shows the new answers. The panel is seeded from the stored
// answers with every answer saved since laid on top (the checklist keeps them), never from the stale status alone.
test("D-340: reopening the Teach step after a save shows the saved answers, not the stale ones", async () => {
  const { teachSeed } = await import("../src/signup/signupModel.js");
  const stale = { teach: { services: { content: { items: ["Old"] }, confirmed: false }, hours: { content: { days: "Mon" }, confirmed: true } } };
  const saved = { services: { content: { items: ["Drain cleaning"] }, confirmed: true } };
  assert.deepEqual(teachSeed(stale, saved), { services: { content: { items: ["Drain cleaning"] }, confirmed: true }, hours: { content: { days: "Mon" }, confirmed: true } });
  assert.deepEqual(teachSeed({ application: { teach: { hours: { confirmed: true } } } }, {}), { hours: { confirmed: true } });
  assert.deepEqual(teachSeed(null, undefined), {});
  const teachSrc = src("signup/SignupTeach.jsx");
  assert.match(teachSrc, /useTeach\(TEACH, teachSeed\(status, saved\), onSaved\)/);
  assert.match(teachSrc, /onSaved\?\.\(section\.key, \{ content: cleanContent\(section, value\.content\), confirmed: value\.confirmed \}\)/);
  assert.match(checklist, /<TeachCardsPanel status=\{status\} saved=\{teachSaved\} onSaved=\{\(key, v\) => \{ setTeachSaved\(/);
});
