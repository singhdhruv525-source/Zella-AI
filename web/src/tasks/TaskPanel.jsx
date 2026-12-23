// The Tasks page's panels: a task's details, adding one, and deciding a possible duplicate. The kit's side sheet on a computer; on
// a phone the app's own bottom sheet (approved 25 Nov 2026, P19).
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Notice } from "@/components/zv/Notice.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { useRoster } from "../BusinessLeads";
import { explain } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { PersonPicker } from "../BusinessWork";
import { todayInput, zonedDateTime } from "../businessTime";
import { FIELD } from "../calls/parts";
import { callerName, mayCall, whenWords } from "../calls/callWords";
import { assigneeChoices, canAssignWork, notYoursWords } from "../crm/assignee";
import { taskTitle, titleNumbers } from "../crm/taskTitle";
import { formatPhoneUs } from "../lib/format";
import { BottomSheet } from "../navigation/BottomSheet";
import { usePhoneLayout } from "../navigation/usePhoneLayout";
import { supabase } from "../supabase";
import { assigneeWord, dueSentence, formTitleProblem, kindWord, sourceWord, taskBadge } from "./tasksModel";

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

const Fact = ({ label, children }) => <div className="tw:flex tw:items-baseline tw:justify-between tw:gap-4 tw:text-sm"><dt className="tw:text-muted-foreground">{label}</dt><dd className="tw:m-0 tw:text-right">{children}</dd></div>;

// mayChange: this person may finish it (not a viewer, not during the payment stop, not someone else's when staff)
export function TaskDetails({ task, person, tz, receptionist, nameOf, role, stopped, mayChange, onDone, onOpenPerson, onClose }) {
  const badge = taskBadge(task, tz), open = task.status === "open", number = open ? mayCall(person, null) : null;
  const said = titleNumbers(task.title);
  return (
    <Panel title={taskTitle(task.title)} description={dueSentence(task, tz)} onClose={onClose}
      footer={open && mayChange && <><Button onClick={() => { onClose(); onDone(task); }}><Icon name="check" size="sm" />Mark done</Button><Button variant="outline" onClick={() => { onClose(); onDone(task, true); }}>Dismiss</Button></>}>
      <div className="tw:flex tw:flex-wrap tw:gap-2">
        <StatusBadge tone={badge.tone}>{badge.label}</StatusBadge>
        {open && task.priority === "urgent" && badge.label !== "Urgent" && <StatusBadge tone="danger">Urgent</StatusBadge>}
        {open && task.priority === "high" && badge.label !== "High priority" && <StatusBadge tone="warning">High priority</StatusBadge>}
        {task.escalated_at && <StatusBadge tone="danger">Escalated</StatusBadge>}
      </div>
      {task.body && <p className="tw:m-0 tw:text-sm tw:break-words tw:whitespace-pre-line">{task.body}</p>}
      {said.length > 0 && <p className="tw:m-0 tw:text-sm">Number: {said.map(formatPhoneUs).join(", ")}</p>}
      <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-2">
        {kindWord(task.kind) && <Fact label="Kind">{kindWord(task.kind)}</Fact>}
        <Fact label="Assigned to">{assigneeWord(task.assigned_to, nameOf)}</Fact>
        {person && <Fact label="About">{callerName(personName(person))}</Fact>}
        <Fact label="Source">{sourceWord(task.source, receptionist)}</Fact>
        <Fact label="Added">{whenWords(task.created_at, tz)}</Fact>
      </dl>
      {person && (person.do_not_call || person.do_not_contact) && <p className="tw:m-0 tw:text-sm tw:font-medium tw:text-destructive">They asked not to be {person.do_not_contact ? "contacted" : "called"}.</p>}
      <div className="tw:flex tw:flex-wrap tw:gap-2 tw:[&>*]:flex-1">
        {number && <Button asChild variant="outline"><a href={`tel:${number}`}><Icon name="phone_callback" size="sm" />Call back</a></Button>}
        {person && <Button variant="outline" onClick={() => { onClose(); onOpenPerson(person.id); }}><Icon name="person" size="sm" />Open profile</Button>}
      </div>
      {open && role === "staff" && !stopped && !mayChange && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{notYoursWords("task", task.assigned_to, nameOf[task.assigned_to])}</p>}
    </Panel>
  );
}

// about: who the task starts with (one call's caller). Owners, admins and managers give it to anyone; staff to themselves or
// nobody (D-91, D-231: the database refuses anything else).
export function NewTaskModal({ workspace, about = null, onClose, onSaved }) {
  const id = useId();
  const roster = useRoster(workspace);
  const [person, setPerson] = useState(about);
  const [form, setForm] = useState({ title: "", date: "", time: "", priority: "normal", who: "" });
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
    const { error: failure } = await supabase.rpc("zella_staff_create_task", { p_business_id: workspace.id, p_customer_id: person?.id ?? null, p_title: form.title.trim(), p_due_at: due, p_assigned_to: form.who || null, p_priority: form.priority });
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
