// The designer's must-fix on #683 and main's scope (owner, "Fix everything"; UX-1, UX-3): while the failed payment stop
// is enforced the database refuses members' writes (R12b), so every CRM page under the shell hides the writes it would
// refuse, as Calendar and Tables do, and says why in the banner's sentence (PAYMENT_STOP_READ_ONLY) where a gap is left.
// Writes the database still allows during the stop stay (opt-outs, NN-8). The shell shares the state through one context.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const between = (s, a, b) => { const i = s.indexOf(a); assert.ok(i >= 0, a); return s.slice(i, b ? s.indexOf(b, i + a.length) : undefined); };

test("the shell shares the stop with every page", () => {
  assert.match(src("paymentStopContext.js"), /export const useStopped = \(\) => useContext\(PaymentStopped\);/);
  assert.match(src("BusinessApp.jsx"), /<PaymentStopped\.Provider value=\{stopped\}>/);
});

test("Callbacks: no Add callback, no Called or round check, no change in the details; Call stays a phone link", () => {
  const f = src("BusinessCallbacks.jsx");
  const page = between(f, "export function CallbacksPage");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /\{!stopped && workspace\.role !== "viewer" && <Button[^\n]*Add callback/);
  assert.match(page, /stopped \? <p className="pn-hint">\{PAYMENT_STOP_READ_ONLY\}<\/p>/);
  assert.match(page, /const writable = !closed && !stopped && mayWorkOn\(workspace, c\.assigned_to\);/);
  assert.match(page, /\{writable && <button type="button" className="pn-check"/);
  assert.match(page, /writable && \{ key: "called"/);
  assert.match(page, /if \(stopped \|\| !mayWorkOn\([^\n]*\) return;/, "Call doesn't try to record a try the database refuses");
  assert.match(page, /\{!closed && !stopped && mayWorkOn\(workspace, c\.assigned_to\) && <Button [^\n]*onClick=\{\(\) => setOpen\(\{ cb: c, finishing: true \}\)\}>Mark contacted/);
  const detail = between(f, "function CallbackDetail", "const TABS");
  assert.match(detail, /const stopped = useStopped\(\);/);
  assert.match(detail, /\{!closed && stopped && <p className="ba-muted">\{PAYMENT_STOP_READ_ONLY\}<\/p>\}/);
  assert.match(detail, /\{!closed && !stopped && mine && \(/);
});

test("Tasks: no Add task, Done, Dismiss, round check or duplicate choices", () => {
  const page = between(src("BusinessWork.jsx"), "export function TasksPage", "function JoinWaitlistModal");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /\{!stopped && <button type="button" className="ba-btn primary" onClick=\{\(\) => setAdding\(true\)\}><Icon name="add_task"/);
  assert.match(page, /!stopped && mine\(t\) && \{ key: "done", label: "Done"/, "the swipe keeps Call back, a phone link");
  assert.match(page, /\{isOpen && !stopped && mine\(t\) && <button type="button" className="pn-check"/);
  assert.match(page, /stopped \? <p className="pn-hint">\{PAYMENT_STOP_READ_ONLY\}<\/p>/);
  assert.equal((page.match(/isOpen && !stopped && mine\(t\) && <button type="button" className="pn-row-link"/g) ?? []).length, 2, "the row menu's Mark done and Dismiss");
  assert.match(page, /\{t\.status === "open" && !stopped && mine\(t\) && \(\s*<div className="ba-form-actions">/);
  assert.match(page, /\{!stopped && <div className="ba-form-actions wrap">/, "duplicate choices");
});

test("Waitlist: no Add to waitlist and no Remove", () => {
  const page = between(src("BusinessWork.jsx"), "export function WaitlistPage", "function NoteToasts");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /\{!stopped && <button type="button" className="ba-btn primary" onClick=\{\(\) => setAdding\(true\)\}>/);
  assert.match(page, /\{!stopped && <div className="ba-empty-actions"><button type="button" className="ba-btn sm" onClick=\{\(\) => setAdding\(true\)\}>/);
  assert.match(page, /\{!stopped && \(w\.status === "waiting" \|\| w\.status === "offered"\) && \(/, "Remove");
});

test("Check ins: no Add walk in and no step buttons; Call and Text stay", () => {
  const f = src("BusinessCheckIns.jsx");
  assert.match(f, /\{!stopped && <button type="button" className="ba-btn primary" onClick=\{\(\) => setWalkIn\(true\)\}>/);
  const card = between(f, "const Card = ", "export function CheckInsPage");
  assert.match(card, /const stopped = useStopped\(\);/);
  assert.match(card, /\{!stopped && column === "expected" && \(/);
  assert.match(card, /\{!stopped && column === "done" && <button/);
  assert.match(card, /column !== "done" && person\?\.phone && <a className="ba-btn sm" href=\{`tel:/);
});

test("Leads: the lead panel offers no stage, follow up, callback or note changes, and says why", () => {
  const panel = between(src("BusinessLeads.jsx"), "function LeadPanel");
  assert.match(panel, /const stopped = useStopped\(\);/);
  assert.match(panel, /\{stopped && <p className="ba-muted">\{PAYMENT_STOP_READ_ONLY\}<\/p>\}/);
  assert.match(panel, /\{!stopped && \(\s*<div className="ba-form-actions wrap" role="group" aria-label="Move lead">/);
  assert.match(panel, /\{!stopped && \(!cb\.open \? \(/, "Schedule a callback");
  assert.match(panel, /\{!stopped && <form className="ba-form-grid" onSubmit=\{savePlan\}>/);
  assert.match(panel, /\{!stopped && <form className="ba-inline-form" onSubmit=\{addNote\}>/);
});

// Main's Customers page (ClientsPage, server paged) has its own Add buttons: the page head's and the empty list's. Leads
// is its own board (BusinessLeads.jsx) with no Add button of its own; the shell's Add lead is hidden while stopped.
test("Customers and Leads lists: no Add button", () => {
  const people = between(src("BusinessPages.jsx"), "function ClientsPage", "export const CustomersPage");
  assert.match(people, /const stopped = useStopped\(\);/);
  assert.match(people, /\{workspace\.role !== "viewer" && !stopped && \(/, "the page head's Add");
  assert.match(people, /action=\{!filtered && workspace\.role !== "viewer" && !stopped\n/, "the empty list's Add");
  assert.equal((people.match(/setAdding\(true\)/g) ?? []).length, 2, "no other Add");
  assert.doesNotMatch(src("BusinessLeads.jsx"), /setAdding\(true\)/);
});

// Main's inbox (since #683) has one `locked` flag for every control, chip selects instead of selects, and Mark unread in
// a More menu: while stopped, locked is set, and Take over or hand back, the More menu and the note form are not shown.
test("Inbox: no reply, take over, assignment, status, unread or note while stopped; the composer says why", () => {
  const pane = between(src("BusinessInbox.jsx"), "function ConversationPane", "/**");
  assert.match(pane, /const stopped = useStopped\(\);/);
  assert.match(pane, /const blockedWhy = stopped \? \{ text: PAYMENT_STOP_READ_ONLY \} : /);
  assert.match(pane, /const locked = Boolean\(busy\) \|\| !conversationReady \|\| stopped;/);
  assert.match(pane, /\{!stopped && <button type="button" className="ba-btn sm" disabled=\{locked\}\s*onClick=\{\(\) => run\("handover"/);
  assert.equal((pane.match(/<ChipSelect label="(Assigned to|Priority|Status)"[^\n]*disabled=\{locked\}/g) ?? []).length, 3, "assigned, priority, status");
  assert.match(pane, /\{!stopped && more\.length > 0 && <ManageMenu/, "Mark unread lives in the More menu");
  assert.match(pane, /\{!stopped && <form className="ba-inline-form ba-note-form"/);
});

test("Recurring visits and Resources: managing is off while stopped, with the reason", () => {
  const f = src("BusinessScheduling.jsx");
  assert.equal((f.match(/const canManage = MANAGERS\.includes\(workspace\.role\) && !stopped;/g) ?? []).length, 2);
  assert.match(f, /\{!canManage && <p className="ba-muted">\{stopped \? PAYMENT_STOP_READ_ONLY : "You can view plans\./);
  assert.match(f, /\{!canManage && <p className="ba-muted">\{stopped \? PAYMENT_STOP_READ_ONLY : "You can view resources\./);
});

// CodeAnt design review on #888: the pages and controls the first sweep missed, each a write the database refuses
// while stopped (R12b)
test("Check ins: the Provider choice is off while stopped", () => {
  const card = between(src("BusinessCheckIns.jsx"), "const Card = ", "export function CheckInsPage");
  assert.match(card, /<ChipSelect label="Provider" value=\{a\.staff_id \?\? ""\} disabled=\{busy \|\| stopped\}/);
});

test("Inbox: a call offers no Schedule callback while stopped", () => {
  const pane = between(src("BusinessInbox.jsx"), "function CallPane", "const FILTERS");
  assert.match(pane, /const stopped = useStopped\(\);/);
  assert.match(pane, /\{!stopped && <button type="button" className="ba-btn sm" onClick=\{\(\) => setCb\(/);
  assert.match(pane, /\{cb && !stopped && \(/, "the form too");
});

test("Leads list: no row selection or bulk actions while stopped", () => {
  const page = between(src("BusinessLeads.jsx"), "export function LeadsPage", "function LeadPanel");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /const canEdit = workspace\.role !== "viewer" && !stopped;/);
});

test("Dispatch: no assign, status, checklist or return visit while stopped, with the reason", () => {
  const page = between(src("BusinessScheduling.jsx"), "export function DispatchPage", "function AssignModal");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /const canWork = Boolean\(b\?\.can_work\) && !stopped;/);
  assert.match(page, /\{canWork && isLead && \(/);
  assert.doesNotMatch(page, /\{b\.can_work && isLead/);
  assert.match(page, /\{!canWork && <p className="ba-muted">\{stopped \? PAYMENT_STOP_READ_ONLY : "You can view the board\./);
});

test("Table setup: nothing can be edited while stopped, with the reason", () => {
  const setup = between(src("BusinessTables.jsx"), "export function TableSetup");
  assert.match(setup, /const stopped = useStopped\(\);/);
  assert.match(setup, /const canEdit = \["owner", "admin", "manager"\]\.includes\(workspace\.role\) && !stopped;/);
  assert.match(setup, /\{stopped && <p className="ba-muted">\{PAYMENT_STOP_READ_ONLY\}<\/p>\}/);
});

test("Profile lead tab: no stage, lost reason, quote or quote status changes while stopped, with the reason", () => {
  const tab = between(src("BusinessWork.jsx"), "export function LeadTab");
  assert.match(tab, /const stopped = useStopped\(\);/);
  assert.match(tab, /\{stopped && <p className="ba-muted">\{PAYMENT_STOP_READ_ONLY\}<\/p>\}/);
  assert.match(tab, /\{!stopped && <div className="ba-form-actions wrap">/);
  assert.match(tab, /\{lost && !stopped && \(/);
  assert.match(tab, /\{!stopped && <form className="ba-inline-form" onSubmit=/);
  assert.match(tab, /\{q\.status === "issued" && !stopped && \(<>/);
});

// CodeAnt review on #888 (second pass): the conversation's mark read on opening, a call's escalation actions and the
// receptionist editor are writes the database refuses while stopped
test("Inbox: opening a conversation while stopped never tries to mark it read", () => {
  const pane = between(src("BusinessInbox.jsx"), "function ConversationPane", "/**");
  assert.match(pane, /if \(isUnread\(c\) && !stopped\) opening\.current = supabase\.rpc\("zella_inbox_mark_read"/);
});

test("Inbox: a call offers no escalation actions while stopped", () => {
  const pane = between(src("BusinessInbox.jsx"), "function CallPane", "const FILTERS");
  assert.match(pane, /\{!stopped && isOpenEscalation\(call\) && <EscalationControls /);
});

test("Receptionist page: no editor while stopped, with the reason", () => {
  const page = between(src("BusinessPages.jsx"), "export function ReceptionistPage", "export { AutomationsPage }");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /\{stopped \? <p className="ba-muted">\{PAYMENT_STOP_READ_ONLY\}<\/p> : <ReceptionistEditor /);
});
