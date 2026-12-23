// One call (/app/calls?call=<id>, the address the emergency email uses): what it was about, its recording and transcript, who
// called, and what happens next. Each part reads on its own, so one that fails never hides the rest (UX-1).
import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { CONTENT_ROLES, ESCALATION_REASONS } from "../BusinessProfile";
import { explain, plural, transcriptLines, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { CB_CLOSED, CB_REASON, when } from "../BusinessWork";
import { makeTerm } from "../businessWorkspace";
import { formatDay, formatTime, timeAgo, todayInput, zonedDateTime } from "../businessTime";
import { NARROW_PHONE_QUERY, escalationWords } from "../callCard.js";
import { assigneeChoices } from "../crm/assignee";
import { alertEmailWords } from "../emergencyEmailState";
import { countOf, rowsOf } from "../home/useCard";
import { formatPhoneUs } from "../lib/format";
import { useMatchMedia } from "../navigation/usePhoneLayout.js";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { supabase } from "../supabase";
import { NewTaskModal } from "../tasks/TaskPanel";
import { OUTCOMES, OUTCOME_TONE, callerName, lengthWords, mayCall, recordingAllowed, resultWords, transcriptTurns, waitsForPerson, whatHappened, whenWords } from "./callWords";
import { CARD, FIELD, RecordingPlayer } from "./parts";

const MUTED = "tw:m-0 tw:text-sm tw:text-muted-foreground";
const FORM = "tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3";
const Failed = ({ children, onRetry }) => <div role="alert" className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-destructive">{children}<Button variant="outline" onClick={onRetry}>Try again</Button></div>;
const TONES = { success: "success", warning: "warning", danger: "danger", info: "info" };

// The emergency email for this call, as the outbox really has it (owner decisions, 4 Dec 2026; UX-2). Asked only for a
// call handed over as an emergency. Before sql/zella_emergency_alert_email.sql is applied the read doesn't exist and
// nothing is shown.
function EmergencyEmail({ call, tz }) {
  const isEmergency = call.escalation_reason === "emergency";
  const state = useLoad(async () => {
    if (!isEmergency) return null;
    const { data, error } = await supabase.rpc("zella_call_alert_email", { p_call_id: call.id });
    if (error?.code === "PGRST202") return null;
    if (error) throw error;
    return data;
  // asked again whenever the call's details are read again (a new call object), so an open call doesn't keep showing
  // "queued" after the emails went; useLoad drops an older answer that arrives late
  }, [call, isEmergency]);
  if (!isEmergency) return null;
  if (state.loading && !state.data) return <p className={MUTED} role="status">Checking the emergency email…</p>;
  if (state.error) return <Failed onRetry={state.reload}>Couldn't check the emergency email. {state.error}</Failed>;
  const words = alertEmailWords(state.data, state.data?.last_sent_at ? `${formatDay(state.data.last_sent_at, tz)}, ${formatTime(state.data.last_sent_at, tz)}` : null);
  if (!words) return null;
  return <div aria-live="polite" className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm"><span className="tw:font-medium">Emergency email</span><StatusBadge tone={TONES[words.tone] ?? "neutral"}>{words.label}</StatusBadge><span className="tw:basis-full tw:text-muted-foreground">{words.text}</span></div>;
}

function TranscriptCard({ call, role, receptionist }) {
  const turns = transcriptTurns(transcriptLines(call.transcript));
  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>Transcript</CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {!turns.length && <p className={MUTED}>{CONTENT_ROLES.includes(role) ? "No transcript was saved for this call." : "Transcripts and recordings are shown to owners, admins and managers (and to staff if the owner allows it)."}</p>}
        {turns.map((t, i) => (
          <div key={i} className={`tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:p-3 ${t.side === "caller" ? "tw:ms-auto tw:bg-primary tw:text-primary-foreground" : "tw:self-start tw:bg-secondary"}`}>
            {t.side && <p className="tw:m-0 tw:text-xs tw:font-semibold">{t.side === "caller" ? (call.direction === "outbound" ? "Customer" : "Caller") : `${receptionist} (AI)`}</p>}
            <p className="tw:m-0 tw:text-sm tw:break-words">{t.text}</p>
          </div>
        ))}
      </CardContent>
    </Card>
  );
}

function OutcomeCard({ call, roster, busy, run }) {
  const [outcome, setOutcome] = useState(call.outcome ?? "");
  const [note, setNote] = useState(call.outcome_note ?? "");
  const save = (event) => {
    event.preventDefault();
    run("outcome", () => supabase.rpc("zella_call_update", { p_call_id: call.id, p_outcome: outcome, p_note: note.trim() || null }), "Outcome saved.");
  };
  const assign = (value) => run("assign", () => supabase.rpc("zella_call_update", value ? { p_call_id: call.id, p_assign_to: value } : { p_call_id: call.id, p_unassign: true }), "Assignment saved.");
  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>Outcome and owner</CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        <div className={FIELD}>
          <Label htmlFor="call-owner">Assigned to</Label>
          <NativeSelect id="call-owner" className="tw:h-[var(--zella-tap-min)]" value={call.assigned_to ?? ""} disabled={Boolean(busy)} onChange={(e) => assign(e.target.value)}>
            <NativeSelectOption value="">Unassigned</NativeSelectOption>
            {assigneeChoices(roster.list, call.assigned_to).map((m) => <NativeSelectOption key={m.value} value={m.value}>{m.label}</NativeSelectOption>)}
          </NativeSelect>
        </div>
        <form className="tw:flex tw:flex-col tw:gap-4" onSubmit={save}>
          <div className={FIELD}>
            <Label htmlFor="call-outcome">What happened?</Label>
            <NativeSelect id="call-outcome" className="tw:h-[var(--zella-tap-min)]" value={outcome} onChange={(e) => setOutcome(e.target.value)}>
              <NativeSelectOption value="">Not set</NativeSelectOption>
              {Object.entries(OUTCOMES).map(([k, l]) => <NativeSelectOption key={k} value={k}>{l}</NativeSelectOption>)}
            </NativeSelect>
          </div>
          <div className={FIELD}><Label htmlFor="call-note">Note</Label><Input id="call-note" value={note} onChange={(e) => setNote(e.target.value)} placeholder="Optional" /></div>
          <Button type="submit" variant="outline" disabled={Boolean(busy) || !outcome}>{busy === "outcome" ? "Saving…" : "Save outcome"}</Button>
        </form>
      </CardContent>
    </Card>
  );
}

function FollowUpCard({ call, tz, canWrite, number, busy, run, tick }) {
  const [cb, setCb] = useState(null);
  const { data, error, reload } = useLoad(async () => {
    const [callbacks, follows] = await Promise.all([
      rowsOf(supabase.from("callbacks").select("id, reason, due_at, status").eq("business_id", call.business_id).eq("call_id", call.id).order("due_at")),
      rowsOf(supabase.from("followup_tasks").select("id, due_at, status").eq("business_id", call.business_id).eq("call_id", call.id).order("due_at")),
    ]);
    return [...callbacks.map((c) => ({ id: c.id, label: CB_REASON[c.reason] ?? "Callback", due: c.due_at, done: CB_CLOSED.includes(c.status) })),
      ...follows.map((f) => ({ id: f.id, label: "Follow up", due: f.due_at, done: !["pending", "in_progress", "unknown"].includes(f.status) }))];
  }, [call.id, tick]);
  const schedule = (event) => {
    event.preventDefault();
    run("cb", () => supabase.rpc("zella_call_schedule_callback", { p_call_id: call.id, p_preferred_at: zonedDateTime(cb.date, cb.time, tz).toISOString(), p_summary: null, p_priority: "normal" }), "Callback scheduled.", () => setCb(null));
  };
  const missed = call.status === "missed" && !call.metadata?.followed_up_at;
  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>Follow up</CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {error ? <Failed onRetry={reload}>The follow ups didn't load.</Failed> : !data ? <p className={MUTED} role="status">Loading…</p> : !data.length ? <p className={MUTED}>No follow up is linked to this call.</p> : (
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
            {data.map((f) => <li key={f.id} className="tw:flex tw:items-start tw:gap-2 tw:text-sm"><Icon name="phone_callback" size="sm" className="tw:text-muted-foreground" /><span>{f.label}<span className="tw:block tw:text-muted-foreground">{f.done ? "Done" : `Due ${when(f.due, tz)}`}</span></span></li>)}
          </ul>
        )}
        {canWrite && cb && (
          <form className={FORM} onSubmit={schedule}>
            <div className={FIELD}><Label htmlFor="call-cb-day">Day</Label><Input id="call-cb-day" type="date" min={todayInput(tz)} value={cb.date} onChange={(e) => setCb({ ...cb, date: e.target.value })} required autoFocus /></div>
            <div className={FIELD}><Label htmlFor="call-cb-time">Time</Label><Input id="call-cb-time" type="time" value={cb.time} onChange={(e) => setCb({ ...cb, time: e.target.value })} required /></div>
            <div className="tw:flex tw:flex-wrap tw:gap-2"><Button type="submit" disabled={Boolean(busy)}>{busy === "cb" ? "Saving…" : "Schedule"}</Button><Button variant="outline" onClick={() => setCb(null)}>Cancel</Button></div>
          </form>
        )}
        {canWrite && !cb && number && <Button variant="outline" onClick={() => setCb({ date: todayInput(tz), time: "10:00" })}>Schedule callback</Button>}
        {canWrite && missed && <Button variant="outline" disabled={Boolean(busy)} onClick={() => run("followed", () => supabase.rpc("zella_call_mark_followed_up", { p_call_id: call.id }), "Missed call marked as followed up.")}>{busy === "followed" ? "Saving…" : "Mark followed up"}</Button>}
      </CardContent>
    </Card>
  );
}

function CallerCard({ call, person, about, workspace, canWrite, busy, run, onNotice, onOpenPerson }) {
  const [lead, setLead] = useState(null);
  const term = makeTerm(workspace), tz = workspace.timezone;
  const phone = person?.phone ?? call.from_number;
  const createLead = (event) => {
    event.preventDefault();
    run("lead", () => supabase.rpc("zella_call_create_lead", { p_call_id: call.id, p_first_name: lead.first.trim() || null, p_last_name: lead.last.trim() || null }), null, (res) => {
      setLead(null);
      onNotice(res?.result === "needs_review" ? "This number may already be in your list. A task was added to check." : res?.result === "matched" ? "Linked to the person already on file." : "Lead created.");
    });
  };
  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>{call.direction === "outbound" ? "Customer" : "Caller"}</CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        {about.error ? <Failed onRetry={about.reload}>The caller's details didn't load.</Failed> : about.loading && !about.data ? <p className={MUTED} role="status">Loading…</p> : (
          <>
            <p className="tw:m-0 tw:font-medium">{callerName(personName(person))}</p>
            <p className={MUTED}>{phone ? formatPhoneUs(phone) : "Number hidden"}</p>
            {person ? <p className={MUTED}>{term("customer")} since {new Intl.DateTimeFormat("en-US", { month: "long", year: "numeric", timeZone: tz }).format(new Date(person.created_at))}{about.data.visits > 0 && `, ${plural(about.data.visits, "visit")}`}</p>
              : <p className={MUTED}>Not in your list yet</p>}
            {person && (person.do_not_call || person.do_not_contact) && <p className="tw:m-0 tw:font-medium tw:text-destructive">They asked not to be {person.do_not_contact ? "contacted" : "called"}.</p>}
            {person && <Button variant="outline" className="tw:mt-2" onClick={() => onOpenPerson(person.id)}>Open {term("customer").toLowerCase()}</Button>}
            {!person && call.from_number && canWrite && !lead && <Button variant="outline" className="tw:mt-2" onClick={() => setLead({ first: "", last: "" })}>Create lead</Button>}
          </>
        )}
        {lead && canWrite && (
          <form className={FORM} onSubmit={createLead}>
            <div className={FIELD}><Label htmlFor="call-lead-first">First name</Label><Input id="call-lead-first" value={lead.first} onChange={(e) => setLead({ ...lead, first: e.target.value })} autoFocus /></div>
            <div className={FIELD}><Label htmlFor="call-lead-last">Last name</Label><Input id="call-lead-last" value={lead.last} onChange={(e) => setLead({ ...lead, last: e.target.value })} /></div>
            <p className={MUTED}>Uses {formatPhoneUs(call.from_number)}. If they're already in your list, the call links to them instead.</p>
            <div className="tw:flex tw:flex-wrap tw:gap-2"><Button type="submit" disabled={Boolean(busy)}>{busy === "lead" ? "Saving…" : "Create lead"}</Button><Button variant="outline" onClick={() => setLead(null)}>Cancel</Button></div>
          </form>
        )}
      </CardContent>
    </Card>
  );
}

function HandedCard({ call, busy, run, canWrite }) {
  const [reason, setReason] = useState(ESCALATION_REASONS[0]);
  if (waitsForPerson(call) || (!call.needs_human && !canWrite)) return null;   // waiting: said at the top of the page
  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>Handed to a person</CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        {call.needs_human ? <p className={MUTED}>{escalationWords(call.escalation_reason).emergency ? "Emergency reported." : escalationWords(call.escalation_reason).text} Handled {timeAgo(call.escalation_resolved_at)}.</p> : (
          <>
            <div className={FIELD}>
              <Label htmlFor="call-why">Reason</Label>
              <NativeSelect id="call-why" className="tw:h-[var(--zella-tap-min)]" value={reason} onChange={(e) => setReason(e.target.value)} disabled={Boolean(busy)}>{ESCALATION_REASONS.map((r) => <NativeSelectOption key={r}>{r}</NativeSelectOption>)}</NativeSelect>
            </div>
            <Button variant="outline" disabled={Boolean(busy)} onClick={() => run("flag", () => supabase.rpc("zella_call_set_escalation", { p_call_id: call.id, p_flag: true, p_reason: reason }), "Flagged for a person.")}><Icon name="support_agent" size="sm" />Needs a person</Button>
          </>
        )}
      </CardContent>
    </Card>
  );
}

export function CallView({ id, workspace, refreshKey, receptionist, roster, onBack, onChanged, onNotice, onOpenPerson, onBook }) {
  const tz = workspace.timezone;
  const stopped = useStopped();   // the failed payment stop: the database refuses these changes (R12b)
  const canWrite = workspace.role !== "viewer" && !stopped;
  const [busy, setBusy] = useState("");
  const [failed, setFailed] = useState("");
  const [task, setTask] = useState(false);
  const [tick, setTick] = useState(0);
  const title = useRef(null);
  const narrow = useMatchMedia(NARROW_PHONE_QUERY), wide = useMatchMedia("(min-width: 1024px)");
  const { data: call, error, loading, reload } = useLoad(async () => {
    const res = await supabase.from("calls_view").select("*").eq("business_id", workspace.id).eq("id", id).maybeSingle();
    if (res.error) throw res.error;
    return res.data;
  }, [workspace.id, id, refreshKey]);
  const customer = call?.customer_id ?? null;
  const asked = useLoad(async () => {
    if (!customer) return { of: null, person: null, visits: 0 };
    const [rows, visits] = await Promise.all([
      rowsOf(supabase.from("customers").select("id, first_name, last_name, company_name, phone, email, created_at, do_not_contact, do_not_call").eq("business_id", workspace.id).eq("id", customer)),
      // how often they came is extra: without it the rest still shows
      countOf(supabase.from("appointments").select("id", { count: "exact", head: true }).eq("business_id", workspace.id).eq("customer_id", customer).eq("status", "completed")).catch(() => 0),
    ]);
    return { of: customer, person: rows[0] ?? null, visits };
  }, [workspace.id, customer, refreshKey]);
  // only the answer about this caller: a failed read keeps the one before, which said "nobody" while the call was loading
  const about = { ...asked, data: asked.data?.of === customer ? asked.data : null };
  useEffect(() => { title.current?.focus({ preventScroll: true }); }, [id]);

  async function run(key, work, message, after) {
    setBusy(key);
    setFailed("");
    const { data, error: failure } = await work();
    setBusy("");
    if (failure) { setFailed(explain(failure)); return; }
    if (message) onNotice(message);
    after?.(data);
    reload(); setTick((n) => n + 1); onChanged();
  }

  const person = about.data?.person ?? null;
  // until the caller's own wishes are known (or if they can't be read), no call is offered to someone on file
  const number = call && (!customer || about.data) ? mayCall(person, call) : null;
  const pin = Boolean(narrow && number);
  const result = call ? resultWords(call, receptionist) : null;
  const waiting = call && waitsForPerson(call), why = waiting ? escalationWords(call.escalation_reason) : null;
  const callBack = (props) => <Button asChild {...props}><a href={`tel:${number}`}><Icon name="call" size="sm" />Call back</a></Button>;
  const common = call && { call, tz, canWrite, busy, run };
  const said = call && (
    <div key="said" className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4 tw:lg:col-span-2">
      {recordingAllowed(call) && (
        <Card className={CARD}>
          <CardHeader><CardTitle>Recording</CardTitle><CardDescription>Only share recordings where callers were told the call is recorded.</CardDescription></CardHeader>
          <CardContent><RecordingPlayer key={call.id} src={call.recording_url} length={call.duration_seconds} /></CardContent>
        </Card>
      )}
      {call.recording_url && !recordingAllowed(call) && <Notice icon="mic_off" title="The recording is hidden">The caller didn't agree to be recorded.</Notice>}
      <TranscriptCard call={call} role={workspace.role} receptionist={receptionist} />
    </div>
  );
  const facts = call && (
    <div key="facts" className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
      <Card className={CARD}>
        <CardHeader><CardTitle>{call.ai_handled ? `${receptionist}'s summary` : "Summary"}</CardTitle></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
          <p className={call.summary ? "tw:m-0" : MUTED}>{whatHappened(call)}</p>
          <StatusBadge className="tw:self-start" tone={call.outcome ? OUTCOME_TONE[call.outcome] ?? "neutral" : result.tone}>{call.outcome ? OUTCOMES[call.outcome] ?? "Other" : result.label}</StatusBadge>
          {call.outcome_note && <p className={MUTED}>{call.outcome_note}</p>}
        </CardContent>
      </Card>
      <CallerCard {...common} person={person} about={about} workspace={workspace} onNotice={onNotice} onOpenPerson={onOpenPerson} />
      {canWrite && <OutcomeCard key={call.id} {...common} roster={roster} />}
      {!canWrite && call.assigned_to && <Card className={CARD}><CardHeader><CardTitle>Assigned to</CardTitle></CardHeader><CardContent className="tw:text-sm">{roster.nameOf[call.assigned_to] ?? "Team member"}</CardContent></Card>}
      <FollowUpCard {...common} number={number} tick={`${tick}|${refreshKey}`} />
      <HandedCard {...common} />
    </div>
  );

  return (
    <div className="zv tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <div className="tw:flex tw:min-w-0 tw:items-center tw:gap-3">
          <Button variant="outline" size="icon" aria-label="Back to calls" onClick={onBack}><Icon name="arrow_back" size="sm" /></Button>
          <div className="tw:min-w-0">
            <h1 ref={title} tabIndex={-1} className="tw:m-0 tw:text-2xl tw:font-semibold tw:outline-none!">{call ? `Call with ${customer && !about.data ? "…" : callerName(personName(person)).replace(/^Unknown/, "an unknown")}` : "Call"}</h1>
            {call && <p className={MUTED}>{[whenWords(call.created_at, tz), call.duration_seconds > 0 && lengthWords(call.duration_seconds), call.direction === "outbound" && "Outgoing call", waiting ? null : result.label].filter(Boolean).join(" · ")}</p>}
          </div>
        </div>
        {call && (
          <div className="tw:flex tw:flex-wrap tw:gap-2 tw:max-sm:w-full tw:max-sm:[&>*]:flex-1">
            {number && !pin && callBack({ variant: "outline" })}
            {canWrite && <Button variant="outline" onClick={() => setTask(true)}><Icon name="add_task" size="sm" />Create task</Button>}
            {onBook && <Button onClick={() => onBook(person)}><Icon name="event" size="sm" />Book</Button>}
          </div>
        )}
      </div>

      {error && call && <Notice tone="warning" icon="history" role="alert" title="Showing the last details we loaded" action={<Button variant="outline" onClick={reload}>Try again</Button>}>{error}</Notice>}
      {failed && <Notice tone="warning" icon="error" role="alert" title="That wasn't saved">{failed}</Notice>}
      {!call && (loading ? <StateView state="loading" rows={4} /> : error ? <StateView state="error" title="The call didn't load" detail={error} onRetry={reload} />
        : <StateView state="empty" title="This call isn't here" detail="It isn't in this business, or you can't see it." />)}
      {call && (
        <>
          {waiting && (
            <Notice tone="warning" icon={why.emergency ? "emergency" : "support_agent"} role="alert" title={why.title}
              action={canWrite && <Button variant="outline" disabled={Boolean(busy)} onClick={() => run("handled", () => supabase.rpc("zella_call_set_escalation", { p_call_id: call.id, p_flag: false, p_reason: null }), "Marked as handled.")}>{busy === "handled" ? "Saving…" : "Mark handled"}</Button>}>{why.text}</Notice>
          )}
          <EmergencyEmail call={call} tz={tz} />
          {stopped && workspace.role !== "viewer" && <p className={MUTED}>{PAYMENT_STOP_READ_ONLY}</p>}
          <div className="tw:grid tw:gap-6 tw:lg:grid-cols-3">{wide ? [said, facts] : [facts, said]}</div>
        </>
      )}
      {/* under 640 wide Call back is the one primary button, within thumb reach above the phone's bar (D-82) */}
      {pin && <div className="tw:sticky tw:bottom-[calc(var(--pn-bar-h)+var(--pn-safe)+var(--pn-strip-h)+8px)] tw:z-10">{callBack({ className: "tw:h-[var(--zella-tap-primary)] tw:w-full tw:shadow-[var(--zella-shadow-md)]" })}</div>}
      {task && <NewTaskModal workspace={workspace} about={person} onClose={() => setTask(false)} onSaved={(m) => { setTask(false); onNotice(m); onChanged(); }} />}
    </div>
  );
}
