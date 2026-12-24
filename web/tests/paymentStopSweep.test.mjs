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

test("Calls: no Add callback, no button that changes a call or a callback, no change in the details; Call stays a phone link", () => {
  const f = src("BusinessCallbacks.jsx"), hub = src("calls/CallsHub.jsx"), view = src("calls/CallView.jsx");
  assert.match(hub, /stopped = useStopped\(\);/);
  assert.match(hub, /!stopped && workspace\.role !== "viewer" && <Button[^\n]*Add callback/);
  assert.match(view, /const stopped = useStopped\(\);/);
  assert.match(view, /const canWrite = workspace\.role !== "viewer" && !stopped;/);
  assert.match(view, /\{stopped && workspace\.role !== "viewer" && <p className=\{MUTED\}>\{PAYMENT_STOP_READ_ONLY\}<\/p>\}/);
  assert.match(view, /const mayNext = next && canWrite && mayWorkOn\(workspace, next\.assigned_to\);/);
  assert.match(view, /const calling = \(\) => \{ if \(mayNext && /, "Call doesn't try to record a try the database refuses");
  assert.match(view, /mayNext \? \["cb", "check", "Mark handled"/);
  assert.match(view, /const callNow = [^\n]*href=\{`tel:\$\{number\}`\}/);
  const detail = between(f, "function CallbackDetail");
  assert.match(detail, /const stopped = useStopped\(\);/);
  assert.match(detail, /\{!closed && stopped && <p className="ba-muted">\{PAYMENT_STOP_READ_ONLY\}<\/p>\}/);
  assert.match(detail, /\{!closed && !stopped && mine && \(/);
});

test("Tasks: no Add task, Done, Dismiss, checkbox or duplicate choices", () => {
  const page = src("tasks/TasksHub.jsx"), panel = src("tasks/TaskPanel.jsx"), list = src("tasks/TaskList.jsx"), board = src("tasks/TaskBoard.jsx");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /const canWrite = workspace\.role !== "viewer" && !stopped;/);
  assert.match(page, /\{canWrite && <Button data-pn-page-action className="tw:max-sm:ms-auto" onClick=\{\(\) => setAdding\(""\)\}>/);
  assert.match(page, /onAdd=\{canWrite \? setAdding : null\}/, "a column's own +");
  assert.match(page, /\{canWrite && <NextUp/);
  assert.match(page, /mayChange=\{\(t\) => canWrite && mine\(t\)\}/);
  assert.match(page, /const canDecide = canWrite && /);
  assert.match(page, /ours: canDecide \?/, "an approval is not answered");
  assert.match(board, /\{canChange && <span className="tw:relative tw:z-10"><Tick/);
  assert.match(list, /const writable = isOpen && canWrite && mine\(t\);/);
  assert.match(list, /\{writable && <span className="tw:relative tw:z-10"><Tick/);
  assert.match(list, /writable && \{ key: "done", label: "Done"/, "the swipe keeps Call back, a phone link");
  assert.match(page, /mayChange=\{opened\.status === "open" && canWrite && mine\(opened\)\}/);
  assert.match(page, /mayChange=\{canWrite\}/, "duplicate choices");
  assert.match(page, /\{stopped && workspace\.role !== "viewer" && <p[^>]*>\{PAYMENT_STOP_READ_ONLY\}<\/p>\}/);
  assert.match(panel, /footer=\{open && mayChange && </);
  assert.match(panel, /footer=\{mayChange && </);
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

// One flag, canWrite, covers the failed payment stop and a role that only reads (Messages, D-353).
test("Messages: no reply, take over, assignment, status, unread, note, suggestion or new message while stopped; the composer says why", () => {
  const page = src("messages/MessagesPage.jsx"), pane = src("messages/ConversationPane.jsx");
  assert.match(page, /const canWrite = workspace\.role !== "viewer" && !stopped;/);
  assert.match(page, /\{canWrite && !old && <NewMessage /);
  assert.match(page, /const newButton = canWrite && !old && /);
  assert.match(pane, /const asksNow = stopped \? \{ text: PAYMENT_STOP_READ_ONLY \} : !canWrite \? /);
  assert.match(pane, /const locked = Boolean\(busy\) \|\| !ready \|\| !canWrite;/);
  assert.match(pane, /canWrite && \(who\.who === "siva" \? <Button disabled=\{locked\} onClick=\{handOver\}/);
  assert.match(pane, /\{canWrite && <Button variant="ghost" disabled=\{locked\} onClick=\{markDone\}/);
  assert.match(pane, /\{canWrite && \(\s*<DropdownMenu modal=\{false\}>\s*<DropdownMenuTrigger asChild><Button variant="ghost" disabled=\{locked\} aria-label=\{`Assign/);
  for (const act of ["event", "add_task", "priority_high"]) assert.match(pane, new RegExp(`canWrite && [^\\n]*\\["${act}"`));
  assert.match(pane, /const canUnread = canWrite && /);
  assert.match(pane, /\{noting && canWrite \? \(\s*<form [^>]*onSubmit=\{addNote\}/);
  assert.match(pane, /\{canWrite && !blocked && !noting && suggestions\.map/);
  assert.match(src("messages/Suggested.jsx"), /\{canWrite && <div [^>]*>\s*<Button disabled=\{locked/);
  assert.match(src("messages/SendingFailed.jsx"), /return !stopped && <div /);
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
test("Messages: opening a conversation while stopped never tries to mark it read", () => {
  assert.match(src("messages/ConversationPane.jsx"), /if \(isUnread\(c\) && canWrite && !auto\) opening\.current = supabase\.rpc\("zella_inbox_mark_read"/);
});

test("Receptionist page: no editor while stopped, with the reason", () => {
  const page = between(src("BusinessPages.jsx"), "export function ReceptionistPage", "export { AutomationsPage }");
  assert.match(page, /const stopped = useStopped\(\);/);
  assert.match(page, /\{stopped \? <p className="ba-muted">\{PAYMENT_STOP_READ_ONLY\}<\/p> : <ReceptionistEditor /);
});
