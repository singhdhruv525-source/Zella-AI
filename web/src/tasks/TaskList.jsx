// The board's other views: every open task as a list with a search (Late, Today, Later), and what is finished, page by page. On a phone
// a row swipes left to call back or finish (approved 25 Nov 2026, P19).
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { personName } from "../BusinessUI";
import { PageRow } from "../calls/parts";
import { contactHref, useMayContact } from "../crm/ContactLink";
import { taskTitle } from "../crm/taskTitle";
import { SwipeRow } from "../navigation/PhoneNav";
import { Step, Tick, Tile } from "./TaskBoard";
import { DOT } from "./taskLook";
import { COLUMNS, matches, taskBadge, taskDue, taskIcon, taskLine } from "./tasksModel";

const MOST = 50;   // rows of a group before "Show more"
const BOX = "tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0";

export function TaskRow({ t, person, step, tz, phone, receptionist, nameOf, canWrite, mine, onOpen, onDone, onGo }) {
  const isOpen = t.status === "open", title = taskTitle(t.title), badge = taskBadge(t, tz), [icon, tint] = isOpen ? taskIcon(t, step) : [t.status === "done" ? "check" : "close", t.status === "done" ? "success" : "info"];
  const writable = isOpen && canWrite && mine(t);
  const mayCall = useMayContact("call", { id: phone && isOpen ? person?.id : undefined }) === "yes";   // only a phone has the swipe
  const row = (
    <div className="tw:relative tw:flex tw:min-h-16 tw:flex-wrap tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:px-3 tw:py-2">
      {writable && <span className="tw:relative tw:z-10"><Tick title={title} onDone={() => onDone(t)} /></span>}
      <Tile icon={icon} tint={badge.label === "Overdue" ? "danger" : tint} />
      <span className="tw:min-w-0 tw:flex-1 tw:basis-48">
        <button type="button" data-task={t.id} aria-haspopup="dialog" onClick={() => onOpen(t)} className="tw:block tw:w-full tw:scroll-mb-24 tw:cursor-pointer tw:bg-transparent tw:p-0 tw:text-left tw:text-sm tw:font-semibold tw:break-words tw:text-foreground tw:outline-none tw:after:absolute tw:after:inset-0 tw:after:rounded-[var(--zella-radius-lg)] tw:focus-visible:after:ring-[3px] tw:focus-visible:after:ring-ring">{title}</button>
        <span className="tw:block tw:text-xs tw:text-muted-foreground">{taskLine(t, { person: personName(person), receptionist, nameOf })}</span>
      </span>
      <span className="tw:flex tw:shrink-0 tw:flex-col tw:items-end tw:gap-1"><StatusBadge tone={badge.tone}>{badge.label}</StatusBadge><span className="tw:text-xs tw:text-muted-foreground">{taskDue(t, tz)}</span></span>
      {step && !phone && <span className="tw:relative tw:z-10"><Step step={step} onGo={onGo} variant="outline" /></span>}
    </div>
  );
  if (!phone) return <li>{row}</li>;
  const callable = isOpen && person?.phone && mayCall;
  return (
    <SwipeRow key={t.id} className="tw:relative" actions={[
      callable && { key: "call", label: "Call back", icon: "phone_callback", tone: "call", href: contactHref("call", person.phone) },
      writable && { key: "done", label: "Done", icon: "check", tone: "done", onClick: () => onDone(t) },
    ].filter(Boolean)}>{row}</SwipeRow>
  );
}

// columns: the board's own, so both views always say the same
export function TaskList({ columns, personOf, stepOf, phone, canWrite, ...row }) {
  const [words, setWords] = useState(""), [more, setMore] = useState({});
  const groups = COLUMNS.filter(([id]) => id !== "done").map(([id, name, tone]) => [id, name, tone, columns[id].filter((t) => matches(t, personName(personOf(t)), words))]).filter(([, , , rows]) => rows.length);
  return (
    <div className="tw:flex tw:flex-col tw:gap-5">
      <InputGroup className="tw:h-[var(--zella-tap-min)] tw:max-w-md"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" value={words} onChange={(e) => setWords(e.target.value)} aria-label="Search tasks" placeholder="Search task or name" /></InputGroup>
      {phone && canWrite && groups.length > 0 && <p className="pn-hint"><Icon name="swipe_left" />Swipe left to call back or complete</p>}
      {!groups.length && (words.trim() ? <div className="tw:text-center"><StateView state="empty" title="No matches" detail="Try a different search." /><Button variant="outline" onClick={() => setWords("")}>Clear</Button></div> : <StateView state="empty" title="No open tasks" detail="New tasks from calls, texts and your team appear here." />)}
      {groups.map(([id, name, tone, rows]) => (
        <section key={id} aria-label={name} className="tw:flex tw:flex-col tw:gap-2">
          <h2 className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-semibold"><span aria-hidden="true" className={`tw:size-2.5 tw:rounded-full ${DOT[tone]}`} />{name}<span className="tw:font-normal tw:text-muted-foreground tw:tabular-nums">{rows.length}</span></h2>
          <ul className={phone ? `pn-swipes ${BOX}` : BOX}>{(more[id] ? rows : rows.slice(0, MOST)).map((t) => <TaskRow key={t.id} t={t} person={personOf(t)} step={stepOf(t)} phone={phone} canWrite={canWrite} {...row} />)}</ul>
          {!more[id] && rows.length > MOST && <Button variant="outline" className="tw:self-start" onClick={() => setMore({ ...more, [id]: true })}>Show {rows.length - MOST} more</Button>}
        </section>
      ))}
    </div>
  );
}

export function DoneList({ done, page, size, onPage, personOf, ...row }) {
  const ready = done.data?.page === page;
  if (!ready) return done.error ? <StateView state="error" title="The tasks didn't load" detail={done.error} onRetry={done.reload} retrying={done.loading} /> : <StateView state="loading" rows={5} />;
  if (!done.data.rows.length) return <StateView state="empty" title="No completed tasks" detail="Completed tasks are kept here." />;
  return (
    <div aria-busy={done.loading}>
      <ul className={BOX}>{done.data.rows.map((t) => <TaskRow key={t.id} t={t} person={personOf(t)} step={null} phone={false} {...row} />)}</ul>
      <PageRow page={page} total={done.data.total} shown={done.data.rows.length} size={size} hasNext={(page + 1) * size < done.data.total} busy={done.loading} onPrev={() => onPage(page - 1)} onNext={() => onPage(page + 1)} noun="task" />
    </div>
  );
}
