// The Support page in the UI Kit (owner, 20 Dec 2026): a reply waits 10 seconds with Undo, support access from a
// ticket (transcripts and customer contact details, never recordings), categories from a fixed list, and the kit's look.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ACCESS_AREAS, ACCESS_PAGE, REPLY_UNDO_MS, accessRefusal, assigneeText, phoneLast4, grantOpen, reasonProblem, replyCountdownText, replyKey, secondsLeft, supportHoursText, ticketMatches } from "../src/admin/supportKit/supportWords.js";
import { CATEGORIES, categoryText } from "../src/supportLabels.js";
import { createPendingStore, deferChange } from "../src/navigation/phoneHelpers.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const REBUILT = ["SupportTickets.jsx", "admin/supportKit/TicketView.jsx", "admin/supportKit/NewTicket.jsx", "admin/supportKit/SupportAccess.jsx", "admin/supportKit/supportWords.js", "admin/supportKit/io.js"];

test("categories: the seven keys of the database check, shown in words; an older typed one shows as typed", () => {
  const sql = readFileSync(new URL("../../sql/zella_support_ticket_categories.sql", import.meta.url), "utf8");
  const keys = sql.match(/add constraint support_tickets_category_check check \(category is null or category in\s*\(([^)]*)\)/)[1].split(",").map((k) => k.trim().replace(/'/g, ""));
  assert.deepEqual(CATEGORIES.map(([k]) => k), keys);
  assert.deepEqual(CATEGORIES.map(([, w]) => w), ["Calls", "Texts and email", "Calendar and bookings", "Billing", "Setup", "Account and access", "Other"]);
  assert.equal(categoryText("texts_email"), "Texts and email");
  assert.equal(categoryText("calendar"), "Calendar and bookings");
  assert.equal(categoryText("technical"), "Technical");
  assert.equal(categoryText(null), "");
  // the new ticket form and the ticket's select offer only the list
  assert.match(src("admin/supportKit/NewTicket.jsx"), /<NativeSelect id="new-ticket-category" required/);
  assert.match(src("admin/supportKit/TicketView.jsx"), /onUpdate\(\{ category: e\.target\.value \}\)/);
});

test("a reply waits 10 seconds: nothing is sent before, Undo sends nothing and gives the words back", async () => {
  assert.equal(REPLY_UNDO_MS, 10000);
  const pending = [];
  const timers = { setTimeout: (fn, ms) => { pending.push({ fn, ms }); return pending.length; }, clearTimeout: (i) => { if (pending[i - 1]) pending[i - 1].fn = null; } };
  const sent = [];
  let restored = 0;
  const one = deferChange({ ms: REPLY_UNDO_MS, timers, commit: async () => { sent.push("first"); }, revert: () => { restored++; } });
  assert.equal(pending[0].ms, 10000);
  assert.deepEqual(sent, []);
  assert.equal(one.undo(), true);
  assert.equal(restored, 1);
  const two = deferChange({ ms: REPLY_UNDO_MS, timers, commit: async () => { sent.push("second"); } });
  await pending[1].fn();
  assert.deepEqual(sent, ["second"]);
  assert.equal(two.undo(), false);
  // the page: the send call is only inside commit, with the reply alone, through the 10 second window and a keepalive
  const page = src("SupportTickets.jsx");
  const fn = page.slice(page.indexOf("function sendReply("), page.indexOf("const waitingReply"));
  assert.match(fn, /ms: REPLY_UNDO_MS,\s*commit: async \(\) => \{\s*await writes\.run\(t\.id, \(\) => callOwnerFunction\("ticket_update", \{ ticketId: t\.id, reply: text \}\)\);/);
  assert.match(fn, /beacon: \(\) => sendKeepalive\("function", "owner-provision-business", \{ action: "ticket_update", ticketId: t\.id, reply: text \}\)/);
  assert.match(fn, /revert: \(\) => \{ store\.rollback\(key\); restore\(\); \}/);
  assert.equal((fn.match(/callOwnerFunction\(/g) ?? []).length, 1);
  // the old immediate send is gone
  assert.doesNotMatch(page, /update\(\{ reply \}\)/);
  // in the app's store under its own key, never a ticket's
  assert.equal(replyKey("t1"), "reply:t1");
  assert.match(fn, /store\.add\(key, change,/);
  const store = createPendingStore();
  store.add(replyKey("t1"), { state: "waiting", undo() { return true; } }, { replyText: "x" });
  assert.equal(store.has("t1"), false);
  assert.equal(store.has("reply:t1"), true);
  // the screen says the business sees replies, and shows the countdown with Undo
  const view = src("admin/supportKit/TicketView.jsx");
  assert.match(view, /The business sees this in its dashboard\. You have 10 seconds to undo after Send\./);
  assert.match(view, /replyCountdownText\(secondsLeft\(pendingReply\.deadline\)\)/);
  assert.match(view, /onClick=\{onUndoReply\}>Undo</);
  assert.equal(secondsLeft(10_000, 1_000), 9);
  assert.equal(secondsLeft(10_000, 10_500), 0);
  assert.equal(replyCountdownText(8), "Sending to the business in 8 seconds");
  assert.equal(replyCountdownText(1), "Sending to the business in 1 second");
});

test("support access: transcripts and contact details only, a reason of 10 to 300, read 50 at a time, words for refusals", () => {
  assert.deepEqual(ACCESS_AREAS.map(([k]) => k), ["transcripts", "contact_details"]);
  assert.equal(ACCESS_PAGE, 50);
  assert.match(reasonProblem("too short"), /at least 10/);
  assert.equal(reasonProblem("  ten chars!  ".padEnd(14)), "");
  assert.equal(reasonProblem("x".repeat(300)), "");
  assert.match(reasonProblem("x".repeat(301)), /300 characters or fewer/);
  assert.equal(reasonProblem(`  ${"x".repeat(300)}  `), "");
  for (const code of ["MFA_REQUIRED", "REASON_REQUIRED", "INVALID_AREAS", "TICKET_REQUIRED", "TICKET_CLOSED", "NOT_ALLOWED", "ACCESS_ENDED", "AREA_NOT_OPEN", "NOT_FOUND", "SOMETHING_ELSE"]) {
    const words = accessRefusal(new Error(code));
    assert.doesNotMatch(words, /[A-Z]{2,}_[A-Z]/, code);
    assert.doesNotMatch(words, /sql|zella_/i, code);
  }
  assert.match(accessRefusal(new Error("MFA_REQUIRED")), /two step sign in/);
  assert.match(accessRefusal({ message: "Could not find the function public.zella_support_access_open" }), /isn't available yet/);
  assert.equal(grantOpen({ expires_at: new Date(Date.now() + 60_000).toISOString() }), true);
  assert.equal(grantOpen({ expires_at: new Date(Date.now() - 1).toISOString() }), false);
  assert.equal(grantOpen({ closed: true, expires_at: new Date(Date.now() + 60_000).toISOString() }), false);
  const io = src("admin/supportKit/io.js");
  assert.match(io, /"zella_support_access_open", \{ p_business: ticket\.business_id, p_ticket: ticket\.id, p_areas: areas, p_reason: reason\.trim\(\) \}/);
  assert.match(io, /"zella_support_access_read", \{ p_grant: grantId, p_area: area, p_limit: 50, p_offset: offset \}/);
  assert.match(io, /"zella_support_access_close", \{ p_grant: grantId, p_reason: null \}/);
  const access = src("admin/supportKit/SupportAccess.jsx");
  assert.doesNotMatch(access + io, /recording_url|audio|p_area: "recordings"/);
  assert.match(access, /Recordings are never opened this way\./);
  assert.match(access, /Support access open until \{timeText\(grant\.expires_at\)\}/);
  assert.match(access, />\{closing \? "Closing" : "Close access"\}</);
  // a phone number comes from the database masked to its last 4 digits and is shown as it comes, never rebuilt
  assert.match(access, /<TableCell>\{phoneLast4\(r\.phone\) \|\| <EmptyValue label="None" \/>\}<\/TableCell>/);
  assert.doesNotMatch(access, /formatPhone/);
  assert.match(access, /Phone numbers show only their last 4 digits\./);
  const mask = readFileSync(new URL("../../sql/zella_support_access_mask.sql", import.meta.url), "utf8");
  assert.match(mask, /'phone', public\.zella_admin_mask\(c\.phone\)/);
  // contact details are shown only inside an open grant (the viewer renders only while grantOpen)
  assert.match(access, /if \(open\) return <AccessViewer/);
  // a page is read again only when the area or the page changes, never on a redraw (each read is a recorded view)
  assert.match(access, /\}, \[grant\.id, area, offset\]\);/);
  // only from an open ticket
  assert.match(access, /const ticketOpen = \["open", "in_progress"\]\.includes\(ticket\.status\);/);
});

test("assignees: an email or words, never a user id", () => {
  assert.equal(assigneeText({ id: "u1", email: "a@example.com", name: "a@example.com" }), "a@example.com");
  assert.equal(assigneeText({ id: "u1", email: null, name: null }), "A staff member without an email");
  const view = src("admin/supportKit/TicketView.jsx");
  assert.match(view, /<NativeSelectOption key=\{a\.id\} value=\{a\.id\}>\{assigneeText\(a\)\}<\/NativeSelectOption>/);
  assert.doesNotMatch(view, /\{a\.id\}<\/NativeSelectOption>|\{t\.assigned_to\}<\/NativeSelectOption>/);
});

test("status tabs keep Waiting too long, and the header says the support hours", () => {
  const t = (status, overdue) => ({ status, overdue });
  assert.equal(ticketMatches(t("open"), "active"), true);
  assert.equal(ticketMatches(t("in_progress"), "active"), true);
  assert.equal(ticketMatches(t("resolved"), "active"), false);
  assert.equal(ticketMatches(t("open", true), "overdue"), true);
  assert.equal(ticketMatches(t("open", null), "overdue"), false);
  assert.equal(ticketMatches(t("closed"), "all"), true);
  assert.equal(supportHoursText({ days: [1, 2, 3, 4, 5], start: "09:00", end: "17:00", first_response_hours: 4 }, "Eastern Time (New York)"),
    "First reply within 4 business hours, Monday to Friday 9 AM to 5 PM Eastern Time (New York).");
  assert.equal(supportHoursText(null, "x"), "");
  assert.match(src("SupportTickets.jsx"), /\[\["active", "Open and in progress"\], \["overdue", "Waiting too long"\], \.\.\.STATUSES, \["all", "All"\]\]/);
});

test("the rebuilt files use the UI Kit only: no old classes, no sql names, ids or keys on screen", () => {
  for (const f of REBUILT) {
    const s = src(f);
    assert.doesNotMatch(s, /className="[^"]*\b(owner|op|st|ag|wiz|ic)-/, f);
    assert.doesNotMatch(s, /import "\.\/(OwnerPages|SupportTickets)\.css"/, f);
    // no sql file name inside a string or JSX text
    assert.doesNotMatch(s, /"[^"\n]*\.sql[^"\n]*"|>[^<{\n]*\.sql[^<\n]*</, f);
    assert.doesNotMatch(s, /\bpartner\b/i, f);
  }
  const page = src("SupportTickets.jsx");
  assert.match(page, /from "@\/components\/ui\/table"/);
  assert.match(page, /StateView/);
  assert.doesNotMatch(page, /from "\.\/OwnerOverview"/);
  assert.doesNotMatch(src("admin/supportKit/TicketView.jsx"), /database update/);
});

// CodeAnt on #879 (4993234282): the page masks a phone number itself, so a web release that ships before
// sql/zella_support_access_mask.sql never shows a full number under "show only their last 4 digits"
test("support access shows a phone number's last 4 digits, before and after the database masks it", () => {
  assert.equal(phoneLast4("+15550100123"), "…0123");
  assert.equal(phoneLast4("…0123"), "…0123");
  assert.equal(phoneLast4("(555) 010-0123"), "…0123");
  assert.equal(phoneLast4(""), "");
  assert.equal(phoneLast4(null), "");
  assert.match(src("admin/supportKit/SupportAccess.jsx"), /<TableCell>\{phoneLast4\(r\.phone\) \|\| <EmptyValue label="None" \/>\}<\/TableCell>/);
});

// CodeAnt on #879 (4993235355): opening a ticket or the new ticket form moves focus to its heading
test("opening a ticket or the new ticket form moves focus to its heading", () => {
  assert.match(src("SupportTickets.jsx"), /querySelector\("\[data-view-heading\]"\)\?\.focus\(/);
  assert.match(src("admin/supportKit/TicketView.jsx"), /<h2 tabIndex=\{-1\} data-view-heading/);
  assert.match(src("admin/supportKit/NewTicket.jsx"), /<h2 tabIndex=\{-1\} data-view-heading/);
});

// CodeAnt on #879 (4993235362): the per second countdown is not inside a live region
test("the reply countdown isn't announced every second", () => {
  const s = src("admin/supportKit/TicketView.jsx");
  assert.doesNotMatch(s, /<div role="status"[^>]*>\s*<div[^>]*>\s*<span className="tw:text-xs">\{replyCountdownText/);
  assert.match(s, /<span className="tw:text-xs" aria-hidden="true">\{replyCountdownText/);
});

// CodeAnt on #879 (4993235597): each area checkbox is named by its label, which toggles it
test("each support access area checkbox has its label", () => {
  const s = src("admin/supportKit/SupportAccess.jsx");
  assert.match(s, /<Label key=\{k\} htmlFor=\{`access-area-\$\{ticket\.id\}-\$\{k\}`\}/);
  assert.match(s, /<Checkbox id=\{`access-area-\$\{ticket\.id\}-\$\{k\}`\}/);
});

// CodeAnt on #879 (4994515317): the screen reader line says the time actually left when the reply box appears
// (reopening a ticket partway through), never a fixed 10 seconds
test("the reply status line says the seconds left when it appears", () => {
  const s = src("admin/supportKit/TicketView.jsx");
  assert.doesNotMatch(s, /REPLY_UNDO_MS \/ 1000/);
  assert.match(s, /const leftAtStart = useMemo\(\(\) => \(pendingReply \? secondsLeft\(pendingReply\.deadline\) : 0\), \[pendingReply\?\.deadline\]\);/);
  assert.match(s, /<span role="status" className="tw:sr-only">\{`\$\{replyCountdownText\(leftAtStart\)\}\. Choose Undo to stop it\.`\}<\/span>/);
});
