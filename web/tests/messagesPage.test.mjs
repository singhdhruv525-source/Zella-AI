// The Messages page's data flow and what its source must keep (it was BusinessInbox.jsx until D-353).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import { replyBlock, supportProblems } from "../src/crm/inbox.js";
import { notThereYet } from "../src/messages/oldList.js";
import { receptionistName } from "../src/receptionistName.js";
import * as model from "../src/messages/messageModel.js";

const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const page = read("messages/MessagesPage.jsx"), pane = read("messages/ConversationPane.jsx");

// The page's own code up to its JSX, run with a small stand-in for React (no DOM, no database).
test("paging keeps the open conversation, its client and whether a reply is allowed", async () => {
  const start = page.indexOf("export function MessagesPage(");
  const body = page.slice(start, page.indexOf("\n  // ---------- Opening and going back", start)).replace("export function", "function");
  const people = { ana: { id: "ana", first_name: "Ana", phone: "+15555550101" }, ben: { id: "ben", first_name: "Ben", phone: "+15555550102" } };
  const row = (id, customer_id, more = {}) => ({ id, at: "t", row: { id, customer_id, channel: "sms", ...more } });
  const list = { rows: [row("1", "ana")], data: { unread: { sms: 1 } }, reload() {} };
  let own = null;
  const states = [], loads = [], asked = [];
  let s, l, pending;
  const context = vm.createContext({
    ...model, receptionistName, supportProblems, notThereYet, PAGE: 50, makeTerm: () => (k) => k, todayInput: () => "2026-12-23", rangeBounds: () => null,
    useRef: (v) => ({ current: v }), useEffect() {}, useStopped: () => false, useRoster: () => ({ nameOf: {}, list: [] }), useSettled: (v) => v, useServerPages: () => list,
    useState: (first) => { const i = s++; if (!(i in states)) states[i] = first; return [states[i], (v) => { states[i] = v; }]; },
    useLoad(loader, deps) {
      const i = l++, before = loads[i];
      if (!before || deps.some((d, n) => !Object.is(d, before.deps[n]))) {
        const entry = loads[i] = { deps, loading: true, data: before?.data ?? null, reload() {} };
        pending.push(loader().then((data) => { entry.data = data; entry.loading = false; }));
      }
      return loads[i];
    },
    loadPeople: async (ids) => { asked.push([...ids]); return Object.fromEntries(ids.map((id) => [id, people[id]])); },
    supabase: {
      rpc: async () => ({ data: [] }),
      from: (t) => ({ select: () => ({ eq: () => (t === "integrations" ? Promise.resolve({ data: [{ provider: "telnyx", status: "active" }] }) : { eq: () => ({ maybeSingle: async () => ({ data: own }) }) }) }) }),
    },
  });
  const run = vm.runInContext(`${body}\n return { current, ready, personStatus, integrations, person: people.data?.[current?.customer_id] ?? null, setSelected };\n}\nMessagesPage`, context);
  const render = () => { s = l = 0; pending = []; return run({ workspace: { id: "biz", timezone: "UTC", role: "owner" }, onTab() {}, page: "inbox", list: "all" }); };
  const settle = async () => { for (let n = 0; n < 4; n++) { render(); await Promise.all(pending); } return render(); };

  own = { id: "1", customer_id: "ana", channel: "sms", updated_at: "2026-12-23T12:00:00Z" };
  (await settle()).setSelected({ id: "1", row: list.rows[0].row });
  const open = await settle();
  assert.equal(open.person, people.ana);
  assert.equal(open.ready, true);
  assert.deepEqual(asked.at(-1), ["ana"], "asked for once");

  list.rows = [row("2", "ben")]; list.data = {};
  const later = await settle();
  assert.deepEqual(asked.at(-1), ["ana", "ben"]);
  assert.equal(later.current.id, "1");
  assert.equal(later.person, people.ana);
  assert.equal(replyBlock({ channel: "sms", person: later.person, personStatus: later.personStatus, integrations: later.integrations }), null);

  list.rows = [row("1", "ana", { updated_at: "2026-12-23T13:00:00Z", ai_handled: true })]; list.data = {};
  assert.equal((await settle()).current.ai_handled, true, "the list's newer copy is used");
  list.rows = []; list.data = {};
  assert.equal((await settle()).person, people.ana, "an empty page keeps the client too");
  render().setSelected(null);
  assert.equal((await settle()).current, null);
  assert.deepEqual(asked.at(-1), []);
});

test("nothing is written by opening the page, and a send only comes from a form or its button", () => {
  assert.doesNotMatch(page, /zella_inbox_(mark_read|reply|update|handover)|zella_message_send|zella_decide_draft/);
  assert.equal((pane.match(/zella_message_send/g) ?? []).length, 1);
  assert.match(read("messages/Composer.jsx"), /<form onSubmit=\{submit\}/);
  assert.doesNotMatch(read("messages/Composer.jsx"), /useEffect/);
  for (const f of ["ConversationPane", "NewMessage"]) assert.match(read(`messages/${f}.jsx`), /p_request_id: request/);
});

test("contact buttons follow the opt outs, and wait until this person's preferences have loaded", () => {
  assert.match(pane, /const fresh = personStatus === "ok" && Boolean\(person\) && !person\.do_not_contact;/);
  assert.match(pane, /fresh && person\.phone && !person\.do_not_call && \["call", "Call", `tel:\$\{person\.phone\}`\]/);
  assert.match(pane, /fresh && person\.phone && !person\.do_not_sms && \["sms", "Text", `sms:\$\{person\.phone\}`\]/);
  assert.match(pane, /fresh && person\.email && !person\.do_not_email && \["mail", "Email", `mailto:\$\{person\.email\}`\]/);
});

test("opening marks it read once, says so when that fails, and a late answer only refreshes the list", () => {
  assert.match(pane, /let live = true;\n\s+\/\/[^\n]*\n\s+if \(isUnread\(c\) && canWrite\) opening\.current = supabase\.rpc\("zella_inbox_mark_read", \{ p_conversation_id: c\.id, p_read: true \}\)\.then\(/);
  assert.match(pane, /if \(readFailed\) \{ if \(live\) setError\([^\n]*\} else if \(live\) onChanged\(\); else onListChanged\(\); \}\)\.catch\(\(\) => \{ if \(live\) setError\([^\n]*\n\s+return \(\) => \{ live = false; \};/);
  assert.match(page, /onChanged=\{refreshConversation\} onListChanged=\{reload\}/);
});

test("Mark unread waits for that read, and is offered only where the client wrote and it is read", () => {
  assert.match(pane, /await opening\.current; return supabase\.rpc\("zella_inbox_mark_read", \{ p_conversation_id: c\.id, p_read: false \}\)/);
  assert.match(pane, /const canUnread = canWrite && c\.last_inbound_at && !isUnread\(c\);/);
});

test("a thrown failure never leaves the actions locked", () => {
  assert.match(pane, /let failure;\n    try \{ \(\{ error: failure \} = await work\(\)\); \} catch \(e\) \{ failure = e; \}\n    if \(failure\) \{ setBusy\(""\);/);
});

test("who answers: closed, the receptionist, a real take over, or the team; back only when it had it before", () => {
  assert.match(pane, /closed \? <StatusBadge>Closed<\/StatusBadge>\n\s+: c\.ai_handled \? [^\n]*is answering[^\n]*\n\s+: c\.handover_at \? [^\n]*A person took over[^\n]*\n\s+: <StatusBadge>Your team replies to this one<\/StatusBadge>/);
  assert.match(pane, /c\.ai_handled \? "Take over" : c\.handover_at \? `Hand back to \$\{receptionist\}` : `Hand to \$\{receptionist\}`/);
  assert.match(pane, /You took over from \$\{receptionist\}\.` : c\.handover_at \? `Handed back to \$\{receptionist\}\.` : `Handed to \$\{receptionist\}\.`/);
});

test("the receptionist is never named by hand", () => {
  for (const f of ["MessagesPage", "ConversationPane", "Suggested", "SendingFailed", "NewMessage", "Composer"]) assert.doesNotMatch(read(`messages/${f}.jsx`), /\b(Ava|Lez|Siva)\b/, f);
});

test("Messages draws its own tabs: no second row of links, one title, and the four addresses open the one page", () => {
  assert.match(read("navigation/navConfig.js"), /id: "messages", [^\n]*ownTabs: true/);
  assert.match(read("navigation/CrmHeader.jsx"), /!item \|\| item\.ownTabs \|\|/);
  assert.equal((page.match(/<h1/g) ?? []).length, 1);
  assert.match(read("BusinessApp.jsx"), /\["inbox", "messages", "drafts", "failed"\]\.includes\(key\) && \(\s*<MessagesPage key=\{workspace\.id\}/);
  assert.match(read("BusinessSettings.jsx"), /<MessagesPage embedded key=\{w\.id\}/);
});

test("on a phone the reply box and why there is none are pinned above the bar and the waiting caller, never under them", () => {
  const css = read("styles/phone-nav.css");
  assert.match(css, /\.pn-pin \{ position: sticky; bottom: 0;/);
  assert.match(css, /html\.pn-phone:not\(\.pn-kb\) \.pn-pin \{ bottom: calc\(var\(--pn-bar-h\) \+ var\(--pn-safe\) \+ var\(--pn-strip-h\) \+ 4px\);/);
  assert.match(pane, /<Composer className="pn-pin /);
  assert.match(pane, /<div data-blocked className="pn-pin /);
  assert.doesNotMatch(page, /<Card className="tw:grid[^"]*tw:overflow-hidden/, "a hidden overflow would unpin it");
});

test("before the database file is there the list still loads, and what it can't do is not offered", () => {
  assert.match(page, /if \(!old && notThereYet\(list\.code\)\) setOld\(true\);/);
  assert.match(page, /const newButton = canWrite && !old && /);
  assert.match(page, /LIST_TABS\.includes\(tab\) && !old && <DateRangePicker/);
  assert.match(page, /\{!old && <InputGroup /);
  assert.match(page, /canReply=\{!old\}/);
});
