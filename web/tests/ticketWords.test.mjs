// What a support ticket says reaches only an admin with Support access (support.manage); audit of 25 Dec 2026. The server leaves the words out of the audit
// record it sends and out of old alerts (owner-provision-business/ticket_words.ts, sql/zella_ticket_subjects.sql); each screen says so in a plain sentence,
// never with an empty state that looks like "nothing".
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { TICKET_WORDS_HIDDEN, TICKET_WORDS_NEED_SUPPORT, alertsLeftOutText, auditLinesFor, exportLeftOutText, ticketWordsHidden } from "../src/copy/ticketWords.js";
import { activityLines } from "../src/business/sectionKit.js";
import { bellLeftOut, bellPanelLeftOut, bellPanelState } from "../src/admin/honestNumbers.js";

const read = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const fn = (p) => readFileSync(new URL(`../supabase/functions/owner-provision-business/${p}`, import.meta.url), "utf8");

test("the sentence, and the words the server puts where a ticket's words were", () => {
  assert.equal(TICKET_WORDS_NEED_SUPPORT, "You need Support access to see what a ticket says.");
  // the one source of the sentence: no screen writes it out itself
  for (const f of ["business/SupportTab.jsx", "business/ActivityTab.jsx", "AuditLogs.jsx", "AdminAlertsBell.jsx", "supportLabels.js"]) assert.doesNotMatch(read(f), /You need Support access to see what a ticket says/, f);
  assert.match(read("business/SupportTab.jsx"), /TICKET_WORDS_NEED_SUPPORT/);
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
  assert.match(bell, /setLeftOut\(\{ gen, n: bellLeftOut\(r\) \}\)/, "what the database answered goes through the one helper, with the refresh it belongs to");
  assert.match(bell, /const kept = leftOut && leftOut\.gen === listGen \? leftOut\.n : null;/, "only the count of the refresh that read the list shown");
  assert.match(bell, /const view = bellPanelLeftOut\(panel, kept\);/);
  assert.match(bell, /kept > 0 && <div className="zp-box" role="status"><span className="zp-muted">\{alertsLeftOutText\(kept\)\} \{TICKET_WORDS_NEED_SUPPORT\}<\/span><\/div>/);
  assert.match(bell, /view === "failed" \|\| view === "left_out" \? null : view === "calm" \? \(\s*<Done title="All systems calm\.">/, "calm is said from the view, never from the panel alone");
  assert.doesNotMatch(bell, /panel === "calm"/);
});

// The landing order is the edge function, the web app, then sql/zella_ticket_subjects.sql: this bell runs against a database that has no
// zella_admin_alerts_left_out yet and keeps no alert from anybody. It must take the missing function as "none left out", quietly
test("the bell against a database without the function: none left out, no error state, and calm is still said when it is true", () => {
  // PostgREST's answer for a function that isn't there, and the other ways the read can go wrong
  const missing = { data: null, error: { code: "PGRST202", message: "Could not find the function public.zella_admin_alerts_left_out without parameters in the schema cache" }, status: 404 };
  for (const r of [missing, { data: null, error: { code: "42883", message: "function public.zella_admin_alerts_left_out() does not exist" } }, { error: new Error("Failed to fetch") },
    { data: null, error: { message: "NOT_ALLOWED" } }, { data: null, error: { message: "MFA_REQUIRED" } }, { data: null, error: null }, { data: "2", error: null }, { data: 1.5, error: null },
    { data: -1, error: null }, { data: 0, error: null }, { data: { n: 2 }, error: null }, null, undefined]) {
    assert.equal(bellLeftOut(r), 0, JSON.stringify(r));
    assert.equal(bellPanelLeftOut("calm", bellLeftOut(r)), "calm", "nothing is kept from anybody without the function, so calm is true");
  }
  assert.equal(bellLeftOut({ data: 2, error: null }), 2);
  assert.equal(bellLeftOut({ data: 1, error: null, status: 200 }), 1);
  // the same panel states as before for everything but calm, whatever the count
  for (const p of ["list", "failed", "loading", "updating", "checking", "uncounted"]) for (const n of [null, 0, 3]) assert.equal(bellPanelLeftOut(p, n), p);
  // an empty list with exact zero counts (bellPanelState "calm")
  const calm = bellPanelState({ loaded: true, loadFailed: false, shown: 0, counts: { all: { count: 0 }, loud: { count: 0 }, urgent: { count: 0 } } });
  assert.equal(calm, "calm");
  assert.equal(bellPanelLeftOut(calm, null), "checking", "the answer is still on its way: not calm yet, not even for a moment");
  assert.equal(bellPanelLeftOut(calm, undefined), "checking");
  assert.equal(bellPanelLeftOut(calm, 0), "calm");
  assert.equal(bellPanelLeftOut(calm, 1), "left_out", "an alert is kept back: never 'All systems calm'");
  assert.equal(bellPanelLeftOut(calm, 40), "left_out");
});

test("the server: each read says whether a ticket's words were left out", () => {
  assert.match(fn("index.ts"), /ticketWordsShown: ticketWords,/);
  assert.match(fn("access.ts"), /ticketWordsShown: words, ticketWordsHiddenRows: hiddenRows/);
  // a business's page says it once, for its ticket list and its activity (#1021's ticketSubjectsShown), from one rule
  assert.match(fn("detail.ts"), /ticketSubjectsShown: ticketWords,/);
  assert.match(fn("detail.ts"), /ticketAuditFor\(l, ticketWords\)/);
  assert.doesNotMatch(fn("detail.ts"), /activityWords|activityTicketWordsShown|can\.has\("support\.manage"\)/);
  assert.match(fn("settings.ts"), /ticketWordsShown: words,/);
});

// CodeAnt on #1025: a business's Support tab read "not false" as "shown", so a server from before the answer (or a rolled back one), which
// sends no flag and may send every subject, opened the subjects to an admin without Support access
test("a business's ticket subjects show when the server says so; with no answer only to an admin with Support access", async () => {
  const { TICKET_WORDS_PERMISSION, ticketSubjectsMayShow } = await import("../src/copy/ticketWords.js");
  assert.equal(TICKET_WORDS_PERMISSION, "support.manage");
  assert.match(fn("ticket_words.ts"), /export const TICKET_WORDS_PERMISSION = "support\.manage";/);
  const support = (p) => p === "support.manage";
  const viewOnly = (p) => p === "businesses.view";
  const asked = []; const spy = (p) => { asked.push(p); return true; };
  for (const can of [support, viewOnly, undefined, null]) {
    assert.equal(ticketSubjectsMayShow(true, can), true, "the server sent them");
    assert.equal(ticketSubjectsMayShow(false, can), false, "the server left them out: nothing to show, whoever asks");
    for (const odd of ["true", "false", 1, 0, "", {}, [], NaN]) assert.equal(ticketSubjectsMayShow(odd, can), false, `not an answer: ${JSON.stringify(odd)}`);
  }
  for (const absent of [undefined, null]) {
    assert.equal(ticketSubjectsMayShow(absent, support), true, "an older server, a Support admin");
    assert.equal(ticketSubjectsMayShow(absent, viewOnly), false, "an older server, no Support access");
    assert.equal(ticketSubjectsMayShow(absent, undefined), false);
    assert.equal(ticketSubjectsMayShow(absent, null), false);
    assert.equal(ticketSubjectsMayShow(absent, () => "yes"), false, "only a plain true counts");
    assert.equal(ticketSubjectsMayShow(absent, () => { throw new Error("no"); }), false, "a check that fails is a no");
  }
  ticketSubjectsMayShow(undefined, spy);
  assert.deepEqual(asked, ["support.manage"], "it asks for Support access and nothing else");
  const tab = read("business/SupportTab.jsx");
  assert.match(tab, /const words = ticketSubjectsMayShow\(data\.ticketSubjectsShown, can\);/);
  assert.doesNotMatch(tab, /ticketSubjectsShown !== false/, "absent is no longer read as shown");
});
