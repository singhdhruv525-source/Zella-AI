// The open call (?call=<id>, the address the emergency email uses), or a callback no call belongs to (?callback=<id>): what to do about it,
// who it is, what happened step by step, what was said, their earlier calls, and who has it. Each part reads on its own, so one that fails
// never hides the rest (UX-1).
import { useEffect, useRef, useState } from "react";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { CallbackDetail } from "../BusinessCallbacks";
import { CONTENT_ROLES, ESCALATION_REASONS } from "../BusinessProfile";
import { explain, plural, transcriptLines, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { CB_CLOSED, CB_REASON, CB_STATUS } from "../BusinessWork";
import { makeTerm } from "../businessWorkspace";
import { formatDay, formatTime, todayInput, zonedDateTime } from "../businessTime";
import { NARROW_PHONE_QUERY, escalationWords } from "../callCard.js";
import { assigneeChoices, mayWorkOn } from "../crm/assignee";
import { ContactLink, useMayContact } from "../crm/ContactLink";
import { alertEmailWords } from "../emergencyEmailState";
import { countOf, rowsOf } from "../home/useCard";
import { formatPhoneUs } from "../lib/format";
import { useMatchMedia } from "../navigation/usePhoneLayout.js";
import { PAYMENT_STOP_READ_ONLY, paymentStopStatus } from "../paymentStop";
import { useStopped } from "../paymentStopContext";
import { supabase } from "../supabase";
import { NewTaskModal } from "../tasks/TaskPanel";
import { CallInsight } from "./CallSuggestions";
import { missingFunction } from "./callsHub";
import { OUTCOMES, callSteps, callerName, lengthWords, mayCall, otherNumber, recordingAllowed, resultWords, spamWhy, transcriptTurns, waitsForPerson, whatHappened, whenWords } from "./callWords";
import { BOX, FIELD, Heard, MUTED, PersonAvatar, SMALL, Steps } from "./parts";
import { TO_CHECK } from "./SpamList";
import { dueWords } from "./todo";

const FORM = `tw:flex tw:flex-col tw:gap-3 tw:p-4 ${BOX}`;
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

const COLUMNS = "id, status, direction, answered, ai_handled, needs_human, escalation_resolved_at, created_at, summary, metadata, duration_seconds, outcome";
const MOST = 3;
function EarlierCalls({ businessId, call, customer, number, tz, receptionist, refreshKey, hrefOf, onOpen }) {
  const [all, setAll] = useState(false);
  const { data, error, reload } = useLoad(async () => {
    if (!customer && !number) return { rows: [], total: 0 };
    const q = supabase.from("calls_view").select(COLUMNS, { count: "exact" }).eq("business_id", businessId);
    const mine = customer ? q.eq("customer_id", customer) : q.eq("from_number", number);
    const { data: rows, count, error: failure } = await (call ? mine.neq("id", call.id).lt("created_at", call.created_at) : mine).order("created_at", { ascending: false }).order("id").limit(all ? 50 : MOST);
    if (failure) throw failure;
    return { rows, total: count ?? rows.length };
  }, [businessId, call?.id, customer, number, all, refreshKey]);
  return (
    <section aria-label="Earlier calls" className={BOX}>
      <h3 className="tw:m-0 tw:border-b tw:border-border tw:px-4 tw:py-3 tw:text-sm tw:font-semibold">Earlier calls</h3>
      {error && <div className="tw:p-4"><Failed onRetry={reload}>The earlier calls didn't load.</Failed></div>}
      {!data ? !error && <p className={`${MUTED} tw:p-4`} role="status">Loading…</p> : !data.rows.length ? <p className={`${MUTED} tw:p-4`}>None before this one.</p> : (
        <ul className="tw:m-0 tw:list-none tw:p-1">
          {data.rows.map((c) => (
            <li key={c.id}><a href={hrefOf({ call: c.id })} onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button > 0) return; e.preventDefault(); onOpen({ call: c.id }); }}
              className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-3 tw:rounded-[var(--zella-radius-md)] tw:px-3 tw:py-1.5 tw:text-sm tw:text-foreground tw:no-underline tw:outline-none tw:hover:bg-secondary/60 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">
              <span className="tw:min-w-0 tw:flex-1 tw:basis-48 tw:truncate">{whatHappened(c)}</span><span className={SMALL}>{whenWords(c.created_at, tz)}, {resultWords(c, receptionist).label}</span></a></li>
          ))}
        </ul>
      )}
      {data && !all && data.total > MOST && <Button variant="ghost" className="tw:w-full" onClick={() => setAll(true)}>See all {data.total.toLocaleString("en-US")}</Button>}
      {data && all && data.total > data.rows.length && <p className={`${MUTED} tw:px-4 tw:pb-3`}>The latest {data.rows.length} of {data.total.toLocaleString("en-US")}.</p>}
    </section>
  );
}

// Assigned to and how it ended, saved together
function Footer({ call, roster, busy, run }) {
  const saved = { who: call.assigned_to ?? "", outcome: call.outcome ?? "", note: call.outcome_note ?? "" };
  const [form, setForm] = useState(saved);
  // another person's change, or this one once saved, shows; a refresh that changes nothing keeps what is being typed
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { setForm(saved); }, [saved.who, saved.outcome, saved.note]);
  const moved = form.who !== saved.who, ended = form.outcome !== saved.outcome || form.note.trim() !== saved.note;
  const save = (event) => {
    event.preventDefault();
    run("save", () => supabase.rpc("zella_call_update", { p_call_id: call.id, ...(moved ? (form.who ? { p_assign_to: form.who } : { p_unassign: true }) : {}), ...(ended ? (form.outcome ? { p_outcome: form.outcome, p_note: form.note.trim() || null } : { p_clear_outcome: true }) : {}) }), "Saved.");
  };
  const LINE = "tw:flex tw:min-w-0 tw:flex-col tw:gap-1 tw:xl:flex-row tw:xl:items-center tw:xl:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full";
  return (
    <form onSubmit={save} className="tw:grid tw:shrink-0 tw:grid-cols-2 tw:items-end tw:gap-2 tw:border-t tw:border-border tw:p-3 tw:sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto]">
      <span className={LINE}><label htmlFor="call-owner" className={`tw:shrink-0 ${SMALL}`}>Assigned to</label>
        <NativeSelect id="call-owner" className="tw:h-[var(--zella-tap-min)]" value={form.who} disabled={Boolean(busy)} onChange={(e) => setForm({ ...form, who: e.target.value })}>
          <NativeSelectOption value="">Unassigned</NativeSelectOption>
          {assigneeChoices(roster.list, call.assigned_to).map((m) => <NativeSelectOption key={m.value} value={m.value}>{m.label}</NativeSelectOption>)}
        </NativeSelect></span>
      <span className={LINE}><label htmlFor="call-outcome" className={`tw:shrink-0 ${SMALL}`}>How it ended</label>
        <NativeSelect id="call-outcome" className="tw:h-[var(--zella-tap-min)]" value={form.outcome} disabled={Boolean(busy)} onChange={(e) => setForm({ ...form, outcome: e.target.value, note: e.target.value ? form.note : "" })}>
          <NativeSelectOption value="">Not set</NativeSelectOption>
          {Object.entries(OUTCOMES).map(([k, l]) => <NativeSelectOption key={k} value={k}>{l}</NativeSelectOption>)}
        </NativeSelect></span>
      {form.outcome && <span className={`tw:col-span-full tw:row-start-2 ${LINE}`}><label htmlFor="call-note" className={`tw:shrink-0 ${SMALL}`}>Note</label><Input id="call-note" value={form.note} disabled={Boolean(busy)} onChange={(e) => setForm({ ...form, note: e.target.value })} placeholder="Optional" /></span>}
      <Button type="submit" variant="outline" className="tw:max-sm:col-span-2" disabled={Boolean(busy) || !(moved || ended)}>{busy === "save" ? "Saving…" : "Save"}</Button>
    </form>
  );
}

export function CallView({ target, wide, auto, workspace, refreshKey, receptionist, roster, stop, spamHere, canSpam, canMark, hrefOf, onBack, onOpen, onChanged, onNotice, onOpenPerson, onBook }) {
  const { call: id = null, callback: cbId = null } = target, tz = workspace.timezone, businessId = workspace.id;
  const stopped = useStopped();   // the failed payment stop: the database refuses these changes (R12b)
  const canWrite = workspace.role !== "viewer" && !stopped;
  const [busy, setBusy] = useState("");
  const [failed, setFailed] = useState("");
  const [task, setTask] = useState(false);
  const [detail, setDetail] = useState(null);   // { cb, finishing }: a callback's own pop up
  const [form, setForm] = useState(null);       // "callback" | "person" | "lead", with what is typed
  const [asking, setAsking] = useState(false);
  const [tick, setTick] = useState(0);
  const title = useRef(null);
  const narrow = useMatchMedia(NARROW_PHONE_QUERY);
  const main = useLoad(async () => {
    if (id) {
      const { data, error } = await supabase.from("calls_view").select("*").eq("business_id", businessId).eq("id", id).maybeSingle();
      if (error) throw error;
      return { call: data, cb: null };
    }
    const { data, error } = await supabase.from("callbacks").select("*").eq("business_id", businessId).eq("id", cbId).maybeSingle();
    if (error) throw error;
    return { call: null, cb: data };
  }, [businessId, id, cbId, refreshKey]);
  const call = main.data?.call ?? null, own = main.data?.cb ?? null, item = call ?? own;
  const customer = item?.customer_id ?? null, theirs = call ? otherNumber(call) : own?.contact_number ?? null;
  const asked = useLoad(async () => {
    if (!customer) return { of: null, person: null, visits: 0 };
    const [rows, visits] = await Promise.all([
      rowsOf(supabase.from("customers").select("id, first_name, last_name, company_name, phone, email, created_at, do_not_contact, do_not_call").eq("business_id", businessId).eq("id", customer)),
      // how often they came is extra: without it the rest still shows
      countOf(supabase.from("appointments").select("id", { count: "exact", head: true }).eq("business_id", businessId).eq("customer_id", customer).eq("status", "completed")).catch(() => 0),
    ]);
    return { of: customer, person: rows[0] ?? null, visits };
  }, [businessId, customer, refreshKey]);
  // only the answer about this caller: a failed read keeps the one before, which said "nobody" while the call was loading
  const about = { ...asked, data: asked.data?.of === customer ? asked.data : null };
  // the work on it: this call's callbacks and follow ups, the person's other open callbacks, the tries, and the messages taken
  const work = useLoad(async () => {
    if (!item) return null;
    const cbs = () => supabase.from("callbacks").select("*").eq("business_id", businessId);
    const [mine, other, follows, messages] = await Promise.all([
      own ? [own] : rowsOf(cbs().eq("call_id", call.id).order("due_at")),
      customer ? rowsOf(cbs().eq("customer_id", customer).not("status", "in", `(${CB_CLOSED.join(",")})`).order("due_at")) : [],
      call ? rowsOf(supabase.from("followup_tasks").select("id, due_at, status").eq("business_id", businessId).eq("call_id", call.id).order("due_at")) : [],
      call ? rowsOf(supabase.from("call_messages").select("id, kind, message, created_at").eq("business_id", businessId).eq("call_id", call.id).order("created_at")) : [],
    ]);
    const callbacks = [...mine, ...other.filter((c) => !mine.some((m) => m.id === c.id))];
    const attempts = callbacks.length ? await rowsOf(supabase.from("callback_attempts").select("id, callback_id, outcome, attempted_at, attempt_no, initiated_by").in("callback_id", callbacks.map((c) => c.id)).order("attempted_at")) : [];
    return { of: item.id, callbacks, attempts, follows, messages };
  }, [businessId, item?.id, customer, tick, refreshKey]);
  const done = work.data?.of === item?.id ? work.data : null;
  const incident = useLoad(async () => {
    if (!canSpam || !call || call.direction !== "inbound") return null;
    const [event] = await rowsOf(supabase.from("spam_incident_events").select("incident_id").eq("business_id", businessId).eq("source_table", "calls").eq("source_id", call.id).in("kind", ["detected", "occurrence"]).limit(1));
    const [found] = event ? await rowsOf(supabase.from("spam_incidents").select("id, status, reasons").eq("business_id", businessId).eq("id", event.incident_id)) : [];
    return { of: call.id, ...(found ?? {}) };
  }, [canSpam, call?.id, tick, refreshKey]);
  const spam = incident.data?.of === call?.id ? incident.data : null;

  // the call someone opened gets the keyboard; one that is only the first of the list doesn't take it
  const loaded = Boolean(item);
  useEffect(() => { if (!auto && loaded) title.current?.focus({ preventScroll: true }); }, [id, cbId, auto, loaded]);

  const refresh = () => { main.reload(); setTick((n) => n + 1); onChanged(); };
  async function run(key, send, message, after) {
    setBusy(key);
    setFailed("");
    const { data, error: failure } = await send();
    setBusy("");
    if (failure) { setFailed(explain(failure)); return; }
    if (message) onNotice(message);
    after?.(data);
    refresh();
  }

  const term = makeTerm(workspace), person = about.data?.person ?? null, name = callerName(personName(person));
  // until the caller's own wishes are known (or if they can't be read), no call is offered to someone on file
  // and in Spam not before the review says what the call is
  const whose = call ?? { direction: "inbound", from_number: theirs }, wanted = item && !(spamHere && !spam) && (!customer || about.data) ? person?.phone ?? otherNumber(whose) : null;
  const reach = { id: wanted ? person?.id : undefined, number: wanted && wanted !== person?.phone ? wanted : undefined, never: person?.do_not_contact };
  const number = useMayContact("call", reach) === "yes" ? mayCall(person, whose) : null;   // null: Call is greyed out and says why
  const waiting = Boolean(call) && waitsForPerson(call), why = waiting ? escalationWords(call.escalation_reason) : null;
  const open = (done?.callbacks ?? []).filter((c) => !CB_CLOSED.includes(c.status)), next = open.find((c) => c.call_id === id || c.id === cbId) ?? open[0] ?? null;
  const mayNext = next && canWrite && mayWorkOn(workspace, next.assigned_to);
  const missed = call?.status === "missed" && !call.metadata?.followed_up_at;
  const toCheck = Boolean(spam?.id && TO_CHECK.includes(spam.status)), isSpam = call?.outcome === "spam" || spam?.status === "confirmed_spam";
  const deciding = canSpam && canWrite && (isSpam || (spamHere && toCheck));
  const result = call ? (isSpam ? { label: "Spam", tone: "neutral" } : spamHere && toCheck ? { label: "Needs review", tone: "warning" } : resultWords(call, receptionist)) : own ? (([l, t]) => ({ label: l, tone: t || "neutral" }))(paymentStopStatus(own, stop) ?? CB_STATUS[own.status] ?? ["Callback", ""]) : null;

  // Without sql/zella_call_mark_spam.sql the review queue's own decision still works for a call that is in it; it doesn't cancel a callback.
  const mark = (yes) => run("spam", async () => {
    const res = await supabase.rpc("zella_call_mark_spam", { p_call_id: call.id, p_spam: yes });
    return missingFunction(res.error) && spam?.id ? supabase.rpc("zella_spam_review", { p_incident_id: spam.id, p_status: yes ? "confirmed_spam" : "false_positive", p_note: null, p_block: false }) : res;
  }, null, (res) => { onNotice(yes ? (res?.callbacks_canceled > 0 ? "Marked as spam. Its callback is canceled." : "Marked as spam.") : "Marked as not spam. Nothing was sent, and nobody is called by it."); });
  const handled = () => run("handled", () => supabase.rpc("zella_call_set_escalation", { p_call_id: call.id, p_flag: false, p_reason: null }), "Marked as handled.");
  const calling = () => { if (mayNext && next.status !== "in_progress") supabase.rpc("zella_update_callback", { p_callback_id: next.id, p_status: "in_progress" }).then(refresh); };   // a try is counted once

  const todo = waiting || next || missed;
  const callNow = (props) => <Button asChild {...props}><ContactLink channel="call" to={wanted} {...reach} onClick={calling}><Icon name="call" size="sm" />{todo ? "Call now" : "Call back"}</ContactLink></Button>;
  const pin = Boolean(narrow && wanted && !deciding);
  const quick = !item || !canWrite ? [] : deciding ? [!isSpam && ["spam", "block", "Mark as spam", () => mark(true)]] : [
    waiting ? ["handled", "check", "Mark handled", handled] : mayNext ? ["cb", "check", "Mark handled", () => setDetail({ cb: next, finishing: true })]
      : missed ? ["followed", "check", "I called them", () => run("followed", () => supabase.rpc("zella_call_mark_followed_up", { p_call_id: call.id }), "Missed call marked as followed up.")] : null,
    mayNext ? ["later", "schedule", "Call later", () => setDetail({ cb: next })] : todo && !next && call && number ? ["later", "schedule", "Call later", () => setForm({ kind: "callback", date: todayInput(tz), time: "10:00" })] : null,
    !todo && ["task", "add_task", "Create task", () => setTask(true)],
    !todo && onBook && ["book", "event", `Book ${/^[aeiou]/i.test(term("appointment")) ? "an" : "a"} ${term("appointment").toLowerCase()}`, () => onBook(person)],
  ];
  const buttons = quick.filter(Boolean), has = (key) => buttons.some(([k]) => k === key);
  const more = !item ? [] : [
    canWrite && !has("task") && ["add_task", "Create task", () => setTask(true)],
    onBook && !has("book") && ["event", `Book ${/^[aeiou]/i.test(term("appointment")) ? "an" : "a"} ${term("appointment").toLowerCase()}`, () => onBook(person)],
    canWrite && call && number && !has("later") && !deciding && ["schedule", "Schedule callback", () => setForm({ kind: "callback", date: todayInput(tz), time: "10:00" })],
    canWrite && call && !waiting && !isSpam && ["support_agent", "Needs a person", () => setForm({ kind: "person", reason: ESCALATION_REASONS[0] })],
    canWrite && missed && !has("followed") && ["check", "Mark followed up", () => run("followed", () => supabase.rpc("zella_call_mark_followed_up", { p_call_id: call.id }), "Missed call marked as followed up.")],
    canWrite && canSpam && canMark && call?.direction === "inbound" && !deciding && ["gpp_maybe", "Mark as spam", () => setAsking(true)],
    person && ["person", `Open ${term("customer").toLowerCase()}`, () => onOpenPerson(person.id)],
  ].filter(Boolean);

  const story = call ? (isSpam || (spamHere && toCheck) ? `${spamWhy(spam)}. ${call.summary?.trim() ?? ""}` : whatHappened(call)) : own ? own.summary?.trim() || (CB_REASON[own.reason] ?? "Call back") : "";
  const sub = call ? [call.direction === "outbound" ? "Outgoing" : "Incoming", whenWords(call.created_at, tz).replace(/^(Today|Yesterday)/, (d) => d.toLowerCase()), call.duration_seconds > 0 && lengthWords(call.duration_seconds)].filter(Boolean).join(", ") : own ? `Added ${whenWords(own.created_at, tz)}` : "";
  const steps = item && done ? callSteps({ call, messages: done.messages, callbacks: done.callbacks, attempts: done.attempts, receptionist, when: (v) => whenWords(v, tz), showMessage: workspace.role !== "viewer" }) : [];
  const turns = call ? transcriptTurns(transcriptLines(call.transcript)) : [];
  const Title = wide ? "h2" : "h1";
  const lines = [...(done?.callbacks ?? []).map((c) => ({ id: c.id, cb: c })), ...(done?.follows ?? []).map((f) => ({ id: f.id, follow: f, done: !["pending", "in_progress", "unknown"].includes(f.status) }))];

  return (
    <section aria-label="Open call" aria-busy={main.loading} className="zv tw:flex tw:min-h-0 tw:min-w-0 tw:flex-1 tw:flex-col">
      <div className="tw:sticky tw:top-16 tw:z-[5] tw:flex tw:min-h-14 tw:shrink-0 tw:items-center tw:gap-1 tw:rounded-t-[var(--zella-radius-lg)] tw:border-b tw:border-border tw:bg-card tw:px-2 tw:lg:static tw:lg:rounded-none">
        {!wide && <Button variant="ghost" size="icon" aria-label="Back to the list" onClick={onBack}><Icon name="arrow_back" size="sm" /></Button>}
        {buttons.map(([key, icon, label, act]) => <Button key={key} variant="ghost" className="tw:px-3" disabled={Boolean(busy)} onClick={act}><Icon name={icon} size="sm" /><span className="tw:max-sm:sr-only">{busy === key ? "Saving…" : label}</span></Button>)}
        <span className="tw:ms-auto" />
        {item && (deciding ? <Button disabled={Boolean(busy)} onClick={() => mark(false)}><Icon name="undo" size="sm" />{busy === "spam" ? "Saving…" : "Not spam"}</Button> : wanted && !pin && callNow())}
        {more.length > 0 && (
          <DropdownMenu modal={false}>
            <DropdownMenuTrigger asChild><Button variant="ghost" size="icon" aria-label="More for this call"><Icon name="more_vert" size="sm" /></Button></DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="zv tw:w-60">{more.map(([icon, label, act]) => <DropdownMenuItem key={label} disabled={Boolean(busy)} onSelect={act} className="tw:min-h-[var(--zella-tap-min)] tw:gap-2"><Icon name={icon} size="sm" />{label}</DropdownMenuItem>)}</DropdownMenuContent>
          </DropdownMenu>
        )}
      </div>

      <div className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-4 tw:p-4 tw:lg:overflow-y-auto">
        {main.error && item && <Notice tone="warning" icon="history" role="alert" title="Showing the last details we loaded" action={<Button variant="outline" onClick={main.reload}>Try again</Button>}>{main.error}</Notice>}
        {failed && <Notice tone="warning" icon="error" role="alert" title="Changes not saved">{failed}</Notice>}
        {!item && (main.loading ? <StateView state="loading" rows={4} /> : main.error ? <StateView state="error" title="The call didn't load" detail={main.error} onRetry={main.reload} />
          : <StateView state="empty" title={id ? "This call isn't here" : "This callback isn't here"} detail="It isn't in this business, or you can't see it." />)}
        {item && (
          <>
            <div className="tw:flex tw:flex-wrap tw:items-start tw:gap-3">
              <PersonAvatar name={name} />
              <div className="tw:min-w-0 tw:flex-1 tw:basis-52">
                <Title ref={title} tabIndex={-1} className="tw:m-0 tw:text-base tw:font-semibold tw:outline-none!">{customer && !about.data && !about.error ? "Loading…" : name}</Title>
                <p className={MUTED}>{[theirs || person?.phone ? formatPhoneUs(person?.phone ?? theirs) : "Number hidden",
                  person ? `${term("customer").toLowerCase()} since ${new Intl.DateTimeFormat("en-US", { month: "long", year: "numeric", timeZone: tz }).format(new Date(person.created_at))}` : about.data && "not in your list yet",
                  about.data?.visits > 0 && plural(about.data.visits, "visit")].filter(Boolean).join(", ")}</p>
                {person && (person.do_not_call || person.do_not_contact) && <p className="tw:m-0 tw:text-sm tw:font-medium tw:text-destructive">They asked not to be {person.do_not_contact ? "contacted" : "called"}.</p>}
                {about.error && <Failed onRetry={about.reload}>The caller's details didn't load.</Failed>}
                {call?.direction === "inbound" && about.data && !person && call.from_number && canWrite && !isSpam && !deciding && form?.kind !== "lead" && <Button variant="outline" className="tw:mt-2" onClick={() => setForm({ kind: "lead", first: "", last: "" })}><Icon name="person_add" size="sm" />Create lead</Button>}
              </div>
              <div className="tw:max-xl:w-full tw:xl:text-right"><StatusBadge tone={result.tone}>{result.label}</StatusBadge><p className={`tw:m-0 tw:mt-1 ${SMALL}`}>{sub}</p></div>
            </div>

            {why?.emergency && <Notice tone="warning" icon="emergency" role="alert" title={why.title}>{why.text}</Notice>}
            {call && <EmergencyEmail call={call} tz={tz} />}
            {stopped && workspace.role !== "viewer" && <p className={MUTED}>{PAYMENT_STOP_READ_ONLY}</p>}
            <div className="tw:flex tw:flex-col tw:gap-1 tw:text-sm">
              <p className={story ? "tw:m-0" : MUTED}>{story}</p>
              {waiting && !why.emergency && <p className={MUTED}>{why.text}</p>}
              {call?.outcome_note && call.outcome !== "booked" && <p className={MUTED}>{call.outcome_note}</p>}
              {incident.error && <Failed onRetry={incident.reload}>Couldn't check whether this call is marked as spam.</Failed>}
            </div>

            {form?.kind === "lead" && (
              <form className={FORM} onSubmit={(e) => { e.preventDefault(); run("lead", () => supabase.rpc("zella_call_create_lead", { p_call_id: call.id, p_first_name: form.first.trim() || null, p_last_name: form.last.trim() || null }), null, (res) => { setForm(null);
                onNotice(res?.result === "needs_review" ? "This number may already be in your list. A task was added to check." : res?.result === "matched" ? "Linked to the person already on file." : "Lead created."); }); }}>
                <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
                  <div className={FIELD}><Label htmlFor="call-lead-first">First name</Label><Input id="call-lead-first" value={form.first} onChange={(e) => setForm({ ...form, first: e.target.value })} autoFocus /></div>
                  <div className={FIELD}><Label htmlFor="call-lead-last">Last name</Label><Input id="call-lead-last" value={form.last} onChange={(e) => setForm({ ...form, last: e.target.value })} /></div>
                </div>
                <p className={MUTED}>Uses {formatPhoneUs(call.from_number)}. If they're already in your list, the call links to them instead.</p>
                <div className="tw:flex tw:flex-wrap tw:gap-2"><Button type="submit" disabled={Boolean(busy)}>{busy === "lead" ? "Saving…" : "Create lead"}</Button><Button variant="outline" onClick={() => setForm(null)}>Cancel</Button></div>
              </form>
            )}
            {form?.kind === "callback" && canWrite && (
              <form className={FORM} onSubmit={(e) => { e.preventDefault(); run("cb", () => supabase.rpc("zella_call_schedule_callback", { p_call_id: call.id, p_preferred_at: zonedDateTime(form.date, form.time, tz).toISOString(), p_summary: null, p_priority: "normal" }), "Callback scheduled.", () => setForm(null)); }}>
                <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
                  <div className={FIELD}><Label htmlFor="call-cb-day">Day to call</Label><Input id="call-cb-day" type="date" min={todayInput(tz)} value={form.date} onChange={(e) => setForm({ ...form, date: e.target.value })} required autoFocus /></div>
                  <div className={FIELD}><Label htmlFor="call-cb-time">Time</Label><Input id="call-cb-time" type="time" value={form.time} onChange={(e) => setForm({ ...form, time: e.target.value })} required /></div>
                </div>
                <div className="tw:flex tw:flex-wrap tw:gap-2"><Button type="submit" disabled={Boolean(busy)}>{busy === "cb" ? "Saving…" : "Schedule callback"}</Button><Button variant="outline" onClick={() => setForm(null)}>Cancel</Button></div>
              </form>
            )}
            {form?.kind === "person" && canWrite && (
              <form className={FORM} onSubmit={(e) => { e.preventDefault(); run("flag", () => supabase.rpc("zella_call_set_escalation", { p_call_id: call.id, p_flag: true, p_reason: form.reason }), "Flagged for a person.", () => setForm(null)); }}>
                <div className={FIELD}><Label htmlFor="call-why">Reason for handoff</Label>
                  <NativeSelect id="call-why" className="tw:h-[var(--zella-tap-min)]" value={form.reason} onChange={(e) => setForm({ ...form, reason: e.target.value })} autoFocus>{ESCALATION_REASONS.map((r) => <NativeSelectOption key={r}>{r}</NativeSelectOption>)}</NativeSelect></div>
                <div className="tw:flex tw:flex-wrap tw:gap-2"><Button type="submit" disabled={Boolean(busy)}>{busy === "flag" ? "Saving…" : "Needs a person"}</Button><Button variant="outline" onClick={() => setForm(null)}>Cancel</Button></div>
              </form>
            )}

            {work.error ? <Failed onRetry={work.reload}>The timeline didn't load.</Failed> : !done ? <p className={MUTED} role="status">Loading timeline…</p> : null}
            {steps.length > 0 && <Steps steps={steps} />}
            {call && <CallInsight call={call} workspace={workspace} refreshKey={refreshKey} onNotice={onNotice} />}
            {call?.recording_url && !recordingAllowed(call) && <Notice icon="mic_off" title="The recording is hidden">The caller didn't agree to be recorded.</Notice>}
            {call && (turns.length > 0 || recordingAllowed(call) || call.status !== "missed") && (
              <Heard key={call.id} src={recordingAllowed(call) ? call.recording_url : null} length={call.duration_seconds} turns={turns} names={{ ai: `${receptionist} (AI)`, caller: call.direction === "outbound" ? "Customer" : "Caller" }}
                note={recordingAllowed(call) ? "Only share recordings where callers were told the call is recorded." : null}
                noRecording={!call.recording_url && (CONTENT_ROLES.includes(workspace.role) || turns.length > 0) ? "No recording is saved for this call." : null}
                empty={CONTENT_ROLES.includes(workspace.role) ? "No transcript was saved for this call." : "Transcripts and recordings are shown to owners, admins and managers (and to staff if the owner allows it)."} />
            )}
            {lines.length > 0 && (
              <section aria-label="Callbacks and follow ups" className={BOX}>
                <h3 className="tw:m-0 tw:border-b tw:border-border tw:px-4 tw:py-3 tw:text-sm tw:font-semibold">Follow up</h3>
                <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">
                  {lines.map(({ id: key, cb, follow, done: over }) => {
                    const closed = cb && CB_CLOSED.includes(cb.status), [label, tone] = cb ? paymentStopStatus(cb, stop) ?? CB_STATUS[cb.status] ?? ["Callback", ""] : [over ? "Done" : "Planned", over ? "success" : ""];
                    const due = cb ? cb.due_at : follow.due_at;
                    return (
                      <li key={key} className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-3 tw:gap-y-1 tw:px-4 tw:py-2 tw:text-sm">
                        <span className="tw:min-w-0 tw:flex-1 tw:basis-52"><span className="tw:block">{cb ? CB_REASON[cb.reason] ?? "Call back" : "Follow up"}{cb && cb.priority !== "normal" ? `, ${cb.priority === "urgent" ? "urgent" : "high priority"}` : ""}</span>
                          <span className={SMALL}>{[closed || over ? (cb?.completed_at && `Closed ${whenWords(cb.completed_at, tz)}`) || "Closed" : due && `Due ${dueWords(due, tz)}`, cb && !closed && `${cb.attempts} of ${cb.max_attempts} tries used`, cb?.assigned_to && `with ${roster.nameOf[cb.assigned_to] ?? "a team member"}`].filter(Boolean).join(", ")}</span></span>
                        <StatusBadge tone={tone || "neutral"}>{label}</StatusBadge>
                        {cb && <Button variant="outline" onClick={() => setDetail({ cb })}>{!closed && canWrite && mayWorkOn(workspace, cb.assigned_to) ? "Update" : "Details"}</Button>}
                      </li>
                    );
                  })}
                </ul>
              </section>
            )}
            <EarlierCalls businessId={businessId} call={call} customer={customer} number={theirs} tz={tz} receptionist={receptionist} refreshKey={refreshKey} hrefOf={hrefOf} onOpen={onOpen} />
            {!canWrite && call?.assigned_to && <p className={MUTED}>{roster.nameOf[call.assigned_to] ?? "A team member"} has this call.</p>}
          </>
        )}
      </div>
      {call && canWrite && !(spamHere && toCheck) && <Footer key={call.id} call={call} roster={roster} busy={busy} run={run} />}
      {/* under 640 wide the call button is within thumb reach above the phone's bar (D-82) */}
      {pin && <div className="tw:sticky tw:bottom-[calc(var(--pn-bar-h)+var(--pn-safe)+var(--pn-strip-h)+8px)] tw:z-10 tw:p-3 tw:pt-0">{callNow({ className: "tw:h-[var(--zella-tap-primary)] tw:w-full tw:shadow-[var(--zella-shadow-md)]" })}</div>}
      {task && <NewTaskModal workspace={workspace} about={person} call={call.id} onClose={() => setTask(false)} onSaved={(m) => { setTask(false); onNotice(m); refresh(); }} />}
      {detail && (
        <CallbackDetail key={detail.cb.id + (detail.finishing ? "f" : "")} cb={detail.cb} startFinishing={detail.finishing} person={person} last={(done?.attempts ?? []).filter((a) => a.callback_id === detail.cb.id).at(-1)} stop={stop} roster={roster} workspace={workspace}
          onClose={() => setDetail(null)} onChanged={refresh} onNotice={onNotice} onOpenPerson={onOpenPerson} />
      )}
      <AlertDialog open={asking} onOpenChange={setAsking}>
        <AlertDialogContent className="zv">
          <AlertDialogHeader><AlertDialogTitle>Mark this call as spam?</AlertDialogTitle><AlertDialogDescription>It goes to Spam, and its open callback is canceled, so Zella Voice doesn't call them back. The number isn't blocked. You can undo this from Spam.</AlertDialogDescription></AlertDialogHeader>
          <AlertDialogFooter><AlertDialogCancel>Keep the call</AlertDialogCancel><AlertDialogAction onClick={() => mark(true)}>Mark as spam</AlertDialogAction></AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </section>
  );
}
