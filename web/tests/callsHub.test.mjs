// The Calls item (ARCHITECTURE 18.4b, D-353): its tabs, their addresses, and the words its list shows.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { formatPhoneUs } from "../src/lib/format.js";
import { CALL_PAGES, callHref, callIn, filterOf, listArgs, missingFunction, tabHref, tabIn, tabsFor } from "../src/calls/callsHub.js";
import { DEFAULT_RECEPTIONIST, OUTCOMES, callerName, lengthWords, mayCall, placeWords, receptionistOf, suggestionFacts, suggestionOpen, recordingAllowed, resultWords, transcriptTurns, whatHappened, whenWords } from "../src/calls/callWords.js";

const ID = "0c000000-0000-4000-8000-000000000001", TZ = "America/New_York";
const all = () => true;

test("one page, five tabs, each only for someone who has its page, with real counts only", () => {
  assert.deepEqual(tabsFor(all, { missed: 2, attention: 1, callbacks: 0 }).map((t) => [t.label, t.count]), [["All", 0], ["Missed", 2], ["Needs attention", 1], ["Callbacks", 0], ["Transcripts", 0]]);
  assert.deepEqual(tabsFor((p) => p !== "calls" && p !== "transcripts", {}).map((t) => t.id), ["attention", "callbacks"], "a plan without calls keeps its two pages");
  assert.deepEqual(CALL_PAGES, ["calls", "attention", "callbacks", "transcripts"]);
});

test("the addresses are the ones the pages always had, and an open call is in the address", () => {
  assert.deepEqual(["all", "missed", "attention", "callbacks", "transcripts"].map((t) => tabHref("/app", t)), ["/app/calls", "/app/calls?show=missed", "/app/attention", "/app/callbacks", "/app/transcripts"]);
  assert.equal(callHref("/app", "all", ID), `/app/calls?call=${ID}`);
  assert.equal(callHref("/app", "missed", ID), `/app/calls?show=missed&call=${ID}`);
  assert.equal(tabIn("/app/calls", "calls", "?show=missed", "/app"), "missed");
  assert.equal(tabIn("/app/calls", "calls", "?show=other", "/app"), "all");
  assert.equal(tabIn("/app/transcripts", "transcripts", "?show=missed", "/app"), "transcripts");
});

test("a page kept in the background never reads another page's address; only a real id opens a call", () => {
  assert.equal(callIn("/app/calls", "calls", `?call=${ID}`, "/app"), ID);
  assert.equal(callIn("/app/calls/", "calls", `?call=${ID.toUpperCase()}`, "/app"), ID);
  assert.equal(callIn("/app/attention", "calls", `?call=${ID}`, "/app"), null);
  assert.equal(tabIn("/app/attention", "calls", "?show=missed", "/app"), "all");
  assert.equal(callIn("/app/calls", "calls", "?call=1%20or%201", "/app"), null);
});

test("the Missed tab is always missed calls; a filter that isn't on the tab is dropped", () => {
  assert.equal(filterOf("missed", "ai"), "missed");
  assert.equal(filterOf("all", "missed"), "all", "missed has its own tab there");
  assert.equal(filterOf("transcripts", "missed"), "missed");
  assert.equal(filterOf("all", "nonsense"), "all");
});

test("days are the business's own, whole days; before the search is installed neither is sent", () => {
  const args = listArgs({ businessId: "b", tab: "all", filter: "ai", search: " Ana ", range: { from: "2026-11-01", to: "2026-11-02" }, tz: TZ, basic: false });
  assert.deepEqual(args, { p_business_id: "b", p_filter: "ai", p_transcripts_only: false, p_search: "Ana", p_from: "2026-11-01T04:00:00.000Z", p_to: "2026-11-03T05:00:00.000Z" }, "the clocks go back that Sunday");
  assert.deepEqual(listArgs({ businessId: "b", tab: "transcripts", filter: "all", search: "Ana", range: null, tz: TZ, basic: true }), { p_business_id: "b", p_filter: "all", p_transcripts_only: true });
  assert.ok(missingFunction({ code: "PGRST202" }) && missingFunction({ code: "42883" }) && !missingFunction({ code: "500" }) && !missingFunction(null));
});

test("a caller is a name, never a phone number", () => {
  assert.equal(callerName("Ana Example"), "Ana Example");
  for (const n of [null, "", "+1 (555) 555-0100", "5555550100"]) assert.equal(callerName(n), "Unknown caller");
});

test("the receptionist is the business's own; without a name, the starting name", () => {
  assert.equal(receptionistOf({ receptionist: { name: " Nora " } }), "Nora");
  assert.equal(DEFAULT_RECEPTIONIST, "Siva", "owner, 23 Dec 2026");
  for (const w of [{}, { receptionist: null }, { receptionist: { name: " " } }]) assert.equal(receptionistOf(w), DEFAULT_RECEPTIONIST);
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
  assert.equal(whatHappened({ status: "missed" }), "No message left");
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
  assert.equal(Object.keys(OUTCOMES).length, 7);
});

test("a transcript is turns, whatever shape it was saved in", () => {
  assert.deepEqual(transcriptTurns([{ who: "assistant", text: "Hi" }, { who: "user", text: "Hello" }]), [{ side: "ai", text: "Hi" }, { side: "caller", text: "Hello" }]);
  assert.deepEqual(transcriptTurns([{ who: "", text: "AI: Hi" }, { who: "", text: "Caller: Hello" }, { who: "", text: "Note: nothing" }]), [{ side: "ai", text: "Hi" }, { side: "caller", text: "Hello" }, { side: "", text: "Note: nothing" }]);
});

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("one title and one row of tabs: no tab brings its own, and the shell adds no second row", () => {
  assert.equal(src("calls/CallsHub.jsx").match(/<h1/g).length, 1);
  for (const f of ["calls/CallList.jsx", "calls/AttentionList.jsx", "BusinessCallbacks.jsx"]) assert.doesNotMatch(src(f), /<h1|PageHead|role="tab/, f);
  assert.match(src("navigation/navConfig.js"), /label: "Calls", icon: "call", badge: "attention", ownTabs: true/);
});

test("no list prints a phone number: it is only behind Call", () => {
  const callbacks = src("BusinessCallbacks.jsx");
  for (const [f, text] of [["CallList", src("calls/CallList.jsx")], ["AttentionList", src("calls/AttentionList.jsx")], ["Callbacks", callbacks.slice(callbacks.indexOf("export function CallbacksPage("))]]) {
    assert.doesNotMatch(text, /formatPhone/, f);
    assert.doesNotMatch(text, />\{[^}`]*(from_number|contact_number)/, f);
    assert.doesNotMatch(text, /\?\? c\.contact_number/, f);
  }
});

test("nothing is written for a viewer or during the payment stop, and no name for the receptionist is typed in", () => {
  const view = src("calls/CallView.jsx");
  assert.match(view, /const canWrite = workspace\.role !== "viewer" && !stopped;/);
  assert.match(src("calls/AttentionList.jsx"), /show === "open" && canWrite && <Button/);
  for (const f of ["CallsHub", "CallList", "CallView", "AttentionList", "CallSuggestions"]) assert.doesNotMatch(src(`calls/${f}.jsx`), /\b(Siva|Lez|Ava)\b/, f);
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
