import { useEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill, initials, personName } from "./BusinessUI";
import { formatDay, formatTime, timeAgo, todayInput, zonedDateTime } from "./businessTime";
import { PhoneField } from "./formFields";
import { validatePhone } from "./formValidation";
import { noteIcon, noteStyle, pickQuiet, voiceTitle } from "./zellaVoice";
import { chime, desktopAlert, deviceAlerts, tabCount, unlockAlerts } from "./liveAlerts";
import { Empty, Notice, PageHead, Segment, explain, loadPeople, orThrow, plural, useLoad } from "./BusinessShared";
import { usePhoneUi } from "./navigation/phoneContext";
import { Skeleton, SwipeRow, usePendingViews } from "./navigation/PhoneNav";
import { BottomSheet } from "./navigation/BottomSheet";
import { createPendingStore, deferChange, pendingToastText, undoAll } from "./navigation/phoneHelpers";
import { keepaliveReady, sendKeepalive } from "./navigation/keepalive";
import { loadRead, mergeBellNotes, needsNowNotes, pruneRead, saveRead } from "./crm/needsNowNotes";
import { useStopped } from "./paymentStopContext";
import { Button } from "@/components/ui/button";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import { PAYMENT_STOP_READ_ONLY } from "./paymentStop";
import { mayWorkOn } from "./crm/assignee";

/* ------------------------------------------------------------------ */
/* Shared bits                                                         */
/* ------------------------------------------------------------------ */

export const PRIORITY_TONE = { urgent: "danger", high: "warning", normal: "" };
export const when = (value, tz) => (value ? `${formatDay(value, tz)}, ${formatTime(value, tz)}` : "None");

// Search is limited to the business being worked in: someone who belongs to several businesses can read all of
// their customers, and picking one from another business would link it to the wrong place.
export function PersonPicker({ businessId, label = "Person", value, onChange, hint }) {
  const [query, setQuery] = useState("");
  const [rows, setRows] = useState([]);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    const text = query.trim();
    if (text.length < 2 || !businessId) { setRows([]); return undefined; }
    let live = true;
    const safe = text.replace(/[%,()*]/g, " ");
    const timer = setTimeout(async () => {
      const { data, error } = await supabase.from("customers").select("id, first_name, last_name, company_name, phone, email")
        .eq("business_id", businessId)
        .or(`first_name.ilike.*${safe}*,last_name.ilike.*${safe}*,phone.ilike.*${safe}*,email.ilike.*${safe}*`).limit(6);
      if (!live) return;
      setFailed(Boolean(error));
      setRows(error ? [] : data ?? []);
    }, 250);
    return () => { live = false; clearTimeout(timer); };
  }, [query, businessId]);

  if (value) {
    return (
      <Field label={label}>
        <div className="ba-status-row">
          <strong>{personName(value) ?? value.name ?? value.phone}</strong>
          <button type="button" className="ba-btn sm" onClick={() => onChange(null)}>Change</button>
        </div>
      </Field>
    );
  }
  return (
    <Field label={label} hint={hint ?? "Search by name, phone or email."}>
      <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Start typing…" />
      {failed && query.trim().length >= 2 && <small className="ba-error" role="alert">Search didn't load. Keep typing to try again.</small>}
      {rows.length > 0 && (
        <ul className="ba-picklist">
          {rows.map((p) => (
            <li key={p.id}><button type="button" onClick={() => onChange(p)}>{personName(p) ?? "Unnamed"}<small>{p.phone ?? p.email ?? ""}</small></button></li>
          ))}
        </ul>
      )}
    </Field>
  );
}

function useAction(onNotice, reload, onChanged) {
  const [working, setWorking] = useState(null);
  const [error, setError] = useState("");
  async function run(key, work, message) {
    setWorking(key);
    setError("");
    const { error: failure } = await work();
    setWorking(null);
    if (failure) { setError(explain(failure)); return false; }
    if (message) onNotice?.(message);
    reload?.();
    onChanged?.();
    return true;
  }
  return { working, error, setError, run };
}

/* ------------------------------------------------------------------ */
/* Callbacks                                                           */
/* ------------------------------------------------------------------ */

export const CB_REASON = {
  missed_call: "Missed call", new_lead: "New lead", requested: "Asked for a call back", needs_human: "Needs a person",
  transfer_failed: "Transfer didn't connect", appointment_request: "Appointment request", booking_failed: "Booking failed", after_hours: "After hours", other: "Call back",
};
export const CB_STATUS = {
  new: ["New", ""], scheduled: ["Scheduled", "warning"], due: ["Due", "warning"], in_progress: ["In progress", "info"], contacted: ["Reached", "success"],
  reschedule_requested: ["Reschedule requested", "warning"], retry_scheduled: ["Will retry", "warning"], waiting_on_customer: ["Waiting on them", ""],
  completed: ["Done", "success"], cancelled: ["Canceled", ""], escalated: ["Escalated", "danger"], needs_review: ["Needs a person", "danger"],
};
export const CB_CLOSED = ["completed", "cancelled"];
export const ATTEMPT_LABEL = { connected: "Reached them", no_answer: "No answer", busy: "Busy", voicemail: "Voicemail", invalid_number: "Number not working", failed_connection: "Call failed", declined: "Declined" };

export function NewCallbackModal({ workspace, onClose, onSaved }) {
  const [person, setPerson] = useState(null);
  const [form, setForm] = useState({ phone: "", note: "", date: "", time: "", priority: "normal" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [showErrors, setShowErrors] = useState(false);
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  const tz = workspace.timezone;

  async function save(event) {
    event.preventDefault();
    setShowErrors(true);
    const phone = (person?.phone ?? form.phone).trim();
    if (!phone) return setError("Add a phone number.");
    if (!person && validatePhone(phone, { required: true })) return setError(`Phone: ${validatePhone(phone, { required: true })}`);
    setBusy(true);
    const when_ = form.date && form.time ? zonedDateTime(form.date, form.time, tz).toISOString() : null;
    const { error: failure } = await supabase.rpc("zella_staff_create_callback", {
      p_business_id: workspace.id, p_contact_number: phone, p_summary: form.note.trim() || null, p_preferred_at: when_, p_customer_id: person?.id ?? null, p_priority: form.priority,
    });
    setBusy(false);
    if (failure) return setError(explain(failure));
    onSaved("Callback added.");
  }

  return (
    <Modal title="Add a callback" description="Someone who needs a call back." onClose={onClose} busy={busy}
      footer={<><button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="submit" form="ba-new-callback" className="ba-btn primary" disabled={busy}>{busy ? "Saving…" : "Add callback"}</button></>}>
      <form id="ba-new-callback" className="ba-modal-body" onSubmit={save}>
        {error && <p className="ba-error" role="alert">{error}</p>}
        <PersonPicker businessId={workspace.id} label="Who" value={person} onChange={setPerson} hint="Optional. Or type a number below." />
        <div className="ba-form-grid">
          {!person && <Field label="Phone" bare><PhoneField value={form.phone} onChange={(phone) => setForm((f) => ({ ...f, phone }))} required showErrors={showErrors} label="Phone" /></Field>}
          <Field label="Priority"><select value={form.priority} onChange={set("priority")}><option value="normal">Normal</option><option value="high">High</option><option value="urgent">Urgent</option></select></Field>
          <Field label="Best day" hint="Optional."><input type="date" min={todayInput(tz)} value={form.date} onChange={set("date")} /></Field>
          <Field label="Best time"><input type="time" value={form.time} onChange={set("time")} /></Field>
          <Field label="What is it about?" full><textarea rows={3} value={form.note} onChange={set("note")} /></Field>
        </div>
      </form>
    </Modal>
  );
}

/* ------------------------------------------------------------------ */
/* Tasks (and possible duplicates)                                     */
/* ------------------------------------------------------------------ */

const TASK_KIND = {
  follow_up: "Follow up", overdue_contact: "Lead not contacted", duplicate_review: "Possible duplicate", onboarding: "Onboarding", quote_review: "Open quote",
  staff_unavailable: "Staff unavailable", appointment_request: "Appointment request", reactivation: "Win back", other: "Task",
};

export function NewTaskModal({ workspace, about = null, onClose, onSaved }) {
  const [person, setPerson] = useState(about);
  const [form, setForm] = useState({ title: "", date: "", time: "", priority: "normal" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  async function save(event) {
    event.preventDefault();
    if (!form.title.trim()) return setError("Give it a short title.");
    setBusy(true);
    const due = form.date ? zonedDateTime(form.date, form.time || "09:00", workspace.timezone).toISOString() : null;
    const { error: failure } = await supabase.rpc("zella_staff_create_task", { p_business_id: workspace.id, p_customer_id: person?.id ?? null, p_title: form.title, p_due_at: due, p_priority: form.priority });
    setBusy(false);
    if (failure) return setError(explain(failure));
    onSaved("Task added.");
  }
  return (
    <Modal title="Add a task" onClose={onClose} busy={busy}
      footer={<><button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button><button type="submit" form="ba-new-task" className="ba-btn primary" disabled={busy}>{busy ? "Saving…" : "Add task"}</button></>}>
      <form id="ba-new-task" className="ba-modal-body" onSubmit={save}>
        {error && <p className="ba-error" role="alert">{error}</p>}
        <div className="ba-form-grid">
          <Field label="What needs doing?" full><input value={form.title} onChange={set("title")} autoFocus /></Field>
          <Field label="Due day"><input type="date" min={todayInput(workspace.timezone)} value={form.date} onChange={set("date")} /></Field>
          <Field label="Time"><input type="time" value={form.time} onChange={set("time")} /></Field>
          <Field label="Priority"><select value={form.priority} onChange={set("priority")}><option value="normal">Normal</option><option value="high">High</option><option value="urgent">Urgent</option></select></Field>
        </div>
        <PersonPicker businessId={workspace.id} label="About (optional)" value={person} onChange={setPerson} />
      </form>
    </Modal>
  );
}

export function TasksPage({ workspace, refreshKey, onNotice, onOpenPerson, onChanged }) {
  const tz = workspace.timezone;
  const stopped = useStopped();   // the failed payment stop: no task can be added or changed (R12b)
  const [filter, setFilter] = useState("open");
  const [adding, setAdding] = useState(false);
  const { data, error, loading, reload } = useLoad(async () => {
    // every read (opening, Refresh, pull to refresh, a refresh key, a reload after a change) notes the quick changes
    // already settled when it starts; once its data is on screen (the effect below), exactly those give way
    const settledBefore = store.settledSnapshot();
    const tasks = orThrow(await supabase.from("crm_tasks").select("*").eq("business_id", workspace.id).order("due_at", { ascending: true, nullsFirst: false }).limit(300));
    const dups = orThrow(await supabase.from("duplicate_reviews").select("*").eq("business_id", workspace.id).eq("status", "open").order("created_at", { ascending: false }).limit(50));
    return { tasks, dups, people: await loadPeople([...tasks.map((t) => t.customer_id), ...dups.map((d) => d.customer_id)]), settledBefore };
  }, [workspace.id, refreshKey]);
  const { working, error: actionError, run } = useAction(onNotice, reload, onChanged);
  // On a phone (approved 25 Nov 2026, P19 and P20): a task marked done leaves the list at once, with Undo. It is only
  // sent once the Undo window has passed, so Undo never needs to reopen anything; if sending fails it comes back.
  const ui = usePhoneUi();
  // the app keeps the waiting changes (navigation/PhoneNav.jsx usePendingStore): leaving Tasks neither sends them early
  // nor loses their Undo; a page outside the app (no store given) keeps its own
  const [ownStore] = useState(createPendingStore);
  const store = ui.pending ?? ownStore;
  // a task sent while this page is open stays hidden until the list has been read fresh: a failed refresh would
  // otherwise bring the completed or dismissed task back next to the error
  const views = usePendingViews(store, () => { reload(); }, "tasks");
  // useLoad only puts data on screen from a read that worked and wasn't overtaken: that read's snapshot is acknowledged
  // (a failed read leaves the data, and so the settled tasks, as they were)
  useEffect(() => { if (data?.settledBefore) store.clearSettledSnapshot(data.settledBefore, "tasks"); }, [data, store]);
  useEffect(() => (store === ownStore ? () => { ownStore.flushAll(); } : undefined), [store, ownStore]);
  const [rowMenu, setRowMenu] = useState(null);
  // done, or dismissed (cancel): both leave the list at once with Undo and are sent after the Undo window
  function quickDone(t, cancel = false) {
    if (store.has(t.id)) return;
    const change = deferChange({
      commit: async () => {
        const { error: failure } = await supabase.rpc("zella_complete_task", cancel ? { p_task_id: t.id, p_cancel: true } : { p_task_id: t.id });
        if (failure) throw failure;
        store.succeed(t.id);
        onChanged?.();
      },
      revert: () => store.rollback(t.id),   // this change only: an earlier settled one stays until a read acknowledges it
      beacon: () => sendKeepalive("rpc", "zella_complete_task", cancel ? { p_task_id: t.id, p_cancel: true } : { p_task_id: t.id }),
      beaconReady: keepaliveReady,
      onError: (err) => ui.toast(`Couldn't ${cancel ? "dismiss it" : "mark it done"}, so it's back on the list. ${explain(err)}`),
    });
    store.add(t.id, change, { hidden: true });
    ui.toast(pendingToastText(cancel ? "Task dismissed" : "Task marked done", store.waiting()), { undo: () => undoAll(store.changes()) });
  }
  const mine = (t) => mayWorkOn(workspace, t.assigned_to, { nobody: true });   // staff: never someone else's task (D-231)
  const doneHere = { has: (id) => Boolean(views.get(id)?.hidden) };

  const tasks = data?.tasks ?? [];
  const open = tasks.filter((t) => t.status === "open" && !doneHere.has(t.id));
  const shown = filter === "open" ? open : tasks.filter((t) => t.status !== "open").sort((a, b) => new Date(b.completed_at ?? b.created_at) - new Date(a.completed_at ?? a.created_at));
  const dups = data?.dups ?? [];
  const now = Date.now();

  return (
    <>
      {/* counts and "nothing waiting" only from a read that worked: before it, or after a failed first read, no count */}
      <PageHead crumb="Customers / Tasks and follow ups" title="Tasks and follow ups" sub={!data ? undefined : open.length ? `${plural(open.length, "thing")} to do.` : "Nothing waiting. Zella Voice adds tasks when a lead needs contacting, a quote is open or a booking needs rearranging."}>
        {!stopped && <button type="button" className="ba-btn primary" onClick={() => setAdding(true)}><Icon name="add_task" size="sm" />Add task</button>}
        <Segment label="Task filter" value={filter} onChange={setFilter} options={[["open", data ? `To do (${open.length})` : "To do"], ["done", "Done"]]} />
      </PageHead>
      <Notice error={error || actionError} onRetry={reload} />

      {dups.length > 0 && filter === "open" && (
        <section className="ba-panel">
          <div className="ba-panel-head"><div className="ba-panel-title"><div><h2>Possible duplicates ({dups.length})</h2><p className="ba-muted">Zella Voice found a match it wasn't sure about, so it created nothing. You decide.</p></div></div></div>
          <div className="ba-panel-body ba-stack">
            {dups.map((d) => {
              const existing = data.people[d.customer_id];
              const inc = d.incoming ?? {};
              return (
                <div key={d.id} className="ba-dup">
                  <div><small>Already in your list</small><strong>{personName(existing) ?? "Unnamed"}</strong><span className="ba-muted">{existing?.phone ?? ""} {existing?.email ?? ""}</span></div>
                  <div><small>New inquiry</small><strong>{[inc.first_name, inc.last_name].filter(Boolean).join(" ") || "Unnamed"}</strong><span className="ba-muted">{inc.phone ?? ""} {inc.email ?? ""}</span></div>
                  {!stopped && <div className="ba-form-actions wrap">
                    {d.customer_id && <button type="button" className="ba-btn primary sm" disabled={working === `m-${d.id}`} onClick={() => run(`m-${d.id}`, () => supabase.rpc("zella_resolve_duplicate", { p_review_id: d.id, p_action: "merge" }), "Added to the existing record.")}>Same person: merge</button>}
                    <button type="button" className="ba-btn sm" disabled={working === `m-${d.id}`} onClick={() => run(`m-${d.id}`, () => supabase.rpc("zella_resolve_duplicate", { p_review_id: d.id, p_action: "keep_separate" }), "Added as a new person.")}>Different person</button>
                    <button type="button" className="ba-btn sm" disabled={working === `m-${d.id}`} onClick={() => run(`m-${d.id}`, () => supabase.rpc("zella_resolve_duplicate", { p_review_id: d.id, p_action: "dismiss" }), "Dismissed.")}>Dismiss</button>
                  </div>}
                </div>
              );
            })}
          </div>
        </section>
      )}

      {loading && !data ? (ui.phone ? <Skeleton label="Loading tasks" /> : <p className="ba-muted">Loading…</p>)
        // a failed first read: only the error and its Try again above, never "All caught up"
        : !data ? null : !shown.length ? (
        <Empty title={filter === "open" ? "All caught up" : "Nothing done yet"}>{filter === "open" ? "New tasks show up here." : "Finished tasks are kept here."}</Empty>
      ) : ui.phone ? (
        <>
          {filter === "open" && (stopped ? <p className="pn-hint">{PAYMENT_STOP_READ_ONLY}</p>
            : <p className="pn-hint"><Icon name="swipe_left" />Swipe a task left to call back or mark it done</p>)}
          <ul className="pn-list pn-swipes">
            {shown.map((t) => {
              const person = data.people[t.customer_id];
              const isOpen = t.status === "open";
              const late = isOpen && t.due_at && new Date(t.due_at).getTime() < now;
              const callable = isOpen && person?.phone && !person.do_not_call && !person.do_not_contact;
              const actions = isOpen ? [
                callable && { key: "call", label: "Call back", icon: "phone_callback", tone: "call", href: `tel:${person.phone}` },
                !stopped && mine(t) && { key: "done", label: "Done", icon: "check", tone: "done", onClick: () => quickDone(t) },
              ].filter(Boolean) : [];
              return (
                <SwipeRow key={t.id} actions={actions}>
                  <div className="pn-row">
                    {isOpen && !stopped && mine(t) && <button type="button" className="pn-check" aria-label={`Mark ${t.title} done`} onClick={() => quickDone(t)} />}
                    <button type="button" className="pn-item" aria-haspopup="dialog" onClick={() => setRowMenu(t)}>
                      <span className="pn-main">
                        <strong>{t.title}</strong>
                        <small>{[personName(person), t.body].filter(Boolean).join(", ") || (TASK_KIND[t.kind] ?? "Task")}</small>
                      </span>
                      <span className={`pn-meta ${late ? "late" : ""}`}>
                        {isOpen ? (late ? "Overdue" : t.due_at ? formatDay(t.due_at, tz) : "") : t.status === "done" ? "Done" : "Canceled"}
                      </span>
                    </button>
                    <button type="button" className="pn-more" aria-label={`More for ${t.title}`} aria-haspopup="dialog" onClick={() => setRowMenu(t)}><Icon name="more_horiz" /></button>
                  </div>
                </SwipeRow>
              );
            })}
          </ul>
        </>
      ) : (
        <div className="ba-stack">
          {shown.map((t) => {
            const person = data.people[t.customer_id];
            const late = t.status === "open" && t.due_at && new Date(t.due_at).getTime() < now;
            return (
              <article key={t.id} className="ba-panel">
                <div className="ba-panel-body">
                  <div className="ba-kn-head">
                    <strong>{t.title}</strong>
                    <Pill>{TASK_KIND[t.kind] ?? "Task"}</Pill>
                    {t.priority !== "normal" && <Pill tone={PRIORITY_TONE[t.priority]}>{t.priority === "urgent" ? "Urgent" : "High"}</Pill>}
                    {late && <Pill tone="danger">Overdue</Pill>}
                    {t.escalated_at && <Pill tone="danger">Escalated</Pill>}
                  </div>
                  {t.body && <p className="ba-item-text">{t.body}</p>}
                  <p className="ba-muted">
                    {t.status === "open" ? (t.due_at ? `Due ${when(t.due_at, tz)}` : "No due time") : `${t.status === "done" ? "Done" : "Canceled"} ${timeAgo(t.completed_at ?? t.created_at)}`}
                    {person && <>, <button type="button" className="ba-link" onClick={() => onOpenPerson(person.id)}>{personName(person)}</button></>}
                  </p>
                  {t.status === "open" && !stopped && mine(t) && (
                    <div className="ba-form-actions">
                      <button type="button" className="ba-btn primary sm" disabled={working === t.id} onClick={() => run(t.id, () => supabase.rpc("zella_complete_task", { p_task_id: t.id }), "Task done.")}>Mark done</button>
                      <button type="button" className="ba-btn sm" disabled={working === t.id} onClick={() => run(t.id, () => supabase.rpc("zella_complete_task", { p_task_id: t.id, p_cancel: true }), "Task dismissed.")}>Dismiss</button>
                    </div>
                  )}
                </div>
              </article>
            );
          })}
        </div>
      )}
      {adding && <NewTaskModal workspace={workspace} onClose={() => setAdding(false)} onSaved={(m) => { setAdding(false); onNotice(m); reload(); onChanged?.(); }} />}
      {rowMenu && (() => {
        const t = rowMenu;
        const person = data?.people[t.customer_id];
        const isOpen = t.status === "open" && !doneHere.has(t.id);
        const close = () => setRowMenu(null);
        return (
          <BottomSheet title={t.title} description={t.status === "open" ? (t.due_at ? `Due ${when(t.due_at, tz)}` : "No due time") : undefined} size="fit" onClose={close}>
            {t.body && <div className="pn-sheet-section"><p>{t.body}</p></div>}
            <div className="pn-menu-list">
              {isOpen && !stopped && mine(t) && <button type="button" className="pn-row-link" onClick={() => { close(); quickDone(t); }}><Icon name="check" /><span>Mark done</span></button>}
              {isOpen && person?.phone && !person.do_not_call && !person.do_not_contact && <a className="pn-row-link" href={`tel:${person.phone}`}><Icon name="phone_callback" /><span>Call back {personName(person)}</span></a>}
              {person && <button type="button" className="pn-row-link" onClick={() => { close(); onOpenPerson(person.id); }}><Icon name="person" /><span>Open {personName(person)}</span></button>}
              {isOpen && !stopped && mine(t) && <button type="button" className="pn-row-link" onClick={() => { close(); quickDone(t, true); }}><Icon name="do_not_disturb_on" /><span>Dismiss</span></button>}
            </div>
          </BottomSheet>
        );
      })()}
    </>
  );
}

/* ------------------------------------------------------------------ */
/* Waitlist                                                            */
/* ------------------------------------------------------------------ */

function JoinWaitlistModal({ workspace, term, onClose, onSaved }) {
  const [person, setPerson] = useState(null);
  const [form, setForm] = useState({ title: "", minutes: "30", from: "", to: "", notes: "" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const tz = workspace.timezone;
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  async function save(event) {
    event.preventDefault();
    if (!person) return setError(`Choose the ${term("customer").toLowerCase()}.`);
    setBusy(true);
    const { error: failure } = await supabase.rpc("zella_join_waitlist", {
      p_business_id: workspace.id, p_customer_id: person.id, p_title: form.title.trim() || null, p_duration_minutes: Number(form.minutes) || 30,
      p_earliest: form.from ? zonedDateTime(form.from, "00:00", tz).toISOString() : null,
      p_latest: form.to ? zonedDateTime(form.to, "23:59", tz).toISOString() : null, p_staff_id: null, p_notes: form.notes.trim() || null,
    });
    setBusy(false);
    if (failure) return setError(explain(failure));
    onSaved("Added to the waitlist.");
  }
  return (
    <Modal title="Add to the waitlist" description="If a time opens up, Zella Voice can offer it to them." onClose={onClose} busy={busy}
      footer={<><button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button><button type="submit" form="ba-waitlist" className="ba-btn primary" disabled={busy}>{busy ? "Saving…" : "Add to waitlist"}</button></>}>
      <form id="ba-waitlist" className="ba-modal-body" onSubmit={save}>
        {error && <p className="ba-error" role="alert">{error}</p>}
        <PersonPicker businessId={workspace.id} label={term("customer")} value={person} onChange={setPerson} />
        <div className="ba-form-grid">
          <Field label="For what?"><input value={form.title} onChange={set("title")} placeholder="e.g. Cleaning" /></Field>
          <Field label="How long (minutes)"><input type="number" min="5" step="5" value={form.minutes} onChange={set("minutes")} /></Field>
          <Field label="Any time from"><input type="date" min={todayInput(tz)} value={form.from} onChange={set("from")} /></Field>
          <Field label="Until"><input type="date" min={form.from || todayInput(tz)} value={form.to} onChange={set("to")} /></Field>
          <Field label="Notes" full><textarea rows={2} value={form.notes} onChange={set("notes")} /></Field>
        </div>
      </form>
    </Modal>
  );
}

export function WaitlistPage({ workspace, term, refreshKey, onNotice, onOpenPerson }) {
  const tz = workspace.timezone;
  const stopped = useStopped();   // the failed payment stop: nobody can be added or removed (R12b)
  const [filter, setFilter] = useState("active");
  const [adding, setAdding] = useState(false);
  const { data, error, loading, reload } = useLoad(async () => {
    const rows = orThrow(await supabase.from("waitlist_entries").select("*").eq("business_id", workspace.id).order("created_at", { ascending: true }).limit(300));
    return { rows, people: await loadPeople(rows.map((r) => r.customer_id)) };
  }, [workspace.id, refreshKey]);
  const { working, error: actionError, run } = useAction(onNotice, reload);
  const rows = data?.rows ?? [];
  const active = rows.filter((r) => r.status === "waiting" || r.status === "offered");
  const shown = filter === "active" ? active : rows.filter((r) => r.status === "booked" || r.status === "removed");

  return (
    <>
      <PageHead crumb="Schedule / Waitlist" title="Waitlist" sub="People who want an earlier time. When someone cancels, Zella Voice can offer the opening to the next person. Nothing is booked until they say yes.">
        {!stopped && <button type="button" className="ba-btn primary" onClick={() => setAdding(true)}><Icon name="playlist_add" size="sm" />Add to waitlist</button>}
        <Segment label="Waitlist filter" value={filter} onChange={setFilter} options={[["active", `Waiting (${active.length})`], ["past", "Booked or removed"]]} />
      </PageHead>
      <Notice error={error || actionError} onRetry={reload} />
      {loading && !data ? <p className="ba-muted">Loading…</p> : !shown.length ? (
        <Empty title={filter === "active" ? "Nobody is waiting" : "Nothing here yet"}>{filter === "active" ? <>Add {term("customers").toLowerCase()} who'd take an earlier time.{!stopped && <div className="ba-empty-actions"><button type="button" className="ba-btn sm" onClick={() => setAdding(true)}><Icon name="playlist_add" size="sm" />Add to waitlist</button></div>}</> : "Booked and removed entries are kept here."}</Empty>
      ) : (
        <div className="ba-stack">
          {shown.map((w) => {
            const person = data.people[w.customer_id];
            return (
              <article key={w.id} className="ba-panel">
                <div className="ba-panel-body">
                  <div className="ba-kn-head">
                    <button type="button" className="ba-link strong" onClick={() => person && onOpenPerson(person.id)}>{personName(person) ?? "Unnamed"}</button>
                    <Pill tone={w.status === "offered" ? "warning" : w.status === "booked" ? "success" : ""}>{w.status === "offered" ? "Offer sent" : w.status === "waiting" ? "Waiting" : w.status === "booked" ? "Booked" : "Removed"}</Pill>
                    {w.title && <Pill>{w.title}</Pill>}
                  </div>
                  <p className="ba-muted">
                    {w.duration_minutes} min, added {timeAgo(w.created_at)}
                    {(w.earliest_at || w.latest_at) && `, ${w.earliest_at ? formatDay(w.earliest_at, tz) : "any time"} to ${w.latest_at ? formatDay(w.latest_at, tz) : "open"}`}
                  </p>
                  {w.status === "offered" && <p className="ba-item-text">Offered {when(w.offered_start, tz)}. Waiting for their answer until {formatTime(w.offer_expires_at, tz)}.</p>}
                  {w.notes && <p className="ba-item-text">{w.notes}</p>}
                  {!stopped && (w.status === "waiting" || w.status === "offered") && (
                    <div className="ba-form-actions"><button type="button" className="ba-btn sm danger-outline" disabled={working === w.id} onClick={() => run(w.id, () => supabase.rpc("zella_remove_waitlist_entry", { p_id: w.id }), "Removed from the waitlist.")}>Remove</button></div>
                  )}
                </div>
              </article>
            );
          })}
        </div>
      )}
      {adding && <JoinWaitlistModal workspace={workspace} term={term} onClose={() => setAdding(false)} onSaved={(m) => { setAdding(false); onNotice(m); reload(); }} />}
    </>
  );
}

/* ------------------------------------------------------------------ */
/* Notifications bell                                                  */
/* ------------------------------------------------------------------ */

const POLL_MS = 20000;
const NOTE_LINE = "tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground";
const NOTE_TONE = { urgent: "danger", heads: "warning", good: "success" };

// Pop-ups for notifications that arrive while the CRM is open (urgent ones stay until closed).
function NoteToasts({ toasts, workspace, onOpen, onClose }) {
  useEffect(() => {
    const timers = toasts.filter((t) => t.severity !== "urgent").map((t) => setTimeout(() => onClose(t.id), 7000));
    return () => timers.forEach(clearTimeout);
  }, [toasts, onClose]);
  if (!toasts.length) return null;
  const host = document.querySelector(".ba-root") ?? document.body;
  return createPortal(
    <div className="ba-toasts" role="region" aria-label="New notifications" aria-live="polite">
      {toasts.map((n) => {
        const { icon, tone, kicker } = noteStyle(n);
        return (
          <div key={n.id} className={`ba-toast tone-${tone}`} role={n.severity === "urgent" ? "alert" : "status"}>
            <span className="ba-toast-icon"><Icon name={icon} size="sm" /></span>
            <button type="button" className="ba-toast-main" onClick={() => onOpen(n)}>
              <span className="ba-kicker">{kicker}</span>
              <strong>{voiceTitle(n, workspace)}</strong>
              {n.body && <small>{n.body}</small>}
            </button>
            <button type="button" className="ba-btn ghost sm" aria-label="Dismiss" onClick={() => onClose(n.id)}><Icon name="close" size="sm" /></button>
          </div>
        );
      })}
    </div>, host);
}

export function NotificationsBell({ workspace, onGo, needsNow }) {
  const [open, setOpen] = useState(false);
  // "Needs you now" in the bell (owner, 25 Nov 2026; crm/needsNowNotes.js): in the app only, one note per item, gone
  // once it is dealt with. Read state is kept on this device.
  const [readNotes, setReadNotes] = useState(() => loadRead(workspace.id));
  const [rows, setRows] = useState([]);
  const [missing, setMissing] = useState(false);
  const [failed, setFailed] = useState(false);
  const [loaded, setLoaded] = useState(false);   // a read of the notifications has worked
  const [toasts, setToasts] = useState([]);
  const [quiet] = useState(() => pickQuiet());
  const seen = useRef(null);

  async function load() {
    const { data, error } = await supabase.from("staff_notifications").select("*").eq("business_id", workspace.id).order("created_at", { ascending: false }).limit(30);
    // Only a table that isn't installed hides the bell; a passing network error keeps the last rows and says so.
    if (error) {
      if (["42P01", "PGRST205"].includes(error.code)) setMissing(true);
      else setFailed(true);
      return;
    }
    setMissing(false); setFailed(false); setLoaded(true);
    const list = data ?? [];
    // Anything new since the last look (not on the first load) announces itself.
    if (seen.current) {
      const fresh = list.filter((n) => !seen.current.has(n.id) && !n.read_at && Date.now() - new Date(n.created_at).getTime() < 15 * 60000);
      if (fresh.length) {
        const prefs = deviceAlerts();
        if (prefs.popups) setToasts((t) => [...fresh.slice(0, 3).reverse(), ...t].slice(0, 3));
        if (fresh.some((n) => n.kind === "usage_threshold")) window.dispatchEvent(new CustomEvent("zella:usage"));   // UsageLive refreshes now
        const top = fresh.find((n) => n.severity === "urgent") ?? fresh[0];
        const { tone } = noteIcon(top);
        if (prefs.sound) chime(tone);
        if (prefs.desktop) desktopAlert(voiceTitle(top, workspace), fresh.length > 1 ? `and ${fresh.length - 1} more` : top.body, () => go(top));
      }
    }
    seen.current = new Set(list.map((n) => n.id));
    setRows(list);
  }
  useEffect(() => {
    unlockAlerts();
    seen.current = null;
    load();
    const timer = setInterval(load, POLL_MS);
    const onFocus = () => load();
    window.addEventListener("focus", onFocus);
    return () => { clearInterval(timer); window.removeEventListener("focus", onFocus); tabCount(0); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [workspace.id]);

  const notes = useMemo(() => (needsNow ? needsNowNotes({ waiting: needsNow.waiting, waitingMore: needsNow.waitingMore, overdue: needsNow.overdue, overdueMore: needsNow.overdueMore, spam: needsNow.spam, at: needsNow.at }) : []), [needsNow]);
  const merged = useMemo(() => mergeBellNotes(rows, notes, readNotes, needsNow?.complete ?? {}, needsNow?.at), [rows, notes, readNotes, needsNow]);
  const shown = merged.rows;
  const unread = shown.filter((r) => !r.read_at);
  useEffect(() => { tabCount(unread.length); }, [unread.length]);
  // forget read notes that have left the bell, and mark read the server notifications whose call or task is dealt with
  useEffect(() => {
    // only after a round where every source was read: a source that failed must not make its read notes look gone
    if (!needsNow?.at || !needsNow.ready) return;
    const kept = pruneRead(readNotes, notes, { ...needsNow.complete, spam: needsNow.status?.spam === "ok" });
    if (kept.size !== readNotes.size) { setReadNotes(kept); saveRead(workspace.id, kept); }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [notes]);
  const staleTried = useRef(new Set());
  const staleSending = useRef(new Set());
  useEffect(() => {
    const ids = merged.stale.filter((id) => !staleTried.current.has(id) && !staleSending.current.has(id));
    if (!ids.length) return;
    // remembered only once the server has marked them read; a failed attempt is tried again on a later poll (this
    // runs again whenever the notifications or the "Needs you now" signals are read again)
    ids.forEach((id) => staleSending.current.add(id));
    const done = (ok) => { ids.forEach((id) => { staleSending.current.delete(id); if (ok) staleTried.current.add(id); }); if (ok) load(); };
    supabase.rpc("zella_mark_notifications_read", { p_ids: ids }).then(({ error }) => done(!error), () => done(false));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [merged.stale.join(","), rows, needsNow?.at]);
  const readHere = (keys) => setReadNotes((set) => { const next = new Set([...set, ...keys]); saveRead(workspace.id, next); return next; });
  async function markAll() {
    readHere(unread.filter((r) => r.derived).map((r) => r.key));
    const ids = unread.filter((r) => !r.derived).map((r) => r.id);
    if (!ids.length) return;
    await supabase.rpc("zella_mark_notifications_read", { p_ids: ids });
    load();
  }
  async function go(note) {
    if (note.derived) { readHere([note.key]); setOpen(false); onGo(note.page_key); return; }
    setToasts((t) => t.filter((x) => x.id !== note.id));
    if (!note.read_at) await supabase.rpc("zella_mark_notifications_read", { p_ids: [note.id] });
    setOpen(false);
    if (note.page_key) onGo(note.page_key);
    load();
  }
  const closeToast = useMemo(() => (id) => setToasts((t) => t.filter((x) => x.id !== id)), []);
  if (missing && !notes.length) return null;   // no notifications table yet: the bell still shows "Needs you now"

  return (
    <>
      <Popover open={open} modal={false} onOpenChange={(o) => { setOpen(o); if (o) load(); }}>
        <PopoverTrigger asChild>
          <Button variant="ghost" size="icon" className="zv tw:relative" aria-label={unread.length ? `Notifications, ${unread.length} unread` : "Notifications"}>
            <Icon name="notifications" size="sm" />
            {unread.length > 0 && <span aria-hidden="true" className="tw:absolute tw:top-1 tw:right-1 tw:grid tw:h-4 tw:min-w-4 tw:place-items-center tw:rounded-full tw:bg-destructive tw:px-1 tw:text-[length:var(--zella-text-xs)] tw:leading-none tw:font-semibold tw:text-destructive-foreground">{unread.length > 9 ? "9+" : unread.length}</span>}
          </Button>
        </PopoverTrigger>
        <PopoverContent align="end" collisionPadding={8} aria-label="Notifications" className="zv tw:flex tw:max-h-[min(80dvh,560px)] tw:w-96 tw:max-w-[calc(100vw-16px)] tw:flex-col tw:p-0">
          <div className="tw:flex tw:min-h-14 tw:shrink-0 tw:items-center tw:justify-between tw:border-b tw:border-border tw:px-4"><strong className="tw:font-semibold">Notifications</strong>{unread.length > 0 && <Button variant="ghost" className="tw:px-2" onClick={markAll}>Mark all as read</Button>}</div>
          {failed && <p className={NOTE_LINE} role="status">Notifications couldn't be checked just now. Zella Voice will try again shortly.</p>}
          {needsNow?.unavailable && <p className={NOTE_LINE} role="status">Some of what needs you now couldn't be checked just now. Zella Voice will try again shortly.</p>}
          {/* quiet only once every source has read and found nothing; "checking" while any is still reading */}
          {!shown.length && (!loaded || needsNow?.loading) && !failed && !needsNow?.unavailable && <p className={NOTE_LINE} role="status">Checking what needs you now…</p>}
          {!shown.length ? (loaded && !failed && !needsNow?.unavailable && !needsNow?.loading && <p className={NOTE_LINE}>{quiet}</p>) : (
            <ul className="tw:min-h-0 tw:divide-y tw:divide-border tw:overflow-y-auto">
              {shown.map((n) => {
                const style = noteStyle(n);
                const { icon, kicker } = n.derived ? { icon: n.icon, kicker: "Needs you now" } : style;
                return (
                  <li key={n.id}>
                    <button type="button" onClick={() => go(n)} className="tw:flex tw:w-full tw:gap-3 tw:px-4 tw:py-3 tw:text-left tw:outline-none tw:hover:bg-accent tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:ring-inset">
                      <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full" style={{ color: `var(--zella-${NOTE_TONE[style.tone] ?? "info"})`, background: `var(--zella-${NOTE_TONE[style.tone] ?? "info"}-bg)` }}><Icon name={icon} size="sm" /></span>
                      <span className="tw:min-w-0 tw:flex-1">
                        <span className="tw:block tw:text-xs tw:text-muted-foreground">{kicker}</span>
                        <span className={`tw:block tw:text-sm ${n.read_at ? "" : "tw:font-semibold"}`}>{n.derived ? n.title : voiceTitle(n, workspace)}</span>
                        {n.body && <span className="tw:block tw:text-xs tw:text-muted-foreground">{n.body}</span>}
                        {n.created_at && <span className="tw:block tw:text-xs tw:text-muted-foreground">{timeAgo(n.created_at)}</span>}
                      </span>
                      {!n.read_at && <span role="img" aria-label="Unread" className="tw:mt-1.5 tw:size-2 tw:shrink-0 tw:rounded-full tw:bg-primary" />}
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
          <div className="tw:shrink-0 tw:border-t tw:border-border tw:p-2"><Button variant="ghost" className="tw:w-full" onClick={() => { setOpen(false); onGo("settings/notifications/history"); }}>View all notifications</Button></div>
        </PopoverContent>
      </Popover>
      <NoteToasts toasts={toasts} workspace={workspace} onOpen={go} onClose={closeToast} />
    </>
  );
}

/* ------------------------------------------------------------------ */
/* Lead tab for the profile                                            */
/* ------------------------------------------------------------------ */

const STAGES = [["new", "New"], ["contacted", "Contacted"], ["qualified", "Qualified"], ["unqualified", "Not a fit"], ["quote_sent", "Quote sent"], ["won", "Won"], ["lost", "Lost"]];
const STAGE_LABEL = Object.fromEntries(STAGES);
const QUOTE_TONE = { issued: "warning", accepted: "success", declined: "", expired: "" };
const QUOTE_LABEL = { issued: "Open", accepted: "Accepted", declined: "Declined", expired: "Expired" };

export function LeadTab({ person, workspace, onChanged, onNotice }) {
  const tz = workspace.timezone;
  const { data, error, loading, reload } = useLoad(async () => {
    const quotes = orThrow(await supabase.from("quotes").select("*").eq("customer_id", person.id).order("issued_at", { ascending: false }).limit(20));
    const tasks = orThrow(await supabase.from("crm_tasks").select("*").eq("customer_id", person.id).eq("status", "open").order("due_at", { ascending: true, nullsFirst: false }).limit(20));
    const cbs = orThrow(await supabase.from("callbacks").select("*").eq("customer_id", person.id).order("created_at", { ascending: false }).limit(10));
    return { quotes, tasks, cbs };
  }, [person.id]);
  const { working, error: actionError, run } = useAction(onNotice, () => { reload(); onChanged?.(); });
  const [lost, setLost] = useState(false);
  const [reason, setReason] = useState("");
  const [days, setDays] = useState("");
  const [quoteTitle, setQuoteTitle] = useState("");
  const stage = person.lead_stage;
  const answers = Object.entries(person.qualification ?? {});
  const stopped = useStopped();   // the failed payment stop: the lead and its quotes can't be changed (R12b; CodeAnt on #888)

  const mayClose = mayWorkOn(workspace, person.assigned_to, { nobody: true });   // staff never close someone else's lead (D-231)
  const setStage = (s) => run(`s-${s}`, () => supabase.rpc("zella_set_lead_stage", { p_customer_id: person.id, p_stage: s }), `Marked ${STAGE_LABEL[s].toLowerCase()}.`);
  async function markLost(event) {
    event.preventDefault();
    const ok = await run("lost", () => supabase.rpc("zella_set_lead_stage", { p_customer_id: person.id, p_stage: "lost", p_reason: reason, p_reengage_days: days ? Number(days) : null }), "Marked lost. Sales reminders have stopped.");
    if (ok) { setLost(false); setReason(""); setDays(""); }
  }

  return (
    <div className="ba-stack">
      <Notice error={error || actionError} onRetry={reload} />
      <section>
        <h3 className="ba-sub">Where they are</h3>
        <div className="ba-kn-head">
          {stage ? <Pill tone={stage === "won" ? "success" : stage === "lost" ? "danger" : "warning"}>{STAGE_LABEL[stage]}</Pill> : <Pill>Not a lead</Pill>}
          {person.priority && person.priority !== "normal" && <Pill tone={PRIORITY_TONE[person.priority]}>{person.priority === "urgent" ? "Urgent" : "High priority"}</Pill>}
          {person.qualification_result && <Pill tone={person.qualification_result === "qualified" ? "success" : ""}>{person.qualification_result === "qualified" ? "Meets your criteria" : person.qualification_result === "unqualified" ? "Doesn't meet your criteria" : "Questions unanswered"}</Pill>}
          {person.contact_deadline_at && stage === "new" && <Pill tone="warning">Contact by {when(person.contact_deadline_at, tz)}</Pill>}
        </div>
        {stage === "lost" && person.lost_reason && <p className="ba-item-text">Lost: {person.lost_reason}{person.reactivate_after ? `, Zella Voice may reach out again around ${formatDay(person.reactivate_after, tz)}` : ""}</p>}
        {stopped && <p className="ba-muted">{PAYMENT_STOP_READ_ONLY}</p>}
        {!stopped && <div className="ba-form-actions wrap">
          {STAGES.filter(([k]) => k !== "lost" && k !== stage && k !== "quote_sent" && (k !== "won" || mayClose)).map(([k, l]) => (
            <button key={k} type="button" className="ba-btn sm" disabled={working === `s-${k}`} onClick={() => setStage(k)}>Mark {l.toLowerCase()}</button>
          ))}
          {stage !== "lost" && mayClose && <button type="button" className="ba-btn sm danger-outline" onClick={() => setLost(true)}>Mark lost</button>}
        </div>}
        {lost && !stopped && (
          <form className="ba-form-grid" onSubmit={markLost}>
            <Field label="Why was it lost?" full><input value={reason} onChange={(e) => setReason(e.target.value)} autoFocus /></Field>
            <Field label="Reach out again in (days)" hint="Optional. Only if they haven't opted out."><input type="number" min="1" value={days} onChange={(e) => setDays(e.target.value)} /></Field>
            <div className="full ba-form-actions"><button type="submit" className="ba-btn primary sm" disabled={working === "lost" || !reason.trim()}>Save</button><button type="button" className="ba-btn sm" onClick={() => setLost(false)}>Cancel</button></div>
          </form>
        )}
      </section>

      <section>
        <h3 className="ba-sub">Quotes</h3>
        {!stopped && <form className="ba-inline-form" onSubmit={(e) => { e.preventDefault(); if (!quoteTitle.trim()) return; run("quote", () => supabase.rpc("zella_issue_quote", { p_customer_id: person.id, p_title: quoteTitle.trim() }), "Quote recorded. Zella Voice will follow up if that's switched on.").then((ok) => ok && setQuoteTitle("")); }}>
          <input value={quoteTitle} onChange={(e) => setQuoteTitle(e.target.value)} placeholder="What was quoted? e.g. Kitchen repair" aria-label="Quote description" />
          <button type="submit" className="ba-btn sm" disabled={working === "quote"}>Record quote</button>
        </form>}
        {loading && !data ? <p className="ba-muted">Loading…</p> : !data?.quotes.length ? <p className="ba-muted">No quotes yet.</p> : (
          <ul className="ba-threads">
            {data.quotes.map((q) => (
              <li key={q.id}>
                <span className="ba-thread-icon"><Icon name="request_quote" size="sm" /></span>
                <div><strong>{q.title}</strong><small>{when(q.issued_at, tz)}, {q.follow_ups_sent} follow up{q.follow_ups_sent === 1 ? "" : "s"} sent</small></div>
                <div className="ba-thread-meta">
                  <Pill tone={QUOTE_TONE[q.status]}>{QUOTE_LABEL[q.status]}</Pill>
                  {q.status === "issued" && !stopped && (<>
                    <button type="button" className="ba-btn sm" disabled={working === q.id} onClick={() => run(q.id, () => supabase.rpc("zella_set_quote_status", { p_quote_id: q.id, p_status: "accepted" }), "Quote accepted.")}>Accepted</button>
                    <button type="button" className="ba-btn sm" disabled={working === q.id} onClick={() => run(q.id, () => supabase.rpc("zella_set_quote_status", { p_quote_id: q.id, p_status: "declined" }), "Quote declined.")}>Declined</button>
                  </>)}
                </div>
              </li>
            ))}
          </ul>
        )}
      </section>

      {answers.length > 0 && (
        <section>
          <h3 className="ba-sub">Their answers</h3>
          <dl className="ba-facts pad">{answers.map(([k, v]) => <div key={k}><dt>{k.replace(/_/g, " ")}</dt><dd>{String(v)}</dd></div>)}</dl>
        </section>
      )}

      <section>
        <h3 className="ba-sub">Open to dos</h3>
        {!data?.tasks.length && !data?.cbs.filter((c) => !CB_CLOSED.includes(c.status)).length ? <p className="ba-muted">Nothing open for them.</p> : (
          <ul className="ba-threads">
            {(data?.tasks ?? []).map((t) => <li key={t.id}><span className="ba-thread-icon"><Icon name="task_alt" size="sm" /></span><div><strong>{t.title}</strong><small>{t.due_at ? `Due ${when(t.due_at, tz)}` : "No due time"}</small></div></li>)}
            {(data?.cbs ?? []).filter((c) => !CB_CLOSED.includes(c.status)).map((c) => <li key={c.id}><span className="ba-thread-icon"><Icon name="phone_callback" size="sm" /></span><div><strong>{CB_REASON[c.reason]}</strong><small>{(CB_STATUS[c.status] ?? [c.status])[0]}, due {when(c.due_at, tz)}</small></div></li>)}
          </ul>
        )}
      </section>
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* Go-live checklist for the AI Receptionist page                      */
/* ------------------------------------------------------------------ */

export function ActivationCard({ workspace, onNotice, onReload }) {
  const canManage = ["owner", "admin", "manager"].includes(workspace.role);
  const { data, error, loading, reload } = useLoad(async () => {
    const { data: report, error: failure } = await supabase.rpc("zella_activation_report", { p_business_id: workspace.id });
    if (failure) throw failure;
    return report;
  }, [workspace.id]);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const live = Boolean(data?.live);
  if (error && /does not exist|schema cache|Could not find/i.test(error)) return null;

  async function goLive() {
    setBusy(true);
    setProblem("");
    const { data: report, error: failure } = await supabase.rpc("zella_request_activation", { p_business_id: workspace.id });
    setBusy(false);
    if (failure) return setProblem(explain(failure));
    if (report?.ready) { onNotice("You're live. Your AI receptionist is answering calls."); reload(); await onReload?.(); } else { onNotice("Not ready yet. Finish the items below first."); reload(); }
  }

  return (
    <section className="ba-panel">
      <div className="ba-panel-head"><div className="ba-panel-title"><div>
        {/* "Answering calls" only when it's live AND every check still passes (a number can be disconnected later). */}
        <h2>{live && data?.ready ? "You're live" : live ? "Live, but something needs attention" : "Before you go live"}</h2>
        <p className="ba-muted">{live && data?.ready ? "Your AI receptionist is answering calls."
          : live ? "Some items below aren't in place, so calls may not be answered. Fix them, then check again."
          : "Zella Voice goes live only when everything below is done and a test call has passed."}</p></div></div></div>
      <div className="ba-panel-body">
        <Notice error={error} onRetry={reload} />
        {problem && <p className="ba-error" role="alert">{problem}</p>}
        {loading && !data ? <p className="ba-muted">Checking…</p> : (
          <ul className="ba-checklist">
            {(data?.checks ?? []).map((c) => (
              <li key={c.key} className={c.ok ? "ok" : ""}><Icon name={c.ok ? "check_circle" : "radio_button_unchecked"} size="sm" /><span>{c.label}</span></li>
            ))}
          </ul>
        )}
        {live && !data?.ready && (
          <div className="ba-form-actions"><button type="button" className="ba-btn" onClick={reload}>Check again</button></div>
        )}
        {!live && (
          <div className="ba-form-actions">
            <button type="button" className="ba-btn primary" disabled={busy || !canManage || !data?.ready} onClick={goLive}>{busy ? "Checking…" : "Go live"}</button>
            <button type="button" className="ba-btn" onClick={reload}>Check again</button>
            {!canManage && <span className="ba-muted">Only an owner or manager can go live.</span>}
          </div>
        )}
      </div>
    </section>
  );
}
