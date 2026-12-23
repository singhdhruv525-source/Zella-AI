import { useMemo, useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill, initials, personName } from "./BusinessUI";
import { timeAgo, todayInput, zonedDateTime } from "./businessTime";
import { Button } from "@/components/ui/button";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Notice as KitNotice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { PAGE_SIZE, explain, loadPeople, orThrow, useLoad } from "./BusinessShared";
import { callerName, whenWords } from "./calls/callWords";
import { Choices, PageRow, PersonAvatar } from "./calls/parts";
import { nameOr } from "./home/homeReads";
import { allRows } from "./home/useCard";
import { formatPhoneUs } from "./lib/format";
import { ATTEMPT_LABEL, CB_CLOSED, CB_REASON, CB_STATUS, NewCallbackModal, PRIORITY_TONE, when } from "./BusinessWork";
import { Assignee, useRoster } from "./BusinessLeads";
import { usePhoneUi } from "./navigation/phoneContext";
import { PAYMENT_STOP_READ_ONLY, loadPaymentStop, pausedForPayment, paymentStopStatus } from "./paymentStop";
import { SwipeRow } from "./navigation/PhoneNav";
import { useStopped } from "./paymentStopContext";
import { canAssignWork, mayWorkOn, notYoursWords } from "./crm/assignee";

/* The callback work queue: what is due now, what is coming, what slipped, and
   what needs a person. Zella Voice's own retries follow the business's rules (tries
   allowed, delay between tries, calling hours); people never bypass an opt-out here. */

const HOUR = 3600000;
const REVIEW = ["needs_review", "escalated"];

export function queueOf(cb, now = Date.now()) {
  if (CB_CLOSED.includes(cb.status)) return "done";
  if (REVIEW.includes(cb.status)) return "person";
  const due = new Date(cb.due_at ?? cb.created_at).getTime();
  if (due > now) return "upcoming";
  return now - due > HOUR ? "overdue" : "now";
}

const OUTCOMES = [
  ["reached", "Spoke with them"],
  ["booked", "Booked an appointment"],
  ["not_interested", "Not interested"],
  ["wrong_number", "Wrong number"],
  ["other", "Something else"],
];
const NEXT = [
  ["none", "Nothing more to do"],
  ["follow_up_1", "Follow up tomorrow"],
  ["follow_up_3", "Follow up in 3 days"],
  ["follow_up_7", "Follow up in a week"],
];

function optedOut(person) {
  return Boolean(person?.do_not_contact || person?.do_not_call);
}

function CallbackDetail({ cb, person, last, stop, roster, workspace, startFinishing, onClose, onChanged, onNotice, onOpenPerson }) {
  const tz = workspace.timezone;
  const closed = CB_CLOSED.includes(cb.status);
  const mine = mayWorkOn(workspace, cb.assigned_to);   // staff: only what is assigned to them (D-91, D-231)
  const blocked = optedOut(person);
  const stopped = useStopped();   // the failed payment stop: the database refuses these changes (R12b)
  const { data, error: loadError } = useLoad(async () =>
    orThrow(await supabase.from("callback_attempts").select("*").eq("callback_id", cb.id).order("attempt_no")), [cb.id]);
  const [note, setNote] = useState("");
  const [date, setDate] = useState("");
  const [time, setTime] = useState("");
  const [owner, setOwner] = useState(cb.assigned_to ?? "");
  const [finishing, setFinishing] = useState(Boolean(startFinishing));
  const [fin, setFin] = useState({ outcome: "reached", next: "none" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  async function call(work, message, keepOpen) {
    setBusy(true);
    setError("");
    const { error: failure } = await work();
    setBusy(false);
    if (failure) return setError(explain(failure));
    onNotice(message);
    onChanged();
    if (!keepOpen) onClose();
  }
  const update = (status, message, extra = {}) => call(() => supabase.rpc("zella_update_callback", { p_callback_id: cb.id, p_status: status, p_note: note.trim() || null, ...extra }), message);
  const attempt = (outcome, message) => call(() => supabase.rpc("zella_record_callback_attempt", { p_callback_id: cb.id, p_outcome: outcome, p_notes: note.trim() || null }), message);
  const reschedule = () => {
    if (!date || !time) return setError("Pick a day and time.");
    return call(() => supabase.rpc("zella_update_callback", { p_callback_id: cb.id, p_preferred_at: zonedDateTime(date, time, tz).toISOString(), p_note: note.trim() || null }), "Callback moved to the new time.");
  };
  const assign = () => call(() => supabase.rpc("zella_update_callback", { p_callback_id: cb.id, p_assign_to: owner || null }), owner ? "Callback assigned." : "Assignment kept.", true);

  async function finish(event) {
    event.preventDefault();
    const outcomeLabel = OUTCOMES.find(([k]) => k === fin.outcome)[1];
    const nextLabel = NEXT.find(([k]) => k === fin.next)[1];
    const summary = `Outcome: ${outcomeLabel}. Next: ${nextLabel}.${note.trim() ? ` ${note.trim()}` : ""}`;
    setBusy(true);
    setError("");
    // Record the conversation as a try (unless it never connected), then close it with what happened.
    if (!["wrong_number"].includes(fin.outcome) && cb.status !== "contacted") {
      const r = await supabase.rpc("zella_record_callback_attempt", { p_callback_id: cb.id, p_outcome: "connected", p_notes: summary });
      if (r.error) { setBusy(false); return setError(explain(r.error)); }
    }
    const done = await supabase.rpc("zella_update_callback", { p_callback_id: cb.id, p_status: "completed", p_note: summary });
    if (done.error) { setBusy(false); return setError(explain(done.error)); }
    if (fin.next.startsWith("follow_up") && cb.customer_id) {
      const days = Number(fin.next.split("_")[2]);
      const dueDay = new Date(Date.now() + days * 86400000).toLocaleDateString("en-CA", { timeZone: tz });
      const t = await supabase.rpc("zella_staff_create_task", {
        p_business_id: workspace.id, p_customer_id: cb.customer_id,
        p_title: `Follow up with ${nameOr(personName(person), "the caller")}`, p_due_at: zonedDateTime(dueDay, "09:00", tz).toISOString(),
        p_assigned_to: cb.assigned_to ?? null, p_priority: cb.priority ?? "normal",
      });
      if (t.error) { setBusy(false); onChanged(); return setError(`Callback closed, but the follow up task failed: ${explain(t.error)}`); }
    }
    setBusy(false);
    // a follow up needs a known person; say so rather than finish as if the task was added
    onNotice(fin.next.startsWith("follow_up") && !cb.customer_id
      ? "Callback finished. No follow up task was added: this callback isn't linked to a customer."
      : "Callback finished.");
    onChanged();
    onClose();
  }

  const [label, tone] = paymentStopStatus(cb, stop) ?? CB_STATUS[cb.status] ?? [cb.status, ""];
  // paused for payment: it goes to a person, so never "will call" or "retries" beside it (CodeAnt on #887)
  const paused = pausedForPayment(cb, stop);
  return (
    <Modal wide title={callerName(personName(person))} onClose={onClose} busy={busy}
      description={`${CB_REASON[cb.reason] ?? "Call back"}, ${closed ? `closed ${timeAgo(cb.completed_at ?? cb.updated_at)}` : `due ${when(cb.due_at, tz)}`}`}>
      <div className="ba-modal-body">
        {(error || loadError) && <p className="ba-error" role="alert">{error || loadError}</p>}
        {blocked && <div className="ba-banner error">This person asked not to be contacted. Don't call or text them.</div>}
        <div className="ba-kn-head">
          <Pill tone={tone}>{label}</Pill>
          {cb.priority !== "normal" && <Pill tone={PRIORITY_TONE[cb.priority]}>{cb.priority === "urgent" ? "Urgent" : "High priority"}</Pill>}
          <Pill>{cb.attempts} of {cb.max_attempts} tries</Pill>
          {!paused && cb.status === "retry_scheduled" && <Pill tone="info">Zella Voice retries {when(cb.due_at, tz)}</Pill>}
          {!paused && cb.auto_call && !closed && <Pill tone="info">Your AI receptionist will call</Pill>}
          {cb.contact_number && !blocked && <a className="ba-btn sm" href={`tel:${cb.contact_number}`}><Icon name="call" size="sm" />{formatPhoneUs(cb.contact_number)}</a>}
          {person && <button type="button" className="ba-btn sm" onClick={() => { onClose(); onOpenPerson(person.id); }}>Open profile</button>}
        </div>
        {cb.summary && <p className="ba-item-text">{cb.summary}</p>}
        {cb.note && <p className="ba-muted">{cb.note}</p>}
        {last && <p className="ba-muted">Last try: {ATTEMPT_LABEL[last.outcome] ?? last.outcome}, {timeAgo(last.attempted_at)}.</p>}

        <h3 className="ba-sub">Tries</h3>
        {!data?.length ? <p className="ba-muted">No tries yet.</p> : (
          <ul className="ba-threads">
            {data.map((a) => (
              <li key={a.id}>
                <span className="ba-thread-icon"><Icon name={a.outcome === "connected" ? "call" : "phone_missed"} size="sm" /></span>
                <div><strong>{ATTEMPT_LABEL[a.outcome] ?? a.outcome}</strong><small>Try {a.attempt_no}, {when(a.attempted_at, tz)}{a.initiated_by === "system" ? ", AI receptionist" : ""}{a.notes ? `, ${a.notes}` : ""}</small></div>
              </li>
            ))}
          </ul>
        )}

        {!closed && stopped && <p className="ba-muted">{PAYMENT_STOP_READ_ONLY}</p>}
        {!closed && !stopped && !canAssignWork(workspace.role) && (
          <>
            <h3 className="ba-sub">Assigned to</h3>
            <Assignee id={cb.assigned_to} nameOf={roster.nameOf} />
            {!mine && <p className="ba-muted">{notYoursWords("callback", cb.assigned_to, roster.nameOf[cb.assigned_to])}</p>}
          </>
        )}
        {!closed && !stopped && mine && (
          <>
            {canAssignWork(workspace.role) && <><h3 className="ba-sub">Assigned to</h3>
            <div className="ba-inline-form">
              <select value={owner} onChange={(e) => setOwner(e.target.value)} aria-label="Assigned to">
                <option value="">Unassigned</option>
                {roster.list.map((m) => <option key={m.user_id} value={m.user_id}>{m.name}</option>)}
              </select>
              <button type="button" className="ba-btn sm" disabled={busy || !owner || owner === (cb.assigned_to ?? "")} onClick={assign}>Assign</button>
            </div></>}

            <Field label="Note" full><textarea rows={2} value={note} onChange={(e) => setNote(e.target.value)} placeholder="What happened? Optional." /></Field>
            <div className="ba-form-actions wrap">
              <button type="button" className="ba-btn primary sm" disabled={busy} onClick={() => setFinishing(true)}>Mark contacted</button>
              <button type="button" className="ba-btn sm" disabled={busy} onClick={() => attempt("no_answer", "No answer noted.")}>No answer</button>
              <button type="button" className="ba-btn sm" disabled={busy} onClick={() => attempt("voicemail", "Voicemail noted.")}>Left voicemail</button>
              <button type="button" className="ba-btn sm" disabled={busy} onClick={() => attempt("invalid_number", "Number marked as not working.")}>Number not working</button>
              <button type="button" className="ba-btn sm" disabled={busy || cb.status === "in_progress"} onClick={() => update("in_progress", "Marked as in progress.")}>I'm calling now</button>
              <button type="button" className="ba-btn sm" disabled={busy} onClick={() => update("waiting_on_customer", "Waiting on the customer.")}>Waiting on them</button>
              <button type="button" className="ba-btn sm" disabled={busy || cb.status === "escalated"} onClick={() => update("escalated", "Escalated to a person.")}>Escalate</button>
              <button type="button" className="ba-btn sm danger-outline" disabled={busy} onClick={() => update("cancelled", "Callback canceled.")}>Cancel callback</button>
            </div>

            {finishing && (
              <form className="ba-form-grid ba-finish" onSubmit={finish}>
                <Field label="What happened?"><select value={fin.outcome} onChange={(e) => setFin({ ...fin, outcome: e.target.value })}>{OUTCOMES.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></Field>
                <Field label="What's next?" hint={!cb.customer_id && fin.next !== "none" ? "Follow up tasks need a known person. This callback isn't linked to one, so no task will be added." : undefined}>
                  <select value={fin.next} onChange={(e) => setFin({ ...fin, next: e.target.value })}>{NEXT.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
                </Field>
                <div className="full ba-form-actions">
                  <button type="submit" className="ba-btn primary sm" disabled={busy}>{busy ? "Saving…" : "Finish callback"}</button>
                  <button type="button" className="ba-btn sm" onClick={() => setFinishing(false)}>Not yet</button>
                </div>
              </form>
            )}

            <h3 className="ba-sub">Move to another time</h3>
            <div className="ba-form-grid">
              <Field label="Day"><input type="date" min={todayInput(tz)} value={date} onChange={(e) => setDate(e.target.value)} /></Field>
              <Field label="Time"><input type="time" value={time} onChange={(e) => setTime(e.target.value)} /></Field>
            </div>
            <div className="ba-form-actions"><button type="button" className="ba-btn sm" disabled={busy} onClick={reschedule}>Move callback</button></div>
            <p className="ba-muted">Times outside your calling hours move to the next available time.</p>
          </>
        )}
      </div>
    </Modal>
  );
}

const TABS = [["now", "Due now"], ["upcoming", "Upcoming"], ["overdue", "Overdue"], ["person", "Needs a person"], ["done", "Completed"]];

// The Callbacks tab of Calls (calls/CallsHub.jsx has the title). Everyone still waiting for a call is read, so a queue is
// never cut short; finished ones are read a page at a time, newest first. Lists show names, never numbers.
export function CallbacksPage({ workspace, refreshKey, onNotice, onOpenPerson, onChanged }) {
  const tz = workspace.timezone;
  const [tab, setTab] = useState(null);
  const [page, setPage] = useState(0);
  const [open, setOpen] = useState(null); // { cb, finishing }
  const [adding, setAdding] = useState(false);
  const roster = useRoster(workspace);
  // the failed payment stop (R12e): nothing here can be added or changed (R12b); a phone call is still the person's own
  const stopped = useStopped();
  const ui = usePhoneUi();
  const closedList = `(${CB_CLOSED.join(",")})`;
  const waiting = useLoad(async () => {
    const rows = await allRows((from, to) => supabase.from("callbacks").select("*").eq("business_id", workspace.id).not("status", "in", closedList)
      .order("due_at", { ascending: true, nullsFirst: false }).order("id").range(from, to));
    return { rows, stop: await loadPaymentStop(supabase, workspace.id) };   // zella_payment_stop_state (R12d)
  }, [workspace.id, refreshKey]);
  const now = Date.now();
  const groups = useMemo(() => {
    const g = { now: [], upcoming: [], overdue: [], person: [], done: [] };
    (waiting.data?.rows ?? []).forEach((r) => g[queueOf(r)].push(r));
    return g;
  }, [waiting.data]);
  const active = tab ?? (groups.person.length ? "person" : groups.overdue.length ? "overdue" : groups.now.length ? "now" : "upcoming");
  const finished = useLoad(async () => {
    if (active !== "done") return null;
    const { data: rows, count, error } = await supabase.from("callbacks").select("*", { count: "exact" }).eq("business_id", workspace.id).in("status", CB_CLOSED)
      .order("completed_at", { ascending: false, nullsFirst: false }).order("id").range(page * PAGE_SIZE, (page + 1) * PAGE_SIZE - 1);
    if (error) throw error;
    return { page, rows, total: count ?? rows.length };
  }, [workspace.id, refreshKey, active === "done", page]);

  const source = active === "done" ? finished : waiting;
  const lastPage = Math.max(0, Math.ceil(groups[active].length / PAGE_SIZE) - 1), at = active === "done" ? page : Math.min(page, lastPage);
  const ready = active === "done" ? finished.data?.page === page : Boolean(waiting.data);
  const shown = !ready ? [] : active === "done" ? finished.data.rows : groups[active].slice(at * PAGE_SIZE, (at + 1) * PAGE_SIZE);
  const total = active === "done" ? finished.data?.total ?? 0 : groups[active].length;
  // the names, wishes and latest try of the callbacks on this page
  const ids = shown.map((r) => r.id).join(",");
  const about = useLoad(async () => {
    if (!shown.length) return { people: {}, last: {} };
    const [people, tries] = await Promise.all([
      loadPeople(shown.map((r) => r.customer_id)),
      supabase.from("callback_attempts").select("callback_id, outcome, attempted_at, attempt_no").in("callback_id", shown.map((r) => r.id)).order("attempted_at", { ascending: false }).limit(1000),
    ]);
    const last = {};
    (tries.data ?? []).forEach((a) => { if (!last[a.callback_id]) last[a.callback_id] = a; });
    return { people, last };
  }, [ids, source.data]);
  const data = { people: about.data?.people ?? {}, last: about.data?.last ?? {}, stop: waiting.data?.stop };
  const reload = () => { waiting.reload(); if (active === "done") finished.reload(); };
  const changed = () => { reload(); onChanged?.(); };
  const choose = (value) => { setTab(value); setPage(0); };
  // no call is offered to someone who asked for none, or whose wishes couldn't be read
  const callable = (c, person) => Boolean(c.contact_number) && !optedOut(person) && (!c.customer_id || Boolean(person));

  async function callNow(cb) {
    // Starting a call by hand marks it in progress so the try is counted once.
    if (stopped || !mayWorkOn(workspace, cb.assigned_to)) return;
    if (cb.status !== "in_progress") {
      await supabase.rpc("zella_update_callback", { p_callback_id: cb.id, p_status: "in_progress" });
      changed();
    }
  }

  return (
    <>
      <div className="tw:flex tw:flex-col tw:gap-3 tw:px-4 tw:pb-4">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
          <Choices label="Callbacks to show" value={active} onChange={choose} options={TABS.map(([k, l]) => [k, l, k === "done" ? 0 : groups[k].length])} />
          {!stopped && workspace.role !== "viewer" && <Button variant="outline" onClick={() => setAdding(true)}><Icon name="add_call" size="sm" />Add callback</Button>}
        </div>
        {groups.person.length > 0 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{groups.person.length === 1 ? "1 callback needs" : `${groups.person.length} callbacks need`} a person. Zella Voice has stopped calling.</p>}
        {source.error && ready && <KitNotice tone="warning" icon="history" role="alert" title="Showing the last list we loaded" action={<Button variant="outline" onClick={reload}>Try again</Button>}>{source.error}</KitNotice>}
        {about.error && <KitNotice tone="warning" icon="person" role="alert" title="The callers' details didn't load" action={<Button variant="outline" onClick={about.reload}>Try again</Button>}>Calling from this list is off until we know who asked not to be called.</KitNotice>}
      </div>
      <div className="tw:border-t tw:border-border" aria-busy={source.loading}>
      {!ready && !source.error ? <div className="tw:px-4"><StateView state="loading" rows={4} /></div>
        // no successful read yet (the first one failed): only the error and its Try again, never "Nothing here"
        : !ready ? <StateView state="error" title="The callbacks didn't load" detail={source.error} onRetry={reload} /> : !shown.length ? (
        <StateView state="empty" title={active === "done" ? "Nothing finished yet" : "Nothing here"}
          detail={active === "person" ? "When Zella Voice can't reach someone after its tries, or you escalate one, it shows up here."
            : active === "done" ? "Finished callbacks are kept here, with what happened."
            : "Missed calls, requests for a call back and failed transfers appear here with a time to call."} />
      ) : ui.phone ? (
        // On a phone (approved 25 Nov 2026, P20): swipe a callback left to Call or mark it Called. Called opens the same
        // "how did it go" form as on a desktop (it needs an outcome, so it is never done blind); the round button and
        // the "more" button on every row do the same without swiping.
        <div className="tw:px-2 tw:py-4">
          {active !== "done" && (stopped ? <p className="pn-hint">{PAYMENT_STOP_READ_ONLY}</p>
            : <p className="pn-hint"><Icon name="swipe_left" />Swipe a callback left to call or mark it called</p>)}
          <ul className="pn-list pn-swipes">
            {shown.map((c) => {
              const person = data.people[c.customer_id];
              const name = callerName(personName(person));
              const closed = CB_CLOSED.includes(c.status);
              const writable = !closed && !stopped && mayWorkOn(workspace, c.assigned_to);
              const blocked = optedOut(person);
              const late = active === "overdue" || (active === "now" && new Date(c.due_at).getTime() < now);
              // the same label as the desktop table (UX-1, UX-14). On its own line, with the row's width (no time beside
              // it), so the words are never cut off on a 360 px screen; the time is in the callback's details.
              const stopWord = paymentStopStatus(c, data.stop)?.[0];   // paused for payment, or Not sent when unknown
              const actions = closed ? [] : [
                callable(c, person) && { key: "call", label: "Call", icon: "call", tone: "call", href: `tel:${c.contact_number}`, onClick: () => callNow(c) },
                writable && { key: "called", label: "Called", icon: "check", tone: "done", onClick: () => setOpen({ cb: c, finishing: true }) },
              ].filter(Boolean);
              return (
                <SwipeRow key={c.id} actions={actions}>
                  <div className="pn-row">
                    {writable && <button type="button" className="pn-check" aria-label={`Mark ${name} called`} onClick={() => setOpen({ cb: c, finishing: true })} />}
                    <button type="button" className="pn-item" aria-haspopup="dialog" onClick={() => setOpen({ cb: c })}>
                      {closed && <span className="pn-lead" aria-hidden="true">{initials(name)}</span>}
                      <span className="pn-main"><strong>{name}</strong>{stopWord && <small>{stopWord}</small>}<small>{[CB_REASON[c.reason] ?? "Call back", blocked ? "Do not contact" : "", c.summary].filter(Boolean).join(", ")}</small></span>
                      {!stopWord && <span className={`pn-meta wide ${late ? "late" : ""}`}>{closed ? timeAgo(c.completed_at ?? c.updated_at) : late ? "Overdue" : whenWords(c.due_at, tz)}</span>}
                    </button>
                    <button type="button" className="pn-more" aria-label={`More for ${name}`} aria-haspopup="dialog" onClick={() => setOpen({ cb: c })}><Icon name="more_horiz" /></button>
                  </div>
                </SwipeRow>
              );
            })}
          </ul>
        </div>
      ) : (
        <Table>
          <TableHeader><TableRow>
            <TableHead className="tw:ps-4">Who</TableHead><TableHead>Reason</TableHead><TableHead>{active === "done" ? "Closed" : "Call at"}</TableHead>
            <TableHead className="tw:hidden tw:lg:table-cell">Tries</TableHead><TableHead className="tw:hidden tw:xl:table-cell">Assigned to</TableHead><TableHead className="tw:pe-4"><span className="tw:sr-only">Actions</span></TableHead>
          </TableRow></TableHeader>
          <TableBody>
            {shown.map((c) => {
              const person = data.people[c.customer_id];
              const name = callerName(personName(person));
              const last = data.last[c.id];
              const [label, tone] = paymentStopStatus(c, data.stop) ?? CB_STATUS[c.status] ?? [c.status, ""];
              const closed = CB_CLOSED.includes(c.status);
              const late = active === "overdue" || (active === "now" && new Date(c.due_at).getTime() < now);
              return (
                <TableRow key={c.id} className="tw:[&>td]:py-2 tw:[&>td]:whitespace-normal">
                  <TableCell className="tw:ps-4"><div className="tw:flex tw:items-center tw:gap-3"><PersonAvatar name={name} /><span className="tw:font-medium">{name}</span></div></TableCell>
                  <TableCell className="tw:max-w-sm">
                    <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                      {CB_REASON[c.reason] ?? "Call back"}
                      {c.priority !== "normal" && <StatusBadge tone={PRIORITY_TONE[c.priority]}>{c.priority === "urgent" ? "Urgent" : "High priority"}</StatusBadge>}
                      {!["new", "scheduled", "due"].includes(c.status) && <StatusBadge tone={tone || "neutral"}>{label}</StatusBadge>}
                      {optedOut(person) && <StatusBadge tone="danger">Do not contact</StatusBadge>}
                    </span>
                    {c.summary && <span className="tw:line-clamp-2 tw:text-muted-foreground">{c.summary}</span>}
                  </TableCell>
                  <TableCell className={late ? "tw:font-medium tw:text-destructive" : "tw:text-muted-foreground"}>{closed ? timeAgo(c.completed_at ?? c.updated_at) : whenWords(c.due_at, tz)}</TableCell>
                  <TableCell className="tw:hidden tw:text-muted-foreground tw:lg:table-cell">{c.attempts} of {c.max_attempts}{last && <span className="tw:block tw:text-xs">{ATTEMPT_LABEL[last.outcome] ?? last.outcome}</span>}</TableCell>
                  <TableCell className="tw:hidden tw:text-muted-foreground tw:xl:table-cell">{c.assigned_to ? roster.nameOf[c.assigned_to] ?? "Team member" : "Unassigned"}</TableCell>
                  <TableCell className="tw:pe-4">
                    <div className="tw:flex tw:flex-wrap tw:justify-end tw:gap-2">
                      {!closed && callable(c, person) && <Button asChild><a href={`tel:${c.contact_number}`} aria-label={`Call ${name} now`} onClick={() => callNow(c)}><Icon name="call" size="sm" />Call now</a></Button>}
                      {!closed && !stopped && mayWorkOn(workspace, c.assigned_to) && <Button variant="outline" aria-label={`Mark ${name} contacted`} onClick={() => setOpen({ cb: c, finishing: true })}>Mark contacted</Button>}
                      <Button variant="outline" aria-label={`Details of the callback for ${name}`} onClick={() => setOpen({ cb: c })}>Details</Button>
                    </div>
                  </TableCell>
                </TableRow>
              );
            })}
          </TableBody>
        </Table>
      )}
      {ready && shown.length > 0 && <PageRow page={at} total={total} shown={shown.length} size={PAGE_SIZE} hasNext={(at + 1) * PAGE_SIZE < total} busy={source.loading} onPrev={() => setPage(at - 1)} onNext={() => setPage(at + 1)} noun="callback" />}
      </div>
      {open && (
        <CallbackDetail
          key={open.cb.id + (open.finishing ? "f" : "")}
          cb={open.cb} person={data.people[open.cb.customer_id]} last={data.last[open.cb.id]} stop={data.stop} roster={roster}
          startFinishing={open.finishing} workspace={workspace}
          onClose={() => setOpen(null)} onChanged={changed} onNotice={onNotice} onOpenPerson={onOpenPerson}
        />
      )}
      {adding && <NewCallbackModal workspace={workspace} onClose={() => setAdding(false)} onSaved={(m) => { setAdding(false); onNotice(m); changed(); }} />}
    </>
  );
}
