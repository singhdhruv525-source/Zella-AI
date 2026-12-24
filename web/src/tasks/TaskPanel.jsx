// The Tasks page's panels: a task's details, adding one, and deciding a possible duplicate. The kit's side sheet on a computer; on
// a phone the app's own bottom sheet (approved 25 Nov 2026, P19).
import { useId, useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { useRoster } from "../BusinessLeads";
import { explain } from "../BusinessShared";
import { initials, personName } from "../BusinessUI";
import { PersonPicker } from "../BusinessWork";
import { todayInput, zonedDateTime } from "../businessTime";
import { FIELD } from "../calls/parts";
import { callerName, whenWords } from "../calls/callWords";
import { assigneeChoices, canAssignWork, notYoursWords } from "../crm/assignee";
import { taskTitle, titleNumbers } from "../crm/taskTitle";
import { formatPhoneUs } from "../lib/format";
import { BottomSheet } from "../navigation/BottomSheet";
import { usePhoneLayout } from "../navigation/usePhoneLayout";
import { supabase } from "../supabase";
import { Step } from "./TaskBoard";
import { TINT } from "./taskLook";
import { assigneeWord, dayChoices, dueSentence, formTitleProblem, kindWord, laterToday, notYet, startToday, storyOf, taskBadge } from "./tasksModel";

export function Panel({ title, description, onClose, busy = false, footer, children }) {
  const phone = usePhoneLayout();
  const [opener] = useState(() => document.activeElement);   // the sheet has no trigger of its own, so it gives the focus back itself
  if (phone) return <BottomSheet title={title} description={description} onClose={onClose} busy={busy} size="fit" footer={footer && <div className="zv tw:flex tw:w-full tw:flex-wrap tw:gap-2 tw:[&>*]:flex-1">{footer}</div>}><div className="zv tw:flex tw:flex-col tw:gap-4">{children}</div></BottomSheet>;
  return (
    <Sheet open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <SheetContent className="zv tw:gap-0 tw:sm:max-w-md" onCloseAutoFocus={(e) => { e.preventDefault(); if (opener?.isConnected) opener.focus({ preventScroll: true }); }} {...(description ? {} : { "aria-describedby": undefined })}>
        <SheetHeader className="tw:pe-14"><SheetTitle className="tw:text-lg">{title}</SheetTitle>{description && <SheetDescription>{description}</SheetDescription>}</SheetHeader>
        <div className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-4 tw:overflow-y-auto tw:px-4 tw:pb-4">{children}</div>
        {footer && <SheetFooter className="tw:flex-row tw:flex-wrap tw:border-t tw:border-border tw:[&>*]:flex-1">{footer}</SheetFooter>}
      </SheetContent>
    </Sheet>
  );
}

const SMALL = "tw:text-xs tw:text-muted-foreground";

// A day and a time for a task: the quick choices, or any day
export function DayForm({ tz, onPick, busy }) {
  const id = useId();
  const [date, setDate] = useState(""), [time, setTime] = useState("09:00");
  const at = (day, hour) => zonedDateTime(day, hour, tz).toISOString(), today = laterToday(tz);
  return (
    <form className="tw:flex tw:flex-col tw:gap-3" onSubmit={(e) => { e.preventDefault(); if (date) onPick(at(date, time || "09:00")); }}>
      <div className="tw:flex tw:flex-wrap tw:gap-2">
        {today && <Button type="button" variant="outline" disabled={busy} onClick={() => onPick(today)}>Later today</Button>}
        {dayChoices(tz).map(([label, day]) => <Button key={label} type="button" variant="outline" disabled={busy} onClick={() => onPick(at(day, "09:00"))}>{label}</Button>)}
      </div>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3">
        <div className={FIELD}><Label htmlFor={`${id}d`}>Another day</Label><Input id={`${id}d`} type="date" min={todayInput(tz)} value={date} onChange={(e) => setDate(e.target.value)} /></div>
        <div className={FIELD}><Label htmlFor={`${id}t`}>Time</Label><Input id={`${id}t`} type="time" value={time} disabled={!date} onChange={(e) => setTime(e.target.value)} /></div>
      </div>
      <Button type="submit" className="tw:self-start" disabled={busy || !date}>Set the day</Button>
    </form>
  );
}
// A card dropped on Later: which day?
export const DayPanel = ({ task, tz, onPick, onClose }) => <Panel title="Which day?" description={taskTitle(task.title)} onClose={onClose}><DayForm tz={tz} onPick={(day) => { onClose(); onPick(day); }} /></Panel>;

// One open task, over the board. mayChange: this person may change it (not a viewer, not during the payment stop, not someone else's when
// staff). onChange(task, changes), onNote(task, text) and onReopen(task) answer true once it is saved.
export function TaskDetails({ task, person, personFailed, story, step, tz, receptionist, roster, workspace, stopped, mayChange, mayReopen, onDone, onChange, onNote, onReopen, onGo, onConversation, onCall, onOpenPerson, onClose }) {
  const badge = taskBadge(task, tz), open = task.status === "open", title = taskTitle(task.title), said = titleNumbers(task.title), name = person ? callerName(personName(person)) : null;
  const [part, setPart] = useState(""), [note, setNote] = useState(""), [busy, setBusy] = useState(false);
  const [leaving, setLeaving] = useState(false);   // a note not saved yet asks once before it is lost
  const gives = canAssignWork(workspace.role);   // staff never give work, nor take it (D-91): they see who has it
  const people = [{ value: "", label: "Nobody yet" }, ...assigneeChoices(roster.list, task.assigned_to)];
  const run = async (work) => { setBusy(true); const saved = await work(); setBusy(false); return saved; };
  const change = async (changes) => { if (await run(() => onChange(task, changes))) setPart(""); };
  const close = () => { if (note.trim() && !leaving) setLeaving(true); else onClose(); };
  const items = storyOf(task, story.data, { receptionist, person: name, nameOf: roster.nameOf });
  const Part = ({ id, icon, children }) => <Button variant="outline" className="tw:justify-start" aria-expanded={part === id} disabled={busy} onClick={() => setPart(part === id ? "" : id)}><Icon name={icon} size="sm" />{children}</Button>;
  return (
    <Panel title={title} description={[dueSentence(task, tz), task.assigned_to ? `${assigneeWord(task.assigned_to, roster.nameOf)} has it` : open && "Nobody has it yet"].filter(Boolean).join(". ")} onClose={close} busy={busy}
      footer={open && mayChange && <form className="tw:flex tw:w-full tw:flex-col tw:gap-2" onSubmit={async (e) => { e.preventDefault(); if (note.trim() && await run(() => onNote(task, note.trim()))) { setNote(""); setLeaving(false); } }}>
        {leaving && <p role="alert" className="tw:m-0 tw:text-sm">Your note isn't saved. Add it, or close again to leave it.</p>}
        <span className="tw:flex tw:items-end tw:gap-2"><Textarea rows={1} aria-label="Add a note" placeholder="Add a note for your team" maxLength={1000} value={note} onChange={(e) => setNote(e.target.value)} className="tw:min-h-[var(--zella-tap-min)] tw:flex-1" /><Button type="submit" variant="outline" disabled={busy || !note.trim()}>Add</Button></span>
      </form>}>
      <div className="tw:flex tw:flex-wrap tw:gap-2">
        <StatusBadge tone={badge.tone}>{badge.label}</StatusBadge>
        {open && task.priority === "urgent" && badge.label !== "Urgent" && <StatusBadge tone="danger">Urgent</StatusBadge>}
        {open && task.priority === "high" && badge.label !== "High priority" && <StatusBadge tone="warning">High priority</StatusBadge>}
        {task.escalated_at && <StatusBadge tone="danger">Escalated</StatusBadge>}
        {kindWord(task.kind) && <StatusBadge tone="neutral">{kindWord(task.kind)}</StatusBadge>}
      </div>
      {open && (step || mayChange) && <div className="tw:flex tw:flex-wrap tw:gap-2">
        {step && <Step step={step} onGo={(s) => { onClose(); onGo(s); }} />}
        {mayChange && <Button variant={step ? "outline" : "default"} disabled={busy} onClick={() => { onClose(); onDone(task); }}><Icon name="check" size="sm" />Done</Button>}
        {mayChange && <Button variant="ghost" disabled={busy} onClick={() => { onClose(); onDone(task, true); }}>Not needed</Button>}
      </div>}
      {!open && mayReopen && <Button variant="outline" className="tw:self-start" disabled={busy} onClick={async () => { if (await run(() => onReopen(task))) onClose(); }}><Icon name="undo" size="sm" />Open it again</Button>}
      {task.body && <p className="tw:m-0 tw:text-sm tw:break-words tw:whitespace-pre-line">{task.body}</p>}
      {said.length > 0 && <p className="tw:m-0 tw:text-sm">Number: {said.map(formatPhoneUs).join(", ")}</p>}
      {person && <button type="button" onClick={() => { onClose(); onOpenPerson(person.id); }} className="tw:flex tw:min-h-14 tw:w-full tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-transparent tw:p-3 tw:text-left tw:text-foreground tw:outline-none tw:hover:bg-secondary/60 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring"><Avatar className="tw:size-10" aria-hidden="true"><AvatarFallback>{initials(name)}</AvatarFallback></Avatar><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:text-sm tw:font-semibold">{name}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{person.phone ? formatPhoneUs(person.phone) : person.email || "Open their profile"}</span></span><Icon name="chevron_right" size="sm" /></button>}
      {personFailed && <p role="alert" className="tw:m-0 tw:text-sm">Who this is about didn't load. Close it and try again.</p>}
      {person && (person.do_not_call || person.do_not_contact) && <p className="tw:m-0 tw:text-sm tw:font-medium tw:text-destructive">They asked not to be {person.do_not_contact ? "contacted" : "called"}.</p>}
      {open && mayChange && <div className="tw:grid tw:grid-cols-2 tw:gap-2">{Part({ id: "day", icon: "event", children: "Change the day" })}{gives && Part({ id: "who", icon: "person_add", children: "Give to someone" })}</div>}
      {part === "day" && <DayForm tz={tz} busy={busy} onPick={(day) => change({ due_at: day })} />}
      {part === "who" && gives && <div role="group" aria-label="Give it to" className="tw:flex tw:flex-wrap tw:gap-2">{people.map((p) => <Button key={p.value} variant={(task.assigned_to ?? "") === p.value ? "default" : "outline"} aria-pressed={(task.assigned_to ?? "") === p.value} disabled={busy} onClick={() => change({ assigned_to: p.value || null })}>{p.label}</Button>)}</div>}
      <section aria-label="The story so far" aria-busy={story.loading}>
        <h3 className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">The story so far</h3>
        <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">
          {items.map((x, n) => (
            <li key={`${x.icon}${x.at}${n}`} className="tw:flex tw:gap-3">
              <span aria-hidden="true" className="tw:flex tw:flex-col tw:items-center"><span className={`tw:grid tw:size-9 tw:place-items-center tw:rounded-full ${TINT[x.tint]}`}><Icon name={x.icon} size="sm" /></span>{n < items.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</span>
              <div className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-wrap tw:items-start tw:justify-between tw:gap-x-2 tw:pb-5"><p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:basis-40 tw:text-sm tw:break-words">{x.text}<span className={`tw:block ${SMALL}`}>{whenWords(x.at, tz)}</span></p>
                {x.conversation && onConversation && <Button variant="link" className="tw:px-0" onClick={() => { onClose(); onConversation(x.conversation); }}>Open message</Button>}{x.call && onCall && <Button variant="link" className="tw:px-0" onClick={() => { onClose(); onCall(x.call); }}>Open call</Button>}</div>
            </li>
          ))}
        </ol>
        {story.error && <Notice tone="warning" icon="history" role="alert" action={<Button variant="outline" onClick={story.reload}>Try again</Button>}>The rest of the story didn't load.</Notice>}
      </section>
      {open && workspace.role === "staff" && !stopped && !mayChange && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{notYoursWords("task", task.assigned_to, roster.nameOf[task.assigned_to])}</p>}
    </Panel>
  );
}

// about: who the task starts with (one call's caller). Owners, admins and managers give it to anyone; staff to themselves or
// nobody (D-91, D-231: the database refuses anything else).
// day: "today" starts it on today (the board's own +). conversation, call: what it came from, so the task opens it again.
export function NewTaskModal({ workspace, about = null, day = "", conversation = null, call = null, onClose, onSaved }) {
  const id = useId();
  const roster = useRoster(workspace);
  const [person, setPerson] = useState(about);
  const [form, setForm] = useState({ title: "", date: "", time: "", priority: "normal", who: "", ...(day === "today" ? startToday(workspace.timezone) : {}) });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  const people = canAssignWork(workspace.role) ? assigneeChoices(roster.list, null) : [{ value: workspace.user_id, label: "Me" }];
  async function save(event) {
    event.preventDefault();
    const problem = formTitleProblem(form.title);
    if (problem) return setError(problem);
    setBusy(true);
    setError("");
    const due = form.date ? zonedDateTime(form.date, form.time || "09:00", workspace.timezone).toISOString() : null;
    let failure = { code: "PGRST202" };
    if (conversation || call) ({ error: failure } = await supabase.rpc("zella_task_add", { p_business_id: workspace.id, p_input: { title: form.title.trim(), due_at: due, assigned_to: form.who || null, priority: form.priority, customer_id: person?.id ?? null, conversation_id: conversation, call_id: call } }));
    // no link to keep, or the database doesn't have the board's functions yet
    if (notYet(failure)) ({ error: failure } = await supabase.rpc("zella_staff_create_task", { p_business_id: workspace.id, p_customer_id: person?.id ?? null, p_title: form.title.trim(), p_due_at: due, p_assigned_to: form.who || null, p_priority: form.priority }));
    setBusy(false);
    if (failure) return setError(explain(failure));
    onSaved("Task added.");
  }
  return (
    <Panel title="Add a task" description="Something your team needs to do." onClose={onClose} busy={busy}
      footer={<><Button type="submit" form={id} disabled={busy}>{busy ? "Saving…" : "Add task"}</Button><Button variant="outline" onClick={onClose} disabled={busy}>Cancel</Button></>}>
      <form id={id} className="tw:flex tw:flex-col tw:gap-4" onSubmit={save} noValidate>
        {error && <Notice tone="warning" icon="error" role="alert">{error}</Notice>}
        <div className={FIELD}><Label htmlFor={`${id}t`}>What needs doing?</Label><Input id={`${id}t`} value={form.title} onChange={set("title")} maxLength={200} autoFocus /></div>
        <div className="tw:grid tw:grid-cols-2 tw:gap-3">
          <div className={FIELD}><Label htmlFor={`${id}d`}>Due day</Label><Input id={`${id}d`} type="date" min={todayInput(workspace.timezone)} value={form.date} onChange={set("date")} /></div>
          <div className={FIELD}><Label htmlFor={`${id}h`}>Time</Label><Input id={`${id}h`} type="time" value={form.time} disabled={!form.date} onChange={set("time")} /></div>
        </div>
        <div className={FIELD}><Label htmlFor={`${id}p`}>Priority</Label>
          <NativeSelect id={`${id}p`} className="tw:h-[var(--zella-tap-min)]" value={form.priority} onChange={set("priority")}><NativeSelectOption value="normal">Normal</NativeSelectOption><NativeSelectOption value="high">High</NativeSelectOption><NativeSelectOption value="urgent">Urgent</NativeSelectOption></NativeSelect></div>
        <div className={FIELD}><Label htmlFor={`${id}w`}>Assigned to</Label>
          <NativeSelect id={`${id}w`} className="tw:h-[var(--zella-tap-min)]" value={form.who} onChange={set("who")}><NativeSelectOption value="">Nobody yet</NativeSelectOption>{people.map((p) => <NativeSelectOption key={p.value} value={p.value}>{p.label}</NativeSelectOption>)}</NativeSelect></div>
        <div className="tw:[&_:is(input,button)]:min-h-[var(--zella-tap-min)]!"><PersonPicker businessId={workspace.id} label="About (optional)" value={person} onChange={setPerson} /></div>
      </form>
    </Panel>
  );
}

function Side({ label, name, phone, email }) {
  return (
    <div className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3 tw:text-sm">
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{label}</p><p className="tw:m-0 tw:font-medium">{callerName(name)}</p>
      <p className="tw:m-0 tw:text-muted-foreground">{phone ? formatPhoneUs(phone) : "No phone"}</p><p className="tw:m-0 tw:break-words tw:text-muted-foreground">{email || "No email"}</p>
    </div>
  );
}
export const incomingName = (d) => [d.incoming?.first_name, d.incoming?.last_name].filter(Boolean).join(" ") || null;
export function DuplicateDetails({ review, existing, mayChange, onClose, onSaved }) {
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");
  const inc = review.incoming ?? {};
  async function decide(action, message) {
    setBusy(action);
    setError("");
    const { error: failure } = await supabase.rpc("zella_resolve_duplicate", { p_review_id: review.id, p_action: action });
    setBusy("");
    if (failure) return setError(explain(failure));
    onSaved(message);
  }
  const button = (action, label, message, variant) => <Button variant={variant} disabled={Boolean(busy)} onClick={() => decide(action, message)}>{busy === action ? "Saving…" : label}</Button>;
  return (
    <Panel title="Possible duplicate" description="Are these the same person? Nothing changes until you decide." onClose={onClose} busy={Boolean(busy)}
      footer={mayChange && <>{review.customer_id && button("merge", "Same person: merge", "Added to the existing record.")}{button("keep_separate", "Different person", "Kept as two people.", "outline")}{button("dismiss", "Dismiss", "Dismissed.", "outline")}</>}>
      {error && <Notice tone="warning" icon="error" role="alert" title="That wasn't saved">{error}</Notice>}
      <Side label="Already in your list" name={personName(existing)} phone={existing?.phone} email={existing?.email} />
      <Side label="New inquiry" name={incomingName(review)} phone={inc.phone} email={inc.email} />
    </Panel>
  );
}
