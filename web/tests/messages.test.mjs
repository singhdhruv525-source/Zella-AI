// The CRM's Messages page (D-353): its rules. The page itself is checked in a browser.
import { test } from "node:test";
import assert from "node:assert/strict";
import { messagesWaiting } from "../src/home/homeReads.js";
import { notThereYet, readOldList } from "../src/messages/oldList.js";
import { receptionistName } from "../src/receptionistName.js";
import { goesAt, sentWords, answering, clearDraft, consentRows, consentWords, latestConsents, readConsents, deliveryOf, draftKey, isUnread, listName, listTime, mergeMessages, messageTime, needsPerson, ownWords, openRow, pageTab, lengthHint, readDraft, rowBadge, textParts, saveDraft, sendDraft, sendOutcome, threadItems, sendWords, tabPage, tabsFor } from "../src/messages/messageModel.js";

const keys = (role, over = {}) => tabsFor({ role, ...over }).map((t) => t.key);

test("the choices follow the role table: suggested for anyone who writes, failed for a manager up; no spam before the database file", () => {
  for (const role of ["owner", "admin", "manager"]) assert.deepEqual(keys(role), ["todo", "all", "suggested", "failed", "spam"]);
  assert.deepEqual(keys("staff"), ["todo", "all", "suggested", "spam"]);
  assert.deepEqual(keys("viewer"), ["todo", "all", "spam"]);
  assert.deepEqual(keys("viewer", { basic: true }), ["todo", "all"]);
});

test("a choice's number is what waits in it", () => {
  assert.deepEqual(tabsFor({ role: "owner", todo: 3, suggested: 2, failed: undefined, spam: 1 }).map((t) => [t.label, t.count]), [["To do", 3], ["All", 0], ["Suggested", 2], ["Failed", 0], ["Spam", 1]]);
});

test("the receptionist's name is the business's own, Siva only until it has one", () => {
  assert.equal(receptionistName({ receptionist: { name: "Sophie" } }), "Sophie");
  for (const w of [{}, { receptionist: null }, { receptionist: { name: " " } }]) assert.equal(receptionistName(w), "Siva");
});

test("every old address opens its choice", () => {
  assert.deepEqual(["inbox", "messages", "drafts", "failed"].map((p) => pageTab(p)), ["todo", "todo", "suggested", "failed"]);
  assert.equal(pageTab("inbox", "spam"), "spam");
  assert.deepEqual(["todo", "all", "spam", "suggested", "failed"].map(tabPage), ["inbox", "inbox", "inbox", "drafts", "failed"]);
});

test("a list never shows a phone number", () => {
  assert.equal(listName("Ana Example"), "Ana Example");
  for (const n of ["+15555550101", "(555) 555-0101", null]) assert.equal(listName(n), "No name yet");
  assert.equal(listName(null, { failed: true }), "Name unavailable");
  assert.equal(listName(null, { linked: false, failed: true }), "Unknown contact");
});

test("unread and waiting for a person", () => {
  assert.equal(isUnread({ last_inbound_at: "2026-12-20T10:00:00Z", last_read_at: null }), true);
  assert.equal(isUnread({ last_inbound_at: "2026-12-20T10:00:00Z", last_read_at: "2026-12-20T10:00:00Z" }), false);
  assert.equal(isUnread({ last_inbound_at: null }), false);
  assert.equal(needsPerson({ waiting: true, handover_at: "x" }), true);
  for (const c of [{ waiting: false, handover_at: "x" }, { waiting: true, handover_at: null }, {}]) assert.equal(needsPerson(c), false);
});

test("a new text that waits for contact hours says when it goes, on the business's clock", () => {
  const tz = "America/New_York", now = new Date("2026-12-25T07:00:00Z");   // 2 AM there
  assert.equal(goesAt("2026-12-25T14:00:00Z", tz, now), "Scheduled for 9:00 AM today");
  assert.equal(goesAt("2026-12-26T14:00:00Z", tz, new Date("2026-12-26T01:00:00Z")), "Scheduled for 9:00 AM tomorrow");
  assert.match(goesAt("2026-12-28T14:00:00Z", tz, now), /^Scheduled for 9:00 AM, .*Dec 28/);
  for (const v of [null, undefined, "nonsense", "2026-12-25T06:00:00Z"]) assert.equal(goesAt(v, tz, now), null);
  const at = "2026-12-25T07:00:00Z", m = { sender_type: "agent", created_at: at, metadata: { delivery: "queued", send_after: "2026-12-25T14:00:00Z" } };
  const log = [{ id: "s", direction: "outbound", created_at: at, status: "queued" }];
  assert.equal(deliveryOf(m, { log, live: true, tz, now }).text, "Scheduled for 9:00 AM today");
  assert.equal(deliveryOf(m, { log, live: false, tz, now }).text, "Not sent: not live yet");
  assert.equal(deliveryOf(m, { log: [{ ...log[0], status: "sent" }], live: true, tz, now }).text, "Sent");
  assert.equal(sentWords({ send_after: "2026-12-25T14:00:00Z" }, { what: "Message", tz, live: true, now }), "Message scheduled for 9:00 AM today.");
  assert.equal(sentWords({ send_after: "2026-12-25T14:00:00Z" }, { what: "Message", tz, live: false, now }), "Message queued to send.");
  assert.equal(sentWords({ send_after: null }, { what: "Reply", tz, live: true, now }), "Reply queued to send.");
});

test("what became of a message is read from the text or email it became, never guessed", () => {
  const at = "2026-12-23T10:00:00.123456+00:00";
  const mine = { sender_type: "agent", created_at: at, metadata: { delivery: "queued" } };
  const row = (status, over = {}) => ({ id: "s1", direction: "outbound", created_at: at, status, ...over });
  const say = (status, over = {}, more = {}) => deliveryOf(mine, { log: [row(status, over)], ...more })?.text;
  assert.equal(say("sent"), "Sent");
  assert.equal(say("delivered"), "Delivered");
  assert.equal(say("queued", {}, { live: true }), "Waiting to be sent");
  assert.equal(say("queued", {}, { live: false }), "Not sent: not live yet");
  assert.equal(say("dry_run"), "Not sent: not live yet");
  assert.equal(say("queued", { metadata: { send_unknown: true } }, { live: true }), "Delivery not confirmed");
  for (const code of ["not_sent_in_time", "allowance_used", "no_own_number", "texting_registration_not_approved", "message_only"]) assert.doesNotMatch(say("failed", { metadata: { error: code } }), /_|contact Zella Voice$/, code);
  assert.match(say("failed", { metadata: { error: "Telnyx returned 400 (code 40300)." } }), /^Not sent\. This person opted out of texts/);
  assert.doesNotMatch(say("failed", { metadata: { error: "raw: 555-0101 rejected" } }), /555/);
  assert.equal(deliveryOf(mine, { log: [row("failed", { created_at: "2026-12-23T10:00:01+00:00" })] }).text, "Waiting to be sent", "another message's failure is not this one's");
  assert.equal(deliveryOf({ ...mine, sender_type: "ai", metadata: { sms_id: "s1" } }, { log: [row("sent", { created_at: "x" })] }).text, "Sent");
  assert.equal(deliveryOf({ ...mine, sender_type: "customer" }, { log: [row("received")] }), null);
  assert.equal(deliveryOf({ sender_type: "agent", created_at: at, metadata: {} }), null);
  assert.equal(deliveryOf(mine, { log: null }), null, "records that couldn't be read say nothing");
  assert.equal(deliveryOf(mine, { log: [], since: "2026-12-23T11:00:00Z" }), null, "older than the records read");
});

test("no answer is never called a failure; a refusal is", () => {
  assert.equal(sendOutcome({ error: null, status: 200 }), "sent");
  assert.equal(sendOutcome({ error: { message: "TypeError: Failed to fetch", code: "" }, status: 0 }), "unsure");
  for (const status of [408, 500, 502, 504]) assert.equal(sendOutcome({ error: { message: "upstream" }, status }), "unsure");
  assert.equal(sendOutcome({ error: { message: "OPTED_OUT", code: "P0001" }, status: 400 }), "refused");
  assert.equal(sendOutcome({ error: { message: "x", code: "XX000" }, status: 500 }), "refused", "the database answered, so it undid it");
  assert.equal(sendOutcome({ error: { message: "no function", code: "PGRST202" }, status: 404 }), "refused");
  assert.match(sendWords({ message: "OPTED_OUT" }, () => "other"), /asked not to be contacted/);
  assert.equal(sendWords({ message: "SOMETHING" }, () => "other"), "other");
});

test("a half typed message is kept until it is sent or emptied", () => {
  saveDraft("me|biz|c1", { body: "Hi Ana, Fri" });
  saveDraft("me|biz|c2", { body: "Another" });
  assert.equal(readDraft("me|biz|c1").body, "Hi Ana, Fri");
  assert.deepEqual(readDraft("you|biz|c1"), {}, "nobody else's");
  saveDraft("me|biz|c1", { body: " " });
  assert.deepEqual(readDraft("me|biz|c1"), {});
  clearDraft("me|biz|c2");
  assert.deepEqual(readDraft("me|biz|c2"), {});
});

test("consent in words: an opt out in either place wins", () => {
  const p = { do_not_contact: false, do_not_sms: false, do_not_email: false };
  assert.equal(consentWords("sms", p, "opted_in"), "Agreed to texts");
  assert.equal(consentWords("sms", p, null), "", "nothing recorded, nothing claimed");
  assert.equal(consentWords("sms", p, "opted_out"), "Opted out of texts");
  assert.equal(consentWords("email", { ...p, do_not_email: true }, "opted_in"), "Opted out of emails");
  assert.equal(consentWords("instagram", p, "opted_in"), "");
});

test("times are the business's own, today's without the day", () => {
  const now = new Date("2026-12-23T15:00:00Z"), tz = "America/New_York", plain = (s) => s.replace(/\s?[EP][SD]?T$/, "");
  assert.equal(plain(listTime("2026-12-23T13:12:00Z", tz, now)), "8:12 AM");
  assert.equal(listTime("2026-12-23T04:30:00Z", tz, now), "Yesterday", "11:30 PM the day before in New York");
  assert.equal(listTime("2026-12-20T15:00:00Z", tz, now), "Sun, Dec 20");
  assert.equal(listTime(null, tz, now), "");
  assert.equal(plain(messageTime("2026-12-21T14:00:00Z", tz, now)), "Mon, Dec 21, 9:00 AM");
});

test("the open conversation keeps its newest copy, whichever read brought it", () => {
  const v = (updated_at, more = {}) => ({ id: "1", updated_at, ...more });
  const noon = v("2026-12-23T12:00:00Z"), later = v("2026-12-23T13:00:00Z"), earlier = v("2026-12-23T11:00:00Z");
  assert.equal(openRow(null, noon, undefined), noon);
  assert.equal(openRow(noon, noon, earlier), noon, "an older list row never replaces it");
  assert.equal(openRow(noon, noon, later), later);
  assert.equal(openRow(later, noon, undefined), later, "nor does an older read of its own");
  const same = v("2026-12-23T12:00:00Z");
  assert.equal(openRow(noon, same, undefined), same, "equal versions: the newest read");
  assert.equal(openRow(null, null, later), null, "never the list's copy alone");
});

test("messages from several reads: each once, oldest first, none dropped", () => {
  const m = (id, s) => ({ id, created_at: `2026-12-23T10:00:0${s}Z` });
  assert.deepEqual(mergeMessages([m("b", 2), m("c", 3)], [m("d", 4), m("c", 3), m("a", 1)]).map((x) => x.id), ["a", "b", "c", "d"]);
});

test("the team's notes sit among the messages; one older than what is loaded waits, unless there is nothing earlier", () => {
  const at = (id, h) => ({ id, created_at: `2026-12-23T1${h}:00:00Z` });
  const ids = (more) => threadItems([at("a", 2), at("b", 4)], [at("old", 1), at("n", 3)], more).map((x) => `${x.id}${x.note ? "*" : ""}`);
  assert.deepEqual(ids(true), ["a", "n*", "b"]);
  assert.deepEqual(ids(false), ["old*", "a", "n*", "b"]);
  assert.deepEqual(threadItems([], [at("n", 3)], false).length, 1);
});

const key = (n) => draftKey("me", "biz", n);
const script = (...answers) => { const ids = []; return { ids, send: async (id) => { ids.push(id); const a = answers[ids.length - 1]; if (a instanceof Error) throw a; return a; } }; };
const quick = { waits: [0, 0], newId: (() => { let n = 0; return () => `r${++n}`; })(), words: (e) => `because ${e.message}` };
const LOST = { error: { message: "Failed to fetch", code: "" }, status: 0 };

test("a send with no answer is asked again with the same id, and counts once", async () => {
  saveDraft(key("s1"), { body: "Hello" });
  const s = script(LOST, new Error("offline"), { data: { result: "already" }, error: null, status: 200 });
  assert.deepEqual(await sendDraft(key("s1"), s.send, quick), { result: "sent", data: { result: "already" } });
  assert.equal(new Set(s.ids).size, 1);
  assert.equal(s.ids.length, 3);
  assert.deepEqual(readDraft(key("s1")), {});
});

test("still no answer: the text is kept and locked, never called failed, and Check again uses the same id", async () => {
  saveDraft(key("s2"), { body: "Hello" });
  const s = script(LOST, LOST, LOST);
  assert.deepEqual(await sendDraft(key("s2"), s.send, quick), { result: "unsure" });
  assert.equal(readDraft(key("s2")).state, "unsure");
  assert.equal(readDraft(key("s2")).body, "Hello");
  const denied = script({ error: { message: "NOT_ALLOWED", code: "P0001" }, status: 400 });
  assert.deepEqual(await sendDraft(key("s2"), denied.send, quick), { result: "unsure" }, "a lost role says nothing about the first try");
  const again = script({ data: { result: "already" }, error: null, status: 200 });
  assert.equal((await sendDraft(key("s2"), again.send, quick)).result, "sent");
  assert.deepEqual([...new Set([...s.ids, ...denied.ids, ...again.ids])].length, 1);
});

test("a refusal keeps the text, says why, and the next try is a new send", async () => {
  saveDraft(key("s3"), { body: "Hello" });
  const s = script({ error: { message: "OPTED_OUT", code: "P0001" }, status: 400 });
  assert.equal((await sendDraft(key("s3"), s.send, quick)).result, "refused");
  assert.deepEqual([readDraft(key("s3")).body, readDraft(key("s3")).error, readDraft(key("s3")).request, readDraft(key("s3")).state], ["Hello", "because OPTED_OUT", null, ""]);
  const t = script({ data: {}, error: null, status: 200 });
  await sendDraft(key("s3"), t.send, quick);
  assert.notEqual(t.ids[0], s.ids[0]);
});

test("a second press while it is being sent does nothing", async () => {
  saveDraft(key("s4"), { body: "Hello" });
  let done; const first = sendDraft(key("s4"), () => new Promise((r) => { done = r; }), quick);
  assert.equal(await sendDraft(key("s4"), () => assert.fail("sent twice"), quick), null);
  done({ data: {}, error: null, status: 200 });
  assert.equal((await first).result, "sent");
});

// a stand-in for the browser's Supabase reads, over rows in memory
function table(rows) {
  const asked = [];
  const from = () => {
    let out = rows; const q = {};
    const keep = (name, f) => (...a) => { asked.push([name, ...a]); out = out.filter((r) => f(r, ...a)); return q; };
    const list = (v) => v.replace(/[()]/g, "").split(",");
    Object.assign(q, { select: () => q, eq: keep("eq", (r, c, v) => r[c] === v), neq: keep("neq", (r, c, v) => r[c] !== v), not: keep("not", (r, c, op, v) => (op === "is" ? r[c] !== null : !list(v).includes(r[c]))),
      order: () => q, limit: (n) => Promise.resolve({ data: out.slice(0, n) }), range: (a, b) => Promise.resolve({ data: out.slice(a, b + 1) }), then: (done) => done({ data: out }) });
    return q;
  };
  return { from, asked };
}
const convo = (id, channel, over = {}) => ({ id, business_id: "biz", channel, status: "open", ai_handled: false, handover_at: "t", last_message_at: "t", ...over });
const ROWS = [convo("1", "sms"), convo("2", "email"), convo("3", "call"), convo("4", "instagram"), convo("5", "sms", { status: "closed" }), convo("6", "sms", { ai_handled: true }), convo("7", "sms", { handover_at: null }), convo("8", "sms", { business_id: "other" })];

test("the menu counts the To do list's own column, of this business only", async () => {
  const rows = [{ id: "1", business_id: "biz", waiting: true }, { id: "2", business_id: "biz", waiting: false }, { id: "3", business_id: "other", waiting: true }];
  assert.deepEqual((await messagesWaiting(table(rows).from().select(), "biz")).data.map((r) => r.id), ["1"]);
});

test("before the database file is there: the conversations themselves, a page at a time, without calls", async () => {
  assert.equal(notThereYet("PGRST202"), true);
  for (const code of ["P0001", "42501", "", undefined]) assert.equal(notThereYet(code), false, "any other failure stays a failure");
  const read = async (args, limit = 50, after = null) => { const { data } = await readOldList(table(ROWS), { business: "biz", channel: "all", show: "all", ...args }, limit, after); return [data.rows.map((r) => r.id).join(""), data.next, data.has_social]; };
  assert.deepEqual(await read({}), ["124567", null, true]);
  assert.deepEqual(await read({ channel: "sms" }), ["1567", null, true]);
  assert.deepEqual(await read({ channel: "social" }), ["4", null, true]);
  assert.deepEqual(await read({ show: "todo" }), ["124", null, true]);
  assert.deepEqual(await read({}, 4), ["1245", { n: 4 }, true]);
  assert.deepEqual(await read({}, 4, { n: 4 }), ["67", null, true]);
});

test("words written for everyone, in this business's own", () => {
  const say = (t, client = "client") => ownWords(t, { receptionist: "Siva", client, clients: `${client}s` });
  assert.equal(say("The AI receptionist handed this conversation to the team: the customer asked for a person."), "Siva handed this conversation to the team: the client asked for a person.");
  assert.equal(say("The AI receptionist handed this conversation to the team: the AI was not sure of the answer."), "Siva handed this conversation to the team: Siva was not sure of the answer.");
  assert.equal(say("A team member took over from the AI receptionist."), "A team member took over from Siva.");
  assert.equal(say("The customer's phone number isn't valid. Check the number"), "The client's phone number isn't valid. Check the number");
  assert.equal(say("Customers and a customer", "owner"), "Owners and an owner");
  assert.equal(ownWords("the AI receptionist", { receptionist: "$& Co" }), "$& Co", "a name is never a pattern");
});

// the owner's rule, 23 Dec 2026 (D-369)
test("who answers: the receptionist by itself, or a person, and then it only suggests", () => {
  const who = (c, assignee) => { const a = answering({ channel: "sms", status: "open", ai_handled: false, ...c }, { receptionist: "Sophie", assignee }); return [a.who, a.label, a.more]; };
  const only = "Sophie suggests replies only.";
  assert.deepEqual(who({ ai_handled: true }), ["siva", "Handled by Sophie", "Sending a message takes over the conversation."]);
  assert.deepEqual(who({ assigned_to: "u", handover_at: "t", waiting: true }, "Maya Example"), ["person", "Assigned to Maya Example", only]);
  assert.deepEqual(who({ handover_at: "t", waiting: true }), ["person", "Waiting for a person", only]);
  assert.deepEqual(who({}), ["team", "Handled by your team", only]);
  assert.deepEqual(who({ channel: "instagram" }), ["team", "Handled by your team", ""], "nothing is suggested where it can't be sent");
  assert.equal(who({ status: "closed", ai_handled: true })[1], "Done");
});

test("one badge a row, the most pressing one", () => {
  const badge = (c, assignee) => rowBadge({ status: "open", ...c }, { receptionist: "Sophie", assignee })[0];
  assert.equal(badge({ waiting: true, handover_at: "t" }), "Needs a person");
  assert.equal(badge({ waiting: true, handover_at: "t" }, "Maya Example"), "Assigned to Maya");
  assert.equal(badge({ waiting: true }), "Needs a reply");
  assert.equal(badge({ ai_handled: true }), "Handled by Sophie");
  assert.equal(badge({ handover_at: "t" }), "Answered", "a person answered, so nobody is needed any more");
  assert.equal(badge({ spam: "review", waiting: false, priority: "urgent" }), "Needs review");
  assert.equal(badge({ spam: "spam" }), "Spam");
  assert.equal(badge({ status: "closed" }), "Done");
});

test("how many texts a message counts as", () => {
  const n = (c, t = "a") => textParts(t.repeat(c));
  assert.deepEqual([n(1), n(160), n(161), n(306), n(307)], [1, 1, 2, 2, 3]);
  assert.deepEqual([textParts("a".repeat(69) + "ü"), n(35, "😀"), n(36, "😀"), textParts("ł" + "a".repeat(70))], [1, 1, 2, 2], "an emoji, or a letter outside the basic alphabet, makes texts shorter");
  assert.equal(textParts("€".repeat(81)), 2, "a euro sign takes two places");
  assert.equal(lengthHint("Hi"), "");
  assert.equal(lengthHint("a".repeat(188)), "188 characters, counts as at least 2 texts");
});

test("their calls sit among the messages, in order", () => {
  assert.deepEqual(threadItems([{ id: "a", created_at: "2026-12-23T10:00:00Z" }], [], false, [{ id: "c", created_at: "2026-12-23T09:00:00Z" }]).map((x) => [x.id, Boolean(x.call)]), [["c", true], ["a", false]]);
});

test("the newest consent record of each channel, read as the database reads it", () => {
  const now = Date.parse("2026-12-24T12:00:00Z"), row = (channel, status, recorded_at, more) => ({ channel, status, recorded_at, evidence: {}, ...more });
  assert.deepEqual(latestConsents([], now), {});
  assert.deepEqual(latestConsents([row("sms", "opted_in", "2026-12-20T10:00:00Z"), row("sms", "opted_out", "2026-12-01T10:00:00Z"), row("call", "opted_out", "2026-12-02T10:00:00Z")], now), { sms: "opted_in", call: "opted_out" });
  const same = "2026-12-20T10:00:00Z";
  for (const rows of [["opted_in", "opted_out"], ["opted_out", "opted_in"]]) assert.equal(latestConsents(rows.map((s) => row("email", s, same)), now).email, "opted_out", "an opt out first at the same moment");
  assert.equal(latestConsents([row("sms", "opted_in", "2027-01-01T00:00:00Z"), row("sms", "opted_out", same)], now).sms, "opted_out", "an opt in dated in the future doesn't count yet");
  assert.equal(latestConsents([row("sms", "opted_out", "2027-01-01T00:00:00Z"), row("sms", "opted_in", same)], now).sms, "opted_out", "an opt out counts whatever its date");
  assert.equal(latestConsents([row("sms", "opted_in", "2026-12-22T00:00:00Z", { evidence: { merged_at: "2026-12-21T00:00:00Z" } }), row("sms", "opted_out", same)], now).sms, "opted_out", "an opt in a merge brought in, dated after it");
});

test("whose consent records: the customer's own, and their number's and address's", () => {
  assert.equal(consentRows({ id: "c1", phone: "+1 (555) 555-0101", email: "Ana@Example.com" }), 'customer_id.eq.c1,phone_digits.eq.5555550101,email_lower.eq."ana@example.com"');
  assert.equal(consentRows({ id: "c1", phone: "", email: null }), "customer_id.eq.c1");
  assert.equal(consentRows({ id: "c1", email: 'a"b\\,c@example.com' }), 'customer_id.eq.c1,email_lower.eq."a\\"b\\\\,c@example.com"', "an address can't end the filter early");
});

test("each channel's consent is read by itself, so records of one never hide another's opt out; a read cut short is never a yes", async () => {
  const row = (channel, status, day, more) => ({ channel, status, recorded_at: new Date(Date.UTC(2026, 0, day)).toISOString(), evidence: {}, ...more });
  // the tables' own answer, made up: what was asked for, newest first, at most the limit
  const client = (rows, error = null) => ({ from: () => { const eq = {}; let max = Infinity; const order = []; const b = {
    select: () => b, or: () => b, eq: (k, v) => { eq[k] = v; return b; }, in: (k, v) => { eq[k] = v; return b; }, order: (k, o) => { order.push([k, o.ascending]); return b; }, limit: (n) => { max = n; return b; },
    then: (ok, no) => Promise.resolve({ error, data: error ? null : rows.filter((r) => [eq.channel].flat().includes(r.channel)).sort((x, y) => { for (const [k] of order) { if (x[k] !== y[k]) return x[k] < y[k] ? 1 : -1; } return 0; }).slice(0, max) }).then(ok, no) }; return b; } });
  const read = (rows, error) => readConsents(client(rows, error), "b1", { id: "c1", phone: "+15555550101" }, Date.UTC(2026, 11, 24));
  const calls = Array.from({ length: 300 }, (_, i) => row("call", "opted_in", 10 + (i % 300)));
  assert.deepEqual(await read([row("sms", "opted_out", 1), ...calls]), { call: "opted_in", sms: "opted_out" });
  assert.deepEqual(await read([]), {});
  assert.equal((await read([row("sms", "opted_in", 5), row("sms", "opted_out", 5)])).sms, "opted_out", "the same moment");
  const later = Array.from({ length: 300 }, (_, i) => row("sms", "opted_in", 400 + i));   // all dated in the future: none counts, and older ones weren't read
  await assert.rejects(read([row("sms", "opted_out", 1), ...later]), /cut short/);
  await assert.rejects(read([], new Error("down")), /down/);
  assert.equal(await readConsents(client([]), "b1", null), null);
});
