// The day board (owner approved 24 Dec 2026, D-370), from the UI Kit's Kanban, To do and Project pages: the one task to do next with the
// button that does it, how the day is going, and the open tasks as columns by day. A card dragged to another column changes its day;
// the same is in the open task, for the keyboard and a phone.
import { useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { plural } from "../BusinessShared";
import { initials, personName } from "../BusinessUI";
import { callerName } from "../calls/callWords";
import { ContactLink } from "../crm/ContactLink";
import { hideNumbers, taskTitle } from "../crm/taskTitle";
import { DOT, TINT } from "./taskLook";
import { COLUMNS, assigneeWord, cameFrom, cardWhen, columnOf, dayWords, taskBadge, taskIcon } from "./tasksModel";

const SMALL = "tw:text-xs tw:text-muted-foreground";
const MOST = 20;   // cards of a column before "Show more"

export const Tile = ({ icon, tint }) => <span aria-hidden="true" className={`tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] ${TINT[tint]}`}><Icon name={icon} size="sm" /></span>;
export const Tick = ({ title, onDone }) => <button type="button" role="checkbox" aria-checked="false" aria-label={`Mark "${title}" done`} onClick={onDone} className="tw:group/tick tw:-m-2 tw:grid tw:size-[var(--zella-tap-min)] tw:shrink-0 tw:cursor-pointer tw:place-items-center tw:rounded-full tw:bg-transparent tw:p-0 tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring"><span className="tw:grid tw:size-5 tw:place-items-center tw:rounded-full tw:border-2 tw:border-muted-foreground tw:text-transparent tw:group-hover/tick:border-[var(--zella-success)] tw:group-hover/tick:text-[var(--zella-success)]"><Icon name="check" size="sm" /></span></button>;

// what does the task: a call from this device, the open conversation, or a new message
export function Step({ step, onGo, ...props }) {
  const body = <><Icon name={step.icon} size="sm" />{step.label}</>;
  return step.call ? <Button asChild {...props}><ContactLink channel="call" id={step.person} to={step.call}>{body}</ContactLink></Button> : <Button {...props} onClick={() => onGo(step)}>{body}</Button>;
}

function Ring({ done, of }) {
  const r = 40, c = 2 * Math.PI * r;
  return (
    <span role="img" aria-label={`${done} of ${of} done today`} className="tw:relative tw:grid tw:size-22 tw:shrink-0 tw:place-items-center">
      <svg viewBox="0 0 96 96" className="tw:absolute tw:inset-0 tw:-rotate-90" aria-hidden="true"><circle cx="48" cy="48" r={r} fill="none" strokeWidth="9" className="tw:stroke-secondary" />{done > 0 && <circle cx="48" cy="48" r={r} fill="none" strokeWidth="9" strokeLinecap="round" strokeDasharray={`${(done / of) * c} ${c}`} className="tw:stroke-[var(--zella-live)]" />}</svg>
      <span className="tw:text-center tw:leading-tight"><span className="tw:block tw:text-xl tw:font-bold tw:tabular-nums">{done}</span><span className={SMALL}>of {of}</span></span>
    </span>
  );
}

// story: what the call or text said, read for this one task (zella_task_story); about: "client since ..." words
export function NextUp({ task, person, about, story, step, tz, canChange, busy, onGo, onDone, onLater, onSkip, onOpen, receptionist }) {
  if (!task) return (
    <Card className="tw:justify-center tw:gap-3 tw:border-0 tw:bg-[var(--zella-primary-soft)] tw:p-6 tw:text-center"><span className="tw:mx-auto"><Icon name="task_alt" /></span><h2 className="tw:m-0 tw:text-xl tw:font-bold">No tasks for you today</h2><p className="tw:m-0 tw:text-sm">New tasks from calls, texts and your team appear here.</p></Card>
  );
  const badge = taskBadge(task, tz), name = person ? callerName(personName(person)) : null;
  const said = story?.message?.text ? [`"${story.message.text}"`, `Message from ${name ?? "the customer"}`] : story?.call?.summary ? [story.call.summary, `From the call with ${receptionist}`] : task.body ? [task.body, null] : null;
  const note = story?.notes?.at(-1);
  return (
    <Card aria-label="Next up" className="tw:justify-between tw:gap-4 tw:border-0 tw:bg-[var(--zella-primary-soft)] tw:p-6">
      <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-semibold"><Icon name="bolt" size="sm" />Next up</span><StatusBadge tone={badge.tone}>{badge.label === "Overdue" ? `Overdue since ${cardWhen(task, tz).replace("Yesterday", "yesterday")}` : cardWhen(task, tz)}</StatusBadge></div>
      <div className="tw:flex tw:flex-wrap tw:items-start tw:gap-4">
        {name && <Avatar className="tw:size-14" aria-hidden="true"><AvatarFallback className="tw:bg-card tw:text-lg">{initials(name)}</AvatarFallback></Avatar>}
        <div className="tw:flex tw:min-w-0 tw:flex-1 tw:basis-64 tw:flex-col tw:gap-3">
          <div><h2 className="tw:m-0 tw:text-xl tw:font-bold"><button type="button" aria-haspopup="dialog" onClick={() => onOpen(task)} className="tw:cursor-pointer tw:rounded-[var(--zella-radius-sm)] tw:bg-transparent tw:p-0 tw:text-left tw:font-bold tw:break-words tw:text-foreground tw:outline-none tw:hover:underline tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">{taskTitle(task.title)}</button></h2>{name && <p className="tw:m-0 tw:text-sm">{[name, about].filter(Boolean).join(", ")}</p>}</div>
          {said && <blockquote className="tw:m-0 tw:rounded-[var(--zella-radius-md)] tw:bg-card tw:p-3 tw:text-sm"><span className="tw:line-clamp-3 tw:break-words">{hideNumbers(said[0])}</span>{said[1] && <span className={`tw:mt-1 tw:block ${SMALL}`}>{said[1]}</span>}</blockquote>}
          {note && <p className="tw:m-0 tw:line-clamp-2 tw:text-sm"><b>{note.by_name ?? "Your team"}:</b> {hideNumbers(note.text)}</p>}
        </div>
      </div>
      <div className="tw:flex tw:flex-wrap tw:gap-2">
        {step && <Step step={step} onGo={onGo} />}
        {canChange && <Button variant={step ? "outline" : "default"} disabled={busy} onClick={() => onDone(task)}><Icon name="check" size="sm" />Complete</Button>}
        {canChange && onLater && <Button variant="ghost" disabled={busy} onClick={() => onLater(task)}><Icon name="schedule" size="sm" />Postpone</Button>}
        <Button variant="ghost" onClick={() => onSkip(task)}>Skip</Button>
      </div>
    </Card>
  );
}

// approvals: what waits for an answer; ours: the first one this business answers itself, so it can be answered here
export function Day({ day, who, receptionist, approvals, onFollow, onWho }) {
  const most = Math.max(1, ...who.map((w) => w.count)), ours = approvals?.ours;
  return (
    <Card aria-label="Your day" className="tw:gap-4 tw:p-5">
      <div className="tw:flex tw:items-center tw:gap-4"><Ring done={day.done} of={day.of} /><div><h2 className="tw:m-0 tw:text-base tw:font-semibold">{dayWords(day)}</h2><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{day.of ? `${day.done} completed, ${day.left} remaining${day.byAi ? `, ${day.byAi} from ${receptionist}` : ""}` : "Tasks due today appear here."}</p></div></div>
      {approvals?.count > 0 && (
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:border-t tw:border-border tw:pt-4">
          <Tile icon="approval" tint="warning" />
          <div className="tw:min-w-0 tw:flex-1 tw:basis-32"><p className="tw:m-0 tw:text-sm tw:font-semibold">{ours ? "Approval needed" : "Waiting for approval"}</p><p className={`tw:m-0 ${SMALL}`}>{(ours ?? approvals.first).title}{approvals.count > 1 ? `, and ${approvals.count - 1} more` : ""}</p></div>
          {ours ? <span className="tw:flex tw:w-full tw:gap-2 tw:[&>*]:flex-1"><Button disabled={approvals.busy} onClick={() => approvals.answer(ours, "approved")}>Approve</Button><Button variant="outline" disabled={approvals.busy} onClick={() => approvals.answer(ours, "declined")}>Decline</Button></span> : <Button variant="outline" onClick={onFollow}>View</Button>}
        </div>
      )}
      {who.length > 0 && (
        <div className="tw:flex tw:flex-col tw:border-t tw:border-border tw:pt-3">
          <h3 className="tw:m-0 tw:pb-1 tw:text-sm tw:font-semibold">Workload</h3>
          {who.slice(0, 5).map((w) => <button key={w.id || "nobody"} type="button" aria-label={`${w.name}: ${plural(w.count, "open task")}. Show only these`} onClick={() => onWho(w.id)} className="tw:grid tw:min-h-8 tw:cursor-pointer tw:grid-cols-[84px_minmax(0,1fr)_24px] tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-sm)] tw:bg-transparent tw:p-0 tw:text-left tw:text-sm tw:text-foreground tw:outline-none tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring"><span className="tw:truncate">{w.name}</span><span aria-hidden="true" className="tw:h-2 tw:rounded-full tw:bg-secondary"><span className={`tw:block tw:h-2 tw:rounded-full ${w.id ? "tw:bg-primary" : "tw:bg-[var(--zella-warning)]"}`} style={{ width: `${(w.count / most) * 100}%` }} /></span><span className="tw:text-right tw:tabular-nums">{w.count}</span></button>)}
        </div>
      )}
      {onFollow && <Button variant="link" className="tw:self-start tw:px-0" onClick={onFollow}>View approvals and dates</Button>}
    </Card>
  );
}

const Owner = ({ id, nameOf }) => id ? <Avatar className="tw:size-7" role="img" aria-label={`Assigned to ${assigneeWord(id, nameOf)}`} title={assigneeWord(id, nameOf)}><AvatarFallback className="tw:text-xs">{initials(assigneeWord(id, nameOf))}</AvatarFallback></Avatar>
  : <span role="img" aria-label="Unassigned" title="Unassigned" className="tw:grid tw:size-7 tw:place-items-center tw:rounded-full tw:border tw:border-dashed tw:border-muted-foreground tw:text-muted-foreground"><Icon name="person_add" size="sm" /></span>;

function TaskCard({ t, person, step, tz, receptionist, nameOf, canChange, canMove, dragging, onDrag, onOpen, onDone, onGo }) {
  const title = taskTitle(t.title), [icon, tint] = taskIcon(t, step), [fromIcon, from] = cameFrom(t, receptionist), late = columnOf(t, tz) === "late";
  return (
    <li>
      <article draggable={canMove || undefined} onDragStart={(e) => { e.dataTransfer.setData("text/plain", t.id); e.dataTransfer.effectAllowed = "move"; onDrag(t); }} onDragEnd={() => onDrag(null)}
        className={`tw:relative tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-3 tw:shadow-xs ${canMove ? "tw:cursor-grab" : ""} ${dragging ? "tw:opacity-50" : ""}`}>
        <div className="tw:flex tw:items-start tw:gap-3">
          <Tile icon={icon} tint={late ? "danger" : tint} />
          <div className="tw:min-w-0 tw:flex-1">
            <h3 className="tw:m-0 tw:text-sm tw:font-semibold"><button type="button" data-task={t.id} aria-haspopup="dialog" onClick={() => onOpen(t)} className="tw:cursor-pointer tw:bg-transparent tw:p-0 tw:text-left tw:font-semibold tw:break-words tw:text-foreground tw:outline-none tw:after:absolute tw:after:inset-0 tw:after:rounded-[var(--zella-radius-lg)] tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring">{title}</button></h3>
            {person && <p className={`tw:m-0 ${SMALL}`}>{callerName(personName(person))}</p>}
          </div>
          {canChange && <span className="tw:relative tw:z-10"><Tick title={title} onDone={() => onDone(t)} /></span>}
        </div>
        {step && <span className="tw:relative tw:z-10"><Step step={step} onGo={onGo} variant="outline" className="tw:w-full" /></span>}
        <div className="tw:flex tw:items-center tw:gap-2">
          <span className={`tw:flex tw:min-w-0 tw:flex-1 tw:items-center tw:gap-1 ${SMALL}`}><Icon name={fromIcon} size="sm" /><span className="tw:truncate">{from}</span></span>
          {t.priority === "urgent" && <StatusBadge tone="danger">Urgent</StatusBadge>}
          <span className={`tw:shrink-0 tw:text-xs tw:font-medium ${late ? "tw:text-[var(--zella-danger)]" : ""}`}>{cardWhen(t, tz)}</span><Owner id={t.assigned_to} nameOf={nameOf} />
        </div>
      </article>
    </li>
  );
}

// columns: { late, today, later, done } rows; dups: possible duplicates, shown in Today; onDrop(task, column)
export function Board({ columns, doneTotal, dups, personOf, stepOf, mayChange, canMove, onDrop, onOpen, onDone, onAdd, onSeeDone, onReview, ...card }) {
  const [drag, setDrag] = useState(null), [over, setOver] = useState(null), [more, setMore] = useState({});
  const takes = (id) => drag && id !== "late" && !columns[id].some((t) => t.id === drag.id);
  return (
    <div className="tw:grid tw:items-start tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
      {COLUMNS.map(([id, name, tone]) => {
        const rows = columns[id], pairs = id === "today" ? dups : [], shown = more[id] ? rows : rows.slice(0, MOST), target = takes(id) && over === id;
        return (
          <section key={id} data-column={id} aria-label={name}
            onDragOver={(e) => { if (!takes(id)) return; e.preventDefault(); setOver(id); }} onDragLeave={(e) => { if (!e.currentTarget.contains(e.relatedTarget)) setOver(null); }}
            onDrop={(e) => { if (!takes(id)) return; e.preventDefault(); const t = drag; setDrag(null); setOver(null); onDrop(t, id); }}
            className={`tw:flex tw:min-w-0 tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:p-3 ${target ? "tw:bg-[var(--zella-info-bg)] tw:outline-2 tw:outline-dashed tw:outline-[var(--zella-info)]" : "tw:bg-secondary"}`}>
            <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:px-1">
              <span aria-hidden="true" className={`tw:size-2.5 tw:rounded-full ${DOT[tone]}`} /><h2 className="tw:m-0 tw:text-sm tw:font-semibold">{name}</h2>
              <Badge variant="outline" className="tw:bg-card tw:tabular-nums">{id === "done" ? doneTotal : rows.length + pairs.length}</Badge><span className="tw:ms-auto" />
              {onAdd && ["today", "later"].includes(id) && <Button variant="ghost" size="icon" aria-label={`Add a task for ${name.toLowerCase()}`} onClick={() => onAdd(id)}><Icon name="add" size="sm" /></Button>}
              {id === "done" && <Button variant="ghost" onClick={onSeeDone}>View all</Button>}
            </div>
            {target && <p className="tw:m-0 tw:rounded-[var(--zella-radius-md)] tw:bg-card tw:p-3 tw:text-center tw:text-sm tw:font-medium">{id === "later" ? "Drop here to choose a date" : id === "done" ? "Drop here to complete" : "Drop here to move to today"}</p>}
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
              {id === "done" ? shown.map((t) => (
                <li key={t.id} className="tw:relative tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:px-3 tw:py-2">
                  <span aria-hidden="true" className={`tw:grid tw:size-7 tw:shrink-0 tw:place-items-center tw:rounded-full ${TINT.success}`}><Icon name="check" size="sm" /></span>
                  <span className="tw:min-w-0 tw:flex-1"><button type="button" data-task={t.id} aria-haspopup="dialog" onClick={() => onOpen(t)} className="tw:cursor-pointer tw:bg-transparent tw:p-0 tw:text-left tw:text-sm tw:break-words tw:text-muted-foreground tw:line-through tw:outline-none tw:after:absolute tw:after:inset-0 tw:after:rounded-[var(--zella-radius-lg)] tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring">{taskTitle(t.title)}</button><span className={`tw:block ${SMALL}`}>{[t.completed_by && assigneeWord(t.completed_by, card.nameOf).split(" ")[0], cardWhen(t, card.tz)].filter(Boolean).join(", ")}</span></span>
                </li>
              )) : shown.map((t) => <TaskCard key={t.id} t={t} person={personOf(t)} step={stepOf(t)} canChange={mayChange(t)} canMove={canMove && mayChange(t)} dragging={drag?.id === t.id} onDrag={setDrag} onOpen={onOpen} onDone={onDone} {...card} />)}
              {pairs.map((d) => (
                <li key={d.id} className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-3 tw:shadow-xs">
                  <div className="tw:flex tw:items-start tw:gap-3"><Tile icon="group" tint="brand" /><div className="tw:min-w-0"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Possible duplicate</h3><p className={`tw:m-0 ${SMALL}`}>{d.names}</p></div></div>
                  <Button variant="outline" onClick={() => onReview(d)}><Icon name="compare_arrows" size="sm" />Compare</Button>
                </li>
              ))}
              {!rows.length && !pairs.length && !target && <li className={`tw:px-1 tw:pb-2 ${SMALL}`}>{{ late: "No overdue tasks", today: "No tasks due today", later: "No upcoming tasks", done: "No completed tasks yet" }[id]}</li>}
            </ul>
            {rows.length > shown.length && <Button variant="ghost" onClick={() => setMore({ ...more, [id]: true })}>Show {rows.length - shown.length} more</Button>}
          </section>
        );
      })}
    </div>
  );
}
