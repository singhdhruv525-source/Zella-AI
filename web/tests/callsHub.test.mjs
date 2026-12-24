// The Calls page (ARCHITECTURE 18.4b, D-367): its choices, their addresses, and the words its lists and the open call show.
import test from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { formatPhoneUs } from "../src/lib/format.js";
import { CALL_PAGES, FILTERS, filterOf, filtersOn, itemHref, listArgs, listHref, missingFunction, openIn, viewHref, viewIn, viewsFor } from "../src/calls/callsHub.js";
import { OUTCOMES, byDay, callSteps, callerName, lengthWords, mayCall, missedWords, otherNumber, placeWords, spamWhy, suggestionFacts, suggestionOpen, recordingAllowed, resultWords, transcriptTurns, whatHappened, whenWords } from "../src/calls/callWords.js";

const ID = "0c000000-0000-4000-8000-000000000001", TZ = "America/New_York";
const all = () => true;

test("one page: each choice only for someone who has its pages, with real counts, and no Voicemail while there are none (REQ-VOX-11)", () => {
  assert.deepEqual(viewsFor(all, { todo: 3, spam: 1 }).map((v) => [v.label, v.count]), [["To do", 3], ["All calls", 0], ["Missed", 0], ["Spam", 1]]);
  assert.deepEqual(viewsFor((p) => p !== "calls" && p !== "transcripts", {}).map((v) => v.id), ["todo"], "a plan without calls keeps who waits and the callbacks");
  assert.deepEqual(viewsFor((p) => p !== "spam", {}).map((v) => v.id), ["todo", "all", "missed"], "staff and viewers have no Spam");
  assert.deepEqual(viewsFor((p) => p === "spam", {}), [], "Spam's calls need the Calls page too");
  assert.deepEqual(CALL_PAGES, ["calls", "attention", "callbacks", "transcripts"]);
});

test("Calls opens To do, and every address the pages ever had opens its place", () => {
  assert.deepEqual(["todo", "all", "missed", "spam"].map((v) => viewHref("/app", v, all)), ["/app/calls", "/app/calls?show=all", "/app/calls?show=missed", "/app/calls?show=spam"]);
  assert.equal(viewHref("/app", "todo", (p) => p === "attention"), "/app/attention");
  assert.equal(viewHref("/app", "todo", (p) => p === "callbacks"), "/app/callbacks");
  for (const [page, search, view] of [["calls", "", "todo"], ["calls", "?show=missed", "missed"], ["calls", "?show=other", "todo"], ["attention", "", "todo"], ["callbacks", "", "todo"], ["transcripts", "?show=missed", "all"]])
    assert.equal(viewIn(`/app/${page}`, page, search, "/app"), view, page + search);
});

test("what is open is in the address of the list it came from", () => {
  assert.equal(itemHref("/app/calls", "", { call: ID }), `/app/calls?call=${ID}`);
  assert.equal(itemHref("/app/calls", `?show=missed&call=x`, { call: ID }), `/app/calls?show=missed&call=${ID}`);
  assert.equal(itemHref("/app/callbacks", "", { callback: ID }), `/app/callbacks?callback=${ID}`);
  assert.equal(listHref("/app/calls", `?show=all&call=${ID}`), "/app/calls?show=all");
  assert.equal(listHref("/app/calls", `?call=${ID}`), "/app/calls");
});

test("a page kept in the background never reads another page's address; only a real id opens something", () => {
  assert.deepEqual(openIn("/app/calls", "calls", `?call=${ID}`, "/app"), { call: ID });
  assert.deepEqual(openIn("/app/calls/", "calls", `?call=${ID.toUpperCase()}`, "/app"), { call: ID });
  assert.deepEqual(openIn("/app/calls", "calls", `?callback=${ID}`, "/app"), { callback: ID });
  assert.equal(openIn("/app/attention", "calls", `?call=${ID}`, "/app"), null);
  assert.equal(viewIn("/app/attention", "calls", "?show=missed", "/app"), "todo");
  assert.equal(openIn("/app/calls", "calls", "?call=1%20or%201", "/app"), null);
});

test("Missed is always missed calls; a filter the server doesn't have yet isn't offered or sent", () => {
  assert.equal(filterOf("missed", "ai"), "missed");
  assert.equal(filterOf("all", "missed"), "all", "missed has its own choice");
  assert.equal(filterOf("all", "nonsense"), "all");
  assert.equal(filterOf("all", "outgoing"), "outgoing");
  assert.equal(filterOf("all", "outgoing", true), "all");
  assert.equal(filtersOn(true).length, FILTERS.length - 1);
  const sql = readFileSync(new URL("../../sql/zella_calls_search_page.sql", import.meta.url), "utf8");
  for (const [key] of FILTERS) assert.ok(sql.includes(`'${key}'`), `the server knows ${key}`);
});

test("days are the business's own, whole days; before the search is installed neither is sent", () => {
  const args = listArgs({ businessId: "b", view: "all", filter: "ai", search: " Ana ", range: { from: "2026-11-01", to: "2026-11-02" }, tz: TZ, basic: false });
  assert.deepEqual(args, { p_business_id: "b", p_filter: "ai", p_transcripts_only: false, p_search: "Ana", p_from: "2026-11-01T04:00:00.000Z", p_to: "2026-11-03T05:00:00.000Z" }, "the clocks go back that Sunday");
  assert.deepEqual(listArgs({ businessId: "b", view: "all", transcripts: true, filter: "all", search: "Ana", range: null, tz: TZ, basic: true }), { p_business_id: "b", p_filter: "all", p_transcripts_only: true });
  assert.equal(listArgs({ businessId: "b", view: "missed", transcripts: true, filter: "ai", search: "", range: null, tz: TZ, basic: false }).p_transcripts_only, false, "the switch belongs to All calls");
  assert.ok(missingFunction({ code: "PGRST202" }) && missingFunction({ code: "42883" }) && !missingFunction({ code: "500" }) && !missingFunction(null));
});

test("why a call was missed comes only from its saved reason, never a guess", () => {
  const why = (ended_reason, duration_seconds = 0) => missedWords({ metadata: { ended_reason }, duration_seconds });
  assert.equal(why("customer-ended-call", 12), "The caller hung up after 12 s");
  assert.equal(why("customer-ended-call"), "The caller hung up");
  assert.equal(why("customer-did-not-answer"), "No answer");
  assert.equal(why("silence-timed-out"), "No speech detected");
  assert.equal(why("pipeline-error-x"), "The call failed");
  for (const unknown of ["something-new", null, undefined]) assert.equal(why(unknown), "Missed call", String(unknown));
  assert.equal(missedWords({}), "Missed call");
});

test("calls stand under the business's own days", () => {
  const now = new Date("2026-12-22T19:05:00Z"), rows = ["2026-12-22T15:42:00Z", "2026-12-22T06:00:00Z", "2026-12-22T03:00:00Z", "2026-12-20T15:00:00Z"].map((created_at) => ({ created_at }));
  assert.deepEqual(byDay(rows, TZ, now).map(([d, r]) => [d.replace(/, 2026/, ""), r.length]), [["Today", 2], ["Yesterday", 1], ["Sun, Dec 20", 1]]);
  assert.deepEqual(byDay([], TZ, now), []);
});

test("the steps are only what is saved, and a step without a time shows none", () => {
  const when = (v) => `at ${v}`, base = { receptionist: "Nora", when };
  assert.deepEqual(callSteps(base), []);
  assert.deepEqual(callSteps({ ...base, call: { direction: "inbound", status: "completed", created_at: "1" } }), [], "nobody is said to have answered");
  const call = { direction: "inbound", status: "completed", answered: true, ai_handled: true, answered_at: "1", created_at: "0", transfer_status: "no_one_available", needs_human: true };
  const steps = callSteps({ ...base, call, messages: [{ kind: "message", message: "Please call me.", created_at: "2" }], callbacks: [{ id: "c", max_attempts: 3 }],
    attempts: [{ callback_id: "c", outcome: "connected", attempted_at: "4", attempt_no: 2, initiated_by: "staff" }, { callback_id: "c", outcome: "no_answer", attempted_at: "3", attempt_no: 1, initiated_by: "system" }] });
  assert.deepEqual(steps.map((s) => [s.what, s.more]), [["Nora answered", "at 1"], ["Passed to a person", "No one was available"], ["Nora took a message", '"Please call me."'],
    ["Nora called back, no answer", "at 3, try 1 of 3"], ["Your team called back, reached them", "at 4, try 2 of 3"]]);
  assert.equal(callSteps({ ...base, call, messages: [{ kind: "message", message: "Private", created_at: "2" }], showMessage: false }).some((s) => /Private/.test(s.more ?? "")), false, "a viewer doesn't read the message");
  assert.equal(callSteps({ ...base, call: { ...call, transfer_status: null, needs_human: false } }).length, 1);
});

test("an outgoing call has the customer in to_number, so the business's own number is never offered", () => {
  assert.equal(otherNumber({ direction: "outbound", from_number: "+15555550100", to_number: "+15555550111" }), "+15555550111");
  assert.equal(otherNumber({ direction: "inbound", from_number: "+15555550111", to_number: "+15555550100" }), "+15555550111");
  assert.equal(mayCall(null, { direction: "outbound", from_number: "+15555550100", to_number: null }), null);
});

test("Spam says why in the review's own words, without a number to call", () => {
  assert.equal(spamWhy({ reasons: [{ label: "Sales call" }, { label: "Same words as an earlier one" }, { label: "Third" }] }), "Sales call, Same words as an earlier one");
  assert.equal(spamWhy({ reasons: [{ label: "Called from +1 (555) 555-0100" }] }), "It looked like spam");
  assert.equal(spamWhy(null), "It looked like spam");
  assert.equal(resultWords({ status: "completed", answered: true, outcome: "spam", needs_human: true }, "Nora").label, "Spam");
});

test("a caller is a name, never a phone number", () => {
  assert.equal(callerName("Ana Example"), "Ana Example");
  for (const n of [null, "", "+1 (555) 555-0100", "5555550100"]) assert.equal(callerName(n), "Unknown caller");
});


test("the result names who answered, and a caller waiting for a person comes first", () => {
  const done = { status: "completed", answered: true, direction: "inbound" };
  assert.deepEqual(resultWords({ ...done, ai_handled: true }, "Nora"), { label: "Answered by Nora", tone: "success" });
  assert.deepEqual(resultWords(done, "Nora"), { label: "Answered by your team", tone: "success" });
  assert.deepEqual(resultWords({ ...done, direction: "outbound", ai_handled: true }, "Nora"), { label: "Answered", tone: "success" }, "a call Zella Voice made was answered by the customer");
  assert.deepEqual(resultWords({ ...done, ai_handled: true, needs_human: true }, "Nora"), { label: "Needs a person", tone: "danger" });
  assert.equal(resultWords({ ...done, ai_handled: true, needs_human: true, escalation_resolved_at: "2026-12-01" }, "Nora").label, "Answered by Nora");
  assert.deepEqual(resultWords({ status: "missed" }, "Nora"), { label: "Missed", tone: "warning" });
  assert.deepEqual(resultWords({ status: "missed", metadata: { followed_up_at: "2026-12-01" } }, "Nora"), { label: "Missed, followed up", tone: "neutral" });
  assert.deepEqual(resultWords({ status: "completed", answered: false }, "Nora"), { label: "Not answered", tone: "neutral" });
});

test("when and how long, in words, on the business's clock", () => {
  const now = new Date("2026-12-22T19:05:00Z");
  assert.equal(whenWords("2026-12-22T15:42:00Z", TZ, now), "Today, 10:42 AM");
  assert.equal(whenWords("2026-12-22T03:00:00Z", TZ, now), "Yesterday, 10:00 PM", "already the 22nd in London");
  assert.match(whenWords("2026-12-01T15:42:00Z", TZ, now), /Dec 1, 10:42 AM$/);
  assert.equal(whenWords(null, TZ, now), "–");
  assert.deepEqual([60, 3600, 59.6].map(lengthWords), ["1 min", "1 h", "1 min"], "no empty part, and never 60 s");
  assert.deepEqual([0, 0.4, 47, 134].map(placeWords), ["0 s", "0 s", "47 s", "2 min 14 s"], "the player, for a screen reader");
  assert.deepEqual([134, 48, 62, 3725, 0, null].map(lengthWords), ["2 min 14 s", "48 s", "1 min 2 s", "1 h 2 min", "–", "–"]);
});

test("what happened is the summary, or an honest line without one", () => {
  assert.equal(whatHappened({ summary: " Booked a cut. " }), "Booked a cut.");
  assert.equal(whatHappened({ status: "missed" }), "Missed call");
  assert.equal(whatHappened({ status: "completed" }), "No summary");
});

test("recordings stay hidden without consent, and someone who said no is never offered a call", () => {
  assert.equal(recordingAllowed({ recording_url: "x", metadata: { recording_consent: false } }), false);
  assert.equal(recordingAllowed({ recording_url: "x", metadata: {} }), true);
  assert.equal(recordingAllowed({ recording_allowed: true }), true);
  assert.equal(mayCall({ phone: "+15555550100" }, null), "+15555550100");
  assert.equal(mayCall(null, { from_number: "+15555550101" }), "+15555550101");
  assert.equal(mayCall({ phone: "+15555550100", do_not_call: true }, { from_number: "+15555550100" }), null);
  assert.equal(mayCall({ phone: "+15555550100", do_not_contact: true }, null), null);
  // and the consent record, of the customer and of a number that isn't theirs, before any button shows it
  const view = readFileSync(new URL("../src/calls/CallView.jsx", import.meta.url), "utf8");
  assert.match(view, /const reach = \{ id: wanted \? person\?\.id : undefined, number: wanted && wanted !== person\?\.phone \? wanted : undefined, never: person\?\.do_not_contact \};/);
  assert.match(view, /const number = useMayContact\("call", reach\) === "yes" \? mayCall\(person, whose\) : null;/);
  assert.equal(Object.keys(OUTCOMES).length, 7);
});

test("a transcript is turns, whatever shape it was saved in", () => {
  assert.deepEqual(transcriptTurns([{ who: "assistant", text: "Hi" }, { who: "user", text: "Hello" }]), [{ side: "ai", text: "Hi" }, { side: "caller", text: "Hello" }]);
  assert.deepEqual(transcriptTurns([{ who: "", text: "AI: Hi" }, { who: "", text: "Caller: Hello" }, { who: "", text: "Note: nothing" }]), [{ side: "ai", text: "Hi" }, { side: "caller", text: "Hello" }, { side: "", text: "Note: nothing" }]);
  assert.deepEqual(transcriptTurns([{ who: "user", text: "Hello", at: 4 }]), [{ side: "caller", text: "Hello", at: 4 }], "a time only when one was saved");
});

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

const LISTS = ["TodoList", "CallList", "SpamList"];

test("one title and one row of choices, and no list brings its own", () => {
  assert.equal(src("calls/CallsHub.jsx").match(/<h1/g).length, 1);
  for (const f of [...LISTS, "parts"].map((n) => `calls/${n}.jsx`)) assert.doesNotMatch(src(f), /<h1|PageHead|role="tab/, f);
  assert.equal(existsSync(new URL("../src/calls/AttentionList.jsx", import.meta.url)), false, "To do replaced it");
  assert.match(src("navigation/navConfig.js"), /label: "Calls", icon: "call", badge: "calls", ownTabs: true/);
});

test("no list prints a phone number: it is only on the open call", () => {
  for (const f of LISTS) {
    const text = src(`calls/${f}.jsx`);
    assert.doesNotMatch(text, /formatPhone|tel:/, f);
    assert.doesNotMatch(text, />\{[^}`]*(from_number|to_number|contact_number)/, f);
    assert.doesNotMatch(text, /\?\? \w+\.(contact_number|from_number)/, f);
  }
});

test("nothing is written for a viewer or during the payment stop, and no name for the receptionist is typed in", () => {
  const view = src("calls/CallView.jsx"), hub = src("calls/CallsHub.jsx");
  assert.match(view, /const canWrite = workspace\.role !== "viewer" && !stopped;/);
  assert.match(view, /const quick = !item \|\| !canWrite \? \[\]/, "the buttons on top");
  for (const label of ["Create task", "Schedule callback", "Needs a person", "Mark followed up", "Mark as spam"]) assert.match(view, new RegExp(`canWrite && [^\\n]*"${label}"`), label);
  assert.match(view, /call && canWrite && !\(spamHere && toCheck\) && <Footer/);
  assert.match(view, /const deciding = canSpam && canWrite &&/);
  assert.match(hub, /view === "todo" && !stopped && workspace\.role !== "viewer" && <Button[^\n]*Add callback/);
  for (const f of ["CallsHub", ...LISTS, "CallView", "CallSuggestions", "parts"]) assert.doesNotMatch(src(`calls/${f}.jsx`), /\b(Siva|Lez|Ava)\b/, f);
});

test("spam is decided by the same roles as the review queue, and marking never starts a call", () => {
  const hub = src("calls/CallsHub.jsx"), view = src("calls/CallView.jsx");
  assert.match(hub, /const canSpam = can\("spam"\) && can\("calls"\) && \["owner", "admin", "manager"\]\.includes\(workspace\.role\);/);
  assert.match(view, /if \(!canSpam \|\| !call \|\| call\.direction !== "inbound"\) return null;/, "nobody else reads the incident");
  assert.match(view, /rpc\("zella_call_mark_spam", \{ p_call_id: call\.id, p_spam: yes \}\)/);
  const sql = readFileSync(new URL("../../sql/zella_call_mark_spam.sql", import.meta.url), "utf8");
  assert.doesNotMatch(sql, /insert into public\.(callbacks|outbound_messages|scheduled_actions)/i, "no contact starts from here (REQ-MC-13)");
});

test("a suggestion says what was found in words, for every key the database can save", () => {
  const sql = readFileSync(new URL("../../sql/zella_call_intelligence.sql", import.meta.url), "utf8");
  const keys = [...sql.match(/foreach k in array array\[([^\]]+)\]/)[1].matchAll(/'(\w+)'/g)].map((m) => m[1]);
  assert.deepEqual(keys, ["name", "email", "phone", "service", "preferred_time"]);
  const facts = suggestionFacts({ name: "Nia Example", email: "nia@example.com", phone: "+15555550100", service: "Bridal package", preferred_time: "Friday morning", other_key: "x" });
  assert.deepEqual(facts, ["Name: Nia Example", "Email: nia@example.com", "Phone: given on the call", "Service: Bridal package", "Preferred time: Friday morning"], "never the number in a list, never an unknown key");
  assert.equal(facts.length, keys.length);
  assert.deepEqual(suggestionFacts(null), []);
});

test("what is still open is the text the database saves, or its kind in words", () => {
  const sql = readFileSync(new URL("../../sql/zella_call_intelligence.sql", import.meta.url), "utf8");
  const kinds = [...sql.match(/x ->> 'kind' in \(([^)]+)\)/)[1].matchAll(/'(\w+)'/g)].map((m) => m[1]);
  assert.deepEqual(suggestionOpen([{ kind: "quote", text: "Wants a price for four people" }]), ["Wants a price for four people"]);
  assert.deepEqual(suggestionOpen(kinds.map((kind) => ({ kind }))), ["A call back", "A question", "A quote", "A complaint", "Something else"]);
  assert.deepEqual(suggestionOpen([{ kind: "new_code" }]), ["Something else"]);
  assert.deepEqual(suggestionOpen(null), []);
});

test("a number reads the US way with a hyphen, from one formatter; other countries and extensions keep their own form", () => {
  for (const n of ["+15555550100", "15555550100", "5555550100", "(555) 555 0100", "555-555-0100"]) assert.equal(formatPhoneUs(n), "(555) 555-0100", n);
  assert.equal(formatPhoneUs("+442079460958"), "+44 207 946 0958");
  assert.equal(formatPhoneUs("+1 555 555 0100 ext 45"), "+1 555 555 0100 ext 45");
  assert.equal(formatPhoneUs(null), "");
  for (const f of ["calls/CallView.jsx", "BusinessCallbacks.jsx"]) { assert.match(src(f), /formatPhoneUs\(/, f); assert.doesNotMatch(src(f), /formatPhone\(|>\{cb\.contact_number\}/, f); }
  assert.doesNotMatch(src("BusinessCallbacks.jsx"), /\?\? cb\.contact_number/, "a pop up's title and a new task's name never carry a raw number");
});

test("the phone's bottom strip has its room, and the keyboard's focus stops above it", () => {
  const css = src("styles/phone-nav.css");
  assert.match(css, /pn-has-strip \{ --pn-strip-h: 56px; \}/, "the strip is 46 high with 8 under it");
  assert.match(css, /html\.pn-phone \{[^}]*scroll-padding-bottom: calc\(var\(--pn-bar-h\) \+ var\(--pn-safe\) \+ var\(--pn-strip-h\) \+ var\(--pn-action-h\)/);
});

// Owner, 23 Dec 2026: "transcript is there where is the recording": the box always names both, and a call without a recording says so.
test("the box always says Recording and transcript, and says when no recording is saved", () => {
  const view = readFileSync(new URL("../src/calls/CallView.jsx", import.meta.url), "utf8"), box = readFileSync(new URL("../src/calls/parts.jsx", import.meta.url), "utf8");
  assert.match(box, /const title = "Recording and transcript";/);
  assert.match(box, /\{noRecording && <p /);
  assert.match(view, /noRecording=\{!call\.recording_url && .*"No recording is saved for this call\."/);
});

test("the choices on top have no box, and a click never draws one", () => {
  const hub = readFileSync(new URL("../src/calls/CallsHub.jsx", import.meta.url), "utf8");
  assert.match(hub, /<TabsList variant="line"[^>]*tw:border-0/);
  assert.match(hub, /onPointerDownCapture=\{\(\) => \{ byKeyboard = false;/);
});
