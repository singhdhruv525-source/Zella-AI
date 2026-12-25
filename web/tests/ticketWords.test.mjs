// What a support ticket says reaches only an admin with Support access (support.manage); audit of 25 Dec 2026. The server leaves the words out of the audit
// record it sends and out of old alerts (owner-provision-business/ticket_words.ts, sql/zella_ticket_subjects.sql); each screen says so in a plain sentence,
// never with an empty state that looks like "nothing".
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { TICKET_WORDS_HIDDEN, TICKET_WORDS_NEED_SUPPORT, alertsLeftOutText, auditLinesFor, exportLeftOutText, ticketWordsHidden } from "../src/copy/ticketWords.js";
import { activityLines } from "../src/business/sectionKit.js";

const read = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const fn = (p) => readFileSync(new URL(`../supabase/functions/owner-provision-business/${p}`, import.meta.url), "utf8");

test("the sentence, and the words the server puts where a ticket's words were", () => {
  assert.equal(TICKET_WORDS_NEED_SUPPORT, "You need Support access to see what a ticket says.");
  // the same sentence the business page's Support tab says for its ticket list (claude/crm-integrations)
  assert.match(fn("ticket_words.ts"), new RegExp(`export const TICKET_WORDS_HIDDEN = "${TICKET_WORDS_HIDDEN.replace(/\./g, "\\.")}";`));
  for (const t of [TICKET_WORDS_NEED_SUPPORT, TICKET_WORDS_HIDDEN, alertsLeftOutText(1), alertsLeftOutText(3), exportLeftOutText(1), exportLeftOutText(12)]) {
    assert.doesNotMatch(t, /[-\u2010-\u2015]/, `no dash in "${t}"`);
  }
});

test("an entry whose words were left out says so; any other entry reads as before", () => {
  const hidden = { action: "business.request_issue", ticket_words_hidden: true, old_data: null, new_data: { subject: TICKET_WORDS_HIDDEN } };
  const plain = { action: "ticket.updated", old_data: null, new_data: { note_added: true } };
  assert.equal(ticketWordsHidden(hidden), true);
  assert.equal(ticketWordsHidden(plain), false);
  assert.equal(ticketWordsHidden(null), false);
  assert.equal(ticketWordsHidden({ ticket_words_hidden: "yes" }), false, "only the server's own true");
  // a business's activity list: the sentence instead of a line that only repeats the stand in
  const lines = (log) => activityLines(log.old_data, log.new_data);
  assert.deepEqual(lines(hidden), [`Subject: ${TICKET_WORDS_HIDDEN}`], "what a web app older than this shows: still not the words");
  assert.deepEqual(auditLinesFor(hidden, lines(hidden)), [TICKET_WORDS_NEED_SUPPORT]);
  assert.deepEqual(auditLinesFor(plain, lines(plain)), lines(plain));
  assert.deepEqual(auditLinesFor(hidden, undefined), [TICKET_WORDS_NEED_SUPPORT]);
  // a field that holds no words stays beside the sentence
  const mixed = { ticket_words_hidden: true, old_data: null, new_data: { summary: TICKET_WORDS_HIDDEN, priority: "urgent" } };
  assert.deepEqual(auditLinesFor(mixed, lines(mixed)), [...lines({ old_data: null, new_data: { priority: "urgent" } }), TICKET_WORDS_NEED_SUPPORT]);
  assert.equal(auditLinesFor(mixed, lines(mixed)).length, 2);
});

test("the bell and the export say how many, in the singular and the plural", () => {
  assert.equal(alertsLeftOutText(1), "1 open alert about a support ticket is not listed here.");
  assert.equal(alertsLeftOutText(4), "4 open alerts about support tickets are not listed here.");
  assert.equal(alertsLeftOutText(0), "");
  assert.equal(alertsLeftOutText(null), "");
  assert.equal(alertsLeftOutText("3"), "", "only a number the server gave");
  assert.equal(exportLeftOutText(1), "What a ticket says is left out of 1 entry.");
  assert.equal(exportLeftOutText(1200), "What a ticket says is left out of 1,200 entries.");
  assert.equal(exportLeftOutText(0), "");
  assert.equal(exportLeftOutText(undefined), "");
});

test("Audit logs: the opened entry says why, the raw record doesn't claim to be all that was stored, and the export says what it left out", () => {
  const page = read("AuditLogs.jsx");
  assert.match(page, /ticketWordsHidden\(log\) && <p[^>]*>\{TICKET_WORDS_NEED_SUPPORT\}<\/p>/);
  assert.match(page, /ticketWordsHidden\(log\) \? "The raw record leaves out what the ticket says\." : "The raw record is exactly what was stored, for checking\."/);
  assert.match(page, /exportLeftOutText\(r\.ticketWordsHiddenRows\)/);
  assert.match(page, /\$\{TICKET_WORDS_NEED_SUPPORT\}/);
});

test("a business's activity list reads its lines through the one helper", () => {
  const tab = read("business/ActivityTab.jsx");
  assert.match(tab, /lines: auditLinesFor\(log, activityLines\(log\.old_data, log\.new_data\)\),/);
  assert.doesNotMatch(tab, /lines: activityLines\(log\.old_data, log\.new_data\)/);
});

test("the bell asks how many alerts it may not list, says so, and never says all calm over one", () => {
  const bell = read("AdminAlertsBell.jsx");
  assert.match(bell, /supabase\.rpc\("zella_admin_alerts_left_out"\)/);
  // a database without the function (before sql/zella_ticket_subjects.sql) or a failed read: nothing is said, and the bell works as before
  assert.match(bell, /setLeftOut\(!r\.error && Number\.isInteger\(r\.data\) && r\.data > 0 \? r\.data : 0\)/);
  assert.match(bell, /leftOut > 0 && <div className="zp-box" role="status"><span className="zp-muted">\{alertsLeftOutText\(leftOut\)\} \{TICKET_WORDS_NEED_SUPPORT\}<\/span><\/div>/);
  assert.match(bell, /panel === "calm" \? \(leftOut > 0 \? null : \(/, "no 'All systems calm' while an alert is left out");
});

test("the server: each read says whether a ticket's words were left out", () => {
  assert.match(fn("index.ts"), /ticketWordsShown: ticketWords,/);
  assert.match(fn("access.ts"), /ticketWordsShown: words, ticketWordsHiddenRows: hiddenRows/);
  assert.match(fn("detail.ts"), /activityTicketWordsShown: activityWords,/);
  assert.match(fn("settings.ts"), /ticketWordsShown: words,/);
});
