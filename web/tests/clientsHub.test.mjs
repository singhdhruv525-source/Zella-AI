// Clients and Leads, and one person's page (D-371, ARCHITECTURE 18.4b): the words, the steps, who may do what, and the honest states.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { aboutWords, ago, birthdayWords, byDay, canCall, canWrite, clientWords, gapWords, groupLine, groupsFor, leadStep, leadsSentence, listIn, lostWords, monthEnds, nameOf, nextBadge, notYet, openTalk, personHref, personIn, stepOf, storyKinds, storySays, tintOf, waitWords } from "../src/clients/clientModel.js";
import { makeTerm } from "../src/businessWorkspace.js";

const TZ = "America/New_York", now = new Date("2026-12-24T17:00:00Z"), min = (m) => new Date(now.getTime() - m * 60000).toISOString(), ID = "0a000000-0000-4000-8000-000000000001";
const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const hub = src("clients/ClientsHub.jsx"), page = src("clients/ClientPage.jsx"), cards = src("clients/ClientCards.jsx"), path = src("clients/LeadsPath.jsx"), panels = src("clients/ClientPanels.jsx");

const words = (industry, appointment, appointments, staff = "Technician") => clientWords(makeTerm({ terminology: { appointment, appointments, staff } }), industry);
const salon = words("beauty-salon", "Appointment", "Appointments", "Stylist"), plumber = words("plumbing", "Service Call", "Service Calls"), lawyer = words("legal", "Consultation", "Consultations", "Attorney");

test("each industry reads its own words (D-375)", () => {
  const away = { groups: ["away"], last_visit: "2026-08-12T15:00:00Z", created_at: "2026-01-01T15:00:00Z" };
  assert.deepEqual([salon, plumber, lawyer].map((w) => nextBadge({}, TZ, w, now)[0]), ["No upcoming appointment", "No upcoming service call", "No upcoming consultation"]);
  assert.deepEqual([salon, plumber, lawyer].map((w) => aboutWords(away, TZ, w, now)), ["Last appointment Wed, Aug 12", "Last service call Wed, Aug 12", "Last consultation Wed, Aug 12"]);
  assert.equal(groupLine("away", { n: 1 }, TZ, plumber, now), "No service call in over 90 days");
  assert.equal(groupLine("regular", { n: 1 }, TZ, salon, now), "3 or more appointments in 12 months");
  assert.deepEqual(storyKinds(lawyer)[1], ["visits", "Consultations"]);
  assert.equal(words("ecommerce", "Order Support", "Order Support Requests").visit, "order support request");
  assert.equal(words("hvac", "HVAC Visit", "HVAC Visits", "HVAC Technician").staff, "HVAC technician");
  assert.equal(words("restaurant", "Reservation", "Reservations", "Restaurant Staff").staff, null, "a guest has no usual staff");
  assert.deepEqual(clientWords(makeTerm(null), undefined), { visit: "appointment", visits: "appointments", staff: "staff member", repeat: false, birthdays: false }, "not known yet");
});

test("regulars, birthdays and the months show only where they mean something (D-375)", () => {
  const keys = (w) => groupsFor(w).map(([k]) => k);
  assert.deepEqual(keys(salon), ["new", "regular", "away", "birthday"]);
  assert.deepEqual(keys(words("cleaning-services", "Cleaning Visit", "Cleaning Visits")), ["new", "regular", "away"]);
  for (const w of [plumber, lawyer]) assert.deepEqual(keys(w), ["new", "away"]);
  assert.equal(aboutWords({ birthday_soon: "2026-12-27", created_at: "2026-12-01T15:00:00Z" }, TZ, lawyer, now), "Added Tue, Dec 1");
  assert.match(cards, /says\.repeat && p\.months/);
  for (const [n, s] of [["hub", hub], ["page", page], ["cards", cards], ["model", src("clients/clientModel.js")]]) assert.doesNotMatch(s.replace(/\/\/.*$/gm, ""), /["`>][^"`<]*\b(Next|Last|upcoming|Their|No|more) visits?\b/, `${n}: no fixed word for a visit`);
  assert.match(src("BusinessApp.jsx"), /<ClientsSection [^>]*industry=\{nav\.data\?\.industry\?\.slug\}/);
});

test("one person has their own address, and only a real id opens it", () => {
  assert.equal(personIn(personHref("/app", ID).split("?")[1]), ID);
  for (const q of ["", "?person=", "?person=1", "?person=../x"]) assert.equal(personIn(q), null, q);
  assert.deepEqual(["?view=list", ""].map(listIn), [true, false]);
});

test("how often they come, in words", () => {
  assert.deepEqual([null, 1, 4, 7, 14, 28, 35, 90, 365].map(gapWords), ["", "every day", "every 4 days", "every week", "every 2 weeks", "every month", "every 5 weeks", "every 3 months", "once a year"]);
});

test("a card says the one thing that matters: a birthday, a person who stopped coming, how often, or when", () => {
  const p = { created_at: "2026-12-01T15:00:00Z", groups: [] };
  assert.equal(aboutWords({ ...p, birthday_soon: "2026-12-27", gap_days: 35 }, TZ, salon, now), "Birthday on Sunday");
  assert.equal(aboutWords({ ...p, groups: ["away"], last_visit: "2026-08-12T15:00:00Z", gap_days: 30 }, TZ, salon, now), "Last appointment Wed, Aug 12");
  assert.equal(aboutWords({ ...p, gap_days: 35, last_visit: "2026-12-12T15:00:00Z" }, TZ, salon, now), "Appointments every 5 weeks");
  assert.equal(aboutWords(p, TZ, salon, now), "Added Tue, Dec 1");
  assert.deepEqual(["2026-12-24", "2026-12-25", "2026-12-27"].map((d) => birthdayWords(d, TZ, now)), ["today", "tomorrow", "on Sunday"]);
  assert.deepEqual(nextBadge({ groups: ["away"], last_visit: "2026-08-12T15:00:00Z" }, TZ, salon, now), ["Last appointment 4 months ago", "warning"]);
  assert.deepEqual(nextBadge({ next_visit: { at: "2026-12-25T19:00:00Z" } }, TZ, salon, now), ["Tomorrow, 2:00 PM", "success"]);
  assert.deepEqual(nextBadge({}, TZ, salon, now), ["No upcoming appointment", "neutral"]);
  assert.deepEqual(monthEnds(TZ, now), ["January", "December"]);
  assert.deepEqual(monthEnds(TZ, new Date("2026-03-10T17:00:00Z")), ["April", "March"]);
});

test("the groups say why, and never invent anyone", () => {
  assert.equal(groupLine("birthday", { n: 1, first: { name: "Leo", date: "2026-12-27" } }, TZ, salon, now), "Next: Leo, Sunday");
  assert.equal(groupLine("birthday", { n: 0 }, TZ, salon, now), "None in the next 7 days");
  assert.equal(groupLine("new", { n: 14 }, TZ, salon, now), "Since December 1");
  assert.equal(groupLine("away", { n: 0 }, TZ, salon, now), "No appointment in over 90 days");
});

test("a name that is a phone number never shows as a name; the same person keeps a tint", () => {
  assert.equal(nameOf({ first_name: "+1 555 555 0100" }), "No name yet");
  assert.equal(nameOf({ company_name: "Example Co" }), "Example Co");
  assert.equal(tintOf(ID), tintOf(ID));
});

test("nobody is offered a call or message they asked not to get", () => {
  const p = { phone: "+15555550101", email: "a@example.com" };
  assert.deepEqual([p, { ...p, do_not_call: true }, { ...p, do_not_contact: true }, { email: p.email }].map(canCall), [true, false, false, false]);
  assert.deepEqual([p, { ...p, do_not_sms: true }, { ...p, do_not_sms: true, do_not_email: true }, { ...p, do_not_contact: true }].map(canWrite), [true, true, false, false]);
  assert.equal(leadStep("new", { ...p, first_name: "Zoe", do_not_contact: true }, { messages: true }), null);
});

test("each lead's stage has a step, and its next thing to do", () => {
  assert.deepEqual([null, "new", "contacted", "qualified", "quote_sent", "won", "lost", "unqualified"].map(stepOf), ["new", "new", "talking", "fit", "fit", "booked", "lost", "lost"]);
  const r = { first_name: "Zoe", phone: "+15555550101" }, on = { messages: true, book: true };
  assert.equal(leadStep("new", r, on).label, "Call Zoe");
  assert.equal(leadStep("talking", { ...r, conversation_id: ID }, on).label, "Message Zoe");
  assert.equal(leadStep("fit", r, on).label, "Book Zoe");
  assert.equal(leadStep("fit", r, { messages: true }).label, "Call Zoe", "a business that books nothing");
  assert.equal(leadStep("booked", r, on), null);
});

test("how long a lead waits, and who spoke last", () => {
  assert.deepEqual([0, 1, 42, 90, 60 * 50].map((m) => ago(min(m), now)), ["a moment", "1 minute", "42 minutes", "2 hours", "2 days"]);
  assert.deepEqual([waitWords("new", { since: min(42) }, now), waitWords("new", { since: min(8) }, now)], [["Waiting 42 minutes", "danger"], ["Waiting 8 minutes", "warning"]]);
  assert.deepEqual(waitWords("talking", { last_touch: { who: "them", how: "sms", at: min(45) } }, now), ["Messaged you 45 minutes ago", "warning"]);
  assert.deepEqual(waitWords("talking", { last_touch: { who: "us", how: "call", at: min(1500) } }, now), ["You called 1 day ago", "neutral"]);
  assert.deepEqual(waitWords("fit", {}, now), ["No contact yet", "neutral"]);
  assert.equal(leadsSentence(7, 2), "7 open leads, 2 not contacted yet");
  assert.equal(leadsSentence(1, 1), "1 open lead, 1 not contacted yet");
});

test("the story is grouped by the business's own day", () => {
  const rows = [min(5), min(60 * 14), min(60 * 24 * 6), "2025-11-19T15:00:00Z"].map((at) => ({ at }));
  assert.deepEqual(byDay(rows, TZ, now).map(([d, r]) => [d, r.length]), [["Today", 1], ["Yesterday", 1], ["December 18", 1], ["November 19, 2025", 1]]);
});

test("the list is the server's page as it is: nothing filters, sorts or cuts it in the browser", () => {
  assert.match(hub, /useServerPages\("zella_clients_list", \{ p_business_id: workspace\.id/);
  assert.doesNotMatch(hub, /list\.rows\.(filter|sort|slice)\(/);
  assert.doesNotMatch(hub, /from\("customers"\)/);
  assert.match(hub, /const settled = useSettled\(\(words \?\? ""\)\.trim\(\)\);/);
  assert.match(hub, /const PAGE = 24, .*ALL = "\*";/, "no source is called *");
});

test("honest states: a failed refresh keeps the list and says so, a failed first read is not an empty list, an emptied page goes back", () => {
  assert.match(hub, /list\.status === "stale" && <Notice/);
  assert.match(hub, /list\.status === "failed" \? <StateView state="error"/);
  assert.ok(hub.indexOf('list.status === "failed" ?') < hub.indexOf("!list.rows.length ? <div"), "the error first");
  assert.match(hub, /!list\.rows\.length && list\.page > 0 \?[^\n]*Back to the first page/);
  assert.match(hub, /page=\{list\.shownPage\}[^\n]*list\.page > list\.shownPage \? reload\(\) : list\.next\(\)/);
  assert.match(hub, /aria-busy=\{list\.loading\}/);
  assert.match(cards, /aria-sort=/);
  assert.ok(notYet({ code: "PGRST202" }) && notYet("42883") && !notYet({ code: "42501" }) && !notYet(null));
});

test("a phone number never shows in a list, only on the person's own page", () => {
  // (ui.phone is the small screen) the one place a list may hold a number: a Call button's link. Anything else is refused, however it is written
  const shows = (s) => /formatPhone|(?<!\bui)\.phone\b(?! && <| \? \{)/.test(s.replace(/<ContactLink channel="call" id=\{([pr])\.id\} to=\{\1\.phone\}/g, ""));   // asking whether there is one shows nothing
  for (const [name, s] of Object.entries({ hub, cards, path })) assert.equal(shows(s), false, name);
  for (const bad of ["{p.phone}", "{`Call ${p.phone}`}", "title={`${r.phone}`}", "{p?.phone ?? null}", "aria-label={`tel:${p.phone}`}", "href={`tel:${p.phone}`}", "<b to={p.phone}>", "{p.phone && p.phone}", "{p.phone ? p.phone : null}"]) assert.ok(shows(bad), bad);
  assert.match(page, /formatPhoneUs\(p\.phone\)/);
});

test("a viewer and the failed payment stop change nothing (R12b)", () => {
  assert.match(hub, /const canEdit = workspace\.role !== "viewer" && !stopped/);
  assert.equal((hub.match(/setAdding\(true\)/g) ?? []).length, 2);
  assert.match(hub, /\{canEdit && <Button data-pn-page-action/);
  assert.match(hub, /\{canEdit && <Button variant="outline" onClick=\{\(\) => setAdding\(true\)\}/);
  assert.match(hub, /canMove=\{\(r\) => canEdit && !ui\.phone && mayWorkOn\(workspace, r\.assigned_to, \{ nobody: true \}\)\}/);
  assert.match(page, /const mayStage = canEdit && mayWorkOn/);
  assert.match(page, /disabled=\{!canEdit \|\| p\.do_not_contact \|\| Boolean\(busy\)\}/, "how they may be reached");
  assert.match(page, /\{canEdit && <form/, "notes");
  assert.match(page, /\{canEdit && manage && <DropdownMenuItem onSelect=\{\(\) => setPanel\("merge"\)\}/);
  assert.match(page, /DATA_RIGHTS_ROLES\.includes\(workspace\.role\) && <DropdownMenuItem onSelect=\{\(\) => setPanel\("privacy"\)\}/);
});

test("saving someone's details sends only what was changed, and a merge asks first", () => {
  assert.match(panels, /Object\.fromEntries\(dirty\.map/);
  assert.match(panels, /disabled=\{busy \|\| !sure\}/);
  assert.match(panels, /This can't be undone/);
});

test("money shows only when the server sends it", () => {
  assert.match(page, /\(c\?\.money \?\? \[\]\)\.flatMap/);
  assert.match(page, /k !== "money" \|\| c\?\.money/);
});

test("professional words only (D-372, docs/WRITING.md)", () => {
  for (const f of ["clientModel.js", "ClientsHub.jsx", "ClientCards.jsx", "LeadsPath.jsx", "ClientPage.jsx", "ClientPanels.jsx", "ComingUp.jsx"]) assert.doesNotMatch(src(`clients/${f}`).replace(/\/\/.*$/gm, ""), /[">][^"<]*(Nobody|Their story|Good to know|looks after|usually see[^s]|Good fit|Talking|Say welcome|didn't work out)/, f);
});

test("a line of the story says each thing once, and never a code", () => {
  assert.deepEqual(storySays({ kind: "visit", title: "Cut", status: "no_show", by_name: "Maya Example" }), { title: "Cut", more: ["No show", "with Maya Example"] });
  assert.deepEqual(storySays({ kind: "call", title: "Missed call", status: "missed" }), { title: "Missed call", more: [] });
  assert.deepEqual(storySays({ kind: "message", title: "Text messages", status: "sms", many: 3 }), { title: "Text messages", more: ["3 messages"] });
  assert.deepEqual(storySays({ kind: "callback", title: "Missed call", status: "completed" }), { title: "Callback completed", more: ["Missed call"] });
  assert.deepEqual(storySays({ kind: "payment", title: "Payment received", status: "card_terminal", by_name: "Theo" }, { money: "$50.00" }), { title: "Payment received, $50.00", more: ["Card terminal", "Theo"] });
  assert.deepEqual(storySays({ kind: "note", title: "Note", by_name: "Theo" }), { title: "Note by Theo", more: [] });
  assert.deepEqual(["too far away", "unqualified", "other", null].map(lostWords), ["Too far away", "Not a fit", "Other reason", "No reason given"]);
});

test("files: reserved, checked and removed through one path, for a person as for a record", () => {
  const files = src("clients/ClientFiles.jsx"), records = src("BusinessRecords.jsx"), shared = src("recordFiles.js");
  assert.match(files, /addFile\(f, \["zella_begin_client_file", \{ p_customer_id: id \}\]\)/);
  assert.match(records, /addFile\(file, \["zella_begin_record_file", \{ p_record_id: record\.id \}\]/);
  assert.match(shared, /up\.error[\s\S]*zella_remove_record_file/, "an upload that never arrived gives its place back");
  assert.match(files, /canEdit && \(manage \|\| /);
});

test("a lead's open conversation is used only while neither texts nor emails are turned off", () => {
  const r = { conversation_id: ID };
  assert.equal(openTalk(r), ID); assert.equal(openTalk({}), null);
  for (const off of ["do_not_sms", "do_not_email", "do_not_contact"]) assert.equal(openTalk({ ...r, [off]: true }), null, off);
  assert.match(hub, /openTalk\(r\) \? navigate/);
});

test("one gate to a person's page, whoever opens it: Leads too (review of #1002)", () => {
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.equal((app.match(/personHref\(base/g) ?? []).length, 1, "only openPerson goes there");
  assert.match(app, /if \(!canGo\("customers"\)\) \{ setNotice\([^\n]*return false; \}/);
  assert.match(app, /<ClientsSection [^\n]*onOpenPerson=\{openPerson\}/);
  assert.doesNotMatch(hub, /personHref/, "the section never opens a person by itself");
  assert.match(hub, /person = page === "customers" \? personIn\(place\.search\) : null/, "and an address under Leads opens none");
});
