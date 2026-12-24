import { useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill, personName } from "./BusinessUI";
import { timeAgo, todayInput, zonedDateTime } from "./businessTime";
import { explain, orThrow, useLoad } from "./BusinessShared";
import { callerName } from "./calls/callWords";
import { nameOr } from "./home/homeReads";
import { formatPhoneUs } from "./lib/format";
import { ATTEMPT_LABEL, CB_CLOSED, CB_REASON, CB_STATUS, PRIORITY_TONE, when } from "./BusinessWork";
import { Assignee } from "./BusinessLeads";
import { PAYMENT_STOP_READ_ONLY, pausedForPayment, paymentStopStatus } from "./paymentStop";
import { useStopped } from "./paymentStopContext";
import { canAssignWork, mayWorkOn, notYoursWords } from "./crm/assignee";
import { ContactLink } from "./crm/ContactLink";

/* One callback's own pop up, from the open call on Calls (calls/CallView.jsx): its tries, who has it, what came of it, another time.
   Zella Voice's own retries follow the business's rules (tries allowed, delay between tries, calling hours); people never bypass an
   opt-out here. */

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

export function CallbackDetail({ cb, person, last, stop, roster, workspace, startFinishing, onClose, onChanged, onNotice, onOpenPerson }) {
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
          {cb.contact_number && !blocked && <ContactLink channel="call" id={person?.id} number={person?.phone === cb.contact_number ? undefined : cb.contact_number} to={cb.contact_number} className="ba-btn sm" otherwise={<span className="ba-muted">Opted out of calls</span>}><Icon name="call" size="sm" />{formatPhoneUs(cb.contact_number)}</ContactLink>}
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
