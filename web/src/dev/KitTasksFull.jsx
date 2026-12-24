// Mock-up only (24 Dec 2026): Tasks as a day board, after the owner's note on the first one ("youre using the same page like calls and message
// chnage that, make something creative while using shadcn ui kit"). From the kit's Kanban, Todo and Project pages: one task to do next on
// top with the button that does it, how the day is going, what waits for an OK, then the week as columns. A card carries its own next step;
// dragging it to another column changes its day; opening one slides a sheet over the board. One page for every industry: only the words
// change. /dev/mockups/tasks-*. Made-up data only; nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatPhoneUs } from "@/lib/format.js";
import { RECEPTIONIST } from "../receptionistName.js";
import { Shell } from "./KitCrmCommonBase.jsx";

const SMALL = "tw:text-xs tw:text-muted-foreground";
const initials = (name) => name.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase();
const TINT = { danger: "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]", warning: "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]", info: "tw:bg-[var(--zella-info-bg)] tw:text-[var(--zella-info)]", success: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]", brand: "tw:bg-[var(--zella-primary-soft)] tw:text-foreground" };
const DOT = { danger: "tw:bg-[var(--zella-danger)]", brand: "tw:bg-[var(--zella-live)]", info: "tw:bg-[var(--zella-info)]", success: "tw:bg-[var(--zella-success)]" };

// icon, tint, what, about, when, who has it, where it came from, its own next step
const T = {
  ben: ["call", "danger", "Call Ben about the refund for Saturday", "Ben Example", "Due yesterday", "Maya", `${RECEPTIONIST}, from a call`, ["call", "Call Ben"]],
  dan: ["call", "danger", "Call Dan about Friday's visit", "Dan Example", "Due yesterday", "Theo", `${RECEPTIONIST}, from a call`, ["call", "Call Dan"]],
  color: ["inventory_2", "warning", "Order the color for Ana's visit", "Ana Example", "10:00 AM", "Maya", "Your team", null],
  price: ["sms", "info", "Send Mia the bridal price list", "Mia Example", "3:00 PM", null, `${RECEPTIONIST}, from a text`, ["sms", "Message Mia"]],
  twice: ["group", "brand", "Is this the same person twice?", "Leo and Leonard Example", "Today", null, "Zella Voice noticed", ["compare_arrows", "Compare"]],
  cara: ["favorite", "brand", "Say hi to Cara, no visit in 4 months", "Cara Example", "Mon, Dec 28", "Theo", "Automation", ["sms", "Message Cara"]],
  towels: ["checklist", "info", "Count the towels", null, "Wed, Dec 30", "Theo", "Your team", null],
  confirm: ["check", "success", "Confirm Dan's booking", "Dan Example", "9:40 AM", "Theo", null, null],
  shampoo: ["check", "success", "Restock shampoo", null, "9:05 AM", "Maya", null, null],
  gift: ["check", "success", "Tell Leo gift cards never expire", "Leo Example", "8:50 AM", "Maya", null, null],
};
const COLUMNS = [["Late", "danger", ["dan"]], ["Today", "brand", ["color", "price", "twice"]], ["Later", "info", ["cara", "towels"]], ["Done today", "success", ["confirm", "shampoo", "gift"]]];
const TEAM = [["Maya Example", 3], ["Theo Example", 3], ["Zoe Example", 0]];

// how much of today is done, as a ring
function Ring({ done, of, size = 88 }) {
  const r = 40, c = 2 * Math.PI * r;
  return (
    <span role="img" aria-label={`${done} of ${of} done today`} className="tw:relative tw:grid tw:shrink-0 tw:place-items-center" style={{ width: size, height: size }}>
      <svg viewBox="0 0 96 96" className="tw:absolute tw:inset-0 tw:-rotate-90" aria-hidden="true"><circle cx="48" cy="48" r={r} fill="none" strokeWidth="9" className="tw:stroke-secondary" /><circle cx="48" cy="48" r={r} fill="none" strokeWidth="9" strokeLinecap="round" strokeDasharray={`${(done / of) * c} ${c}`} className="tw:stroke-[var(--zella-live)]" /></svg>
      <span className="tw:text-center tw:leading-tight"><span className="tw:block tw:text-xl tw:font-bold tw:tabular-nums">{done}</span><span className={SMALL}>of {of}</span></span>
    </span>
  );
}

function Header({ view }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
      <div><h1 className="tw:m-0 tw:text-2xl tw:font-bold">Tasks</h1><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Thursday, December 24. Five things left today, two of them late.</p></div>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:max-sm:w-full">
        <div role="group" aria-label="Whose tasks" className="tw:flex tw:items-center tw:max-sm:hidden">
          {TEAM.map(([n, k], i) => <button key={n} type="button" aria-label={`Only ${n}, ${k} open`} aria-pressed="false" className="tw:grid tw:size-11 tw:-ms-2 tw:place-items-center tw:first:ms-0" style={{ zIndex: 3 - i }}><Avatar className="tw:size-9 tw:border-2 tw:border-background"><AvatarFallback>{initials(n)}</AvatarFallback></Avatar></button>)}
        </div>
        <Tabs value={view}><TabsList className="tw:h-11!"><TabsTrigger value="board" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="view_kanban" size="sm" />Board</TabsTrigger><TabsTrigger value="list" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="format_list_bulleted" size="sm" />List</TabsTrigger></TabsList></Tabs>
        <Button className="tw:h-11 tw:max-sm:ms-auto"><Icon name="add" size="sm" />Add task</Button>
      </div>
    </div>
  );
}

// the one thing to do now, with the button that does it
function NextUp() {
  return (
    <Card className="tw:relative tw:justify-between tw:gap-4 tw:overflow-hidden tw:border-0 tw:bg-[var(--zella-primary-soft)] tw:p-6">
      <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-semibold"><Icon name="bolt" size="sm" />Next up</span><StatusBadge tone="danger">Waiting since yesterday</StatusBadge></div>
      <div className="tw:flex tw:flex-wrap tw:items-start tw:gap-4">
        <Avatar className="tw:size-14" aria-hidden="true"><AvatarFallback className="tw:bg-card tw:text-lg">BE</AvatarFallback></Avatar>
        <div className="tw:min-w-0 tw:flex-1 tw:basis-64"><h2 className="tw:m-0 tw:text-xl tw:font-bold">Call Ben about the refund for Saturday</h2><p className="tw:m-0 tw:text-sm">Ben Example, client since April 2026, 4 visits</p>
          <blockquote className="tw:m-0 tw:mt-3 tw:rounded-[var(--zella-radius-md)] tw:bg-card tw:p-3 tw:text-sm">"I want to talk to someone about a refund for Saturday."<span className={`tw:mt-1 tw:block ${SMALL}`}>What Ben told {RECEPTIONIST}, yesterday at 12:28 PM</span></blockquote><p className="tw:m-0 tw:pt-3 tw:text-sm"><b>Good to know:</b> Theo called once yesterday, no answer. The color was redone for free.</p></div>
      </div>
      <div className="tw:flex tw:flex-wrap tw:gap-2"><Button className="tw:h-11"><Icon name="call" size="sm" />Call Ben</Button><Button variant="outline" className="tw:h-11"><Icon name="check" size="sm" />Done</Button><Button variant="ghost" className="tw:h-11"><Icon name="schedule" size="sm" />Later today</Button><Button variant="ghost" className="tw:h-11">Skip</Button></div>
    </Card>
  );
}

function Day() {
  return (
    <Card className="tw:gap-4 tw:p-5">
      <div className="tw:flex tw:items-center tw:gap-4"><Ring done={3} of={8} /><div><h2 className="tw:m-0 tw:font-semibold">Good start</h2><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">3 done, 5 to go. {RECEPTIONIST} added 3 of them from calls and texts.</p></div></div>
      <div className="tw:flex tw:items-center tw:gap-3 tw:border-t tw:border-border tw:pt-4">
        <span aria-hidden="true" className={`tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] ${TINT.warning}`}><Icon name="approval" size="sm" /></span>
        <div className="tw:min-w-0 tw:flex-1"><p className="tw:m-0 tw:text-sm tw:font-semibold">Waiting for your OK</p><p className={`tw:m-0 ${SMALL}`}>Theo asks for 10% off Mia's bridal package</p></div>
        <Button variant="outline" className="tw:h-11">No</Button><Button className="tw:h-11">OK</Button>
      </div>
      <div className="tw:flex tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:pt-4">
        <p className="tw:m-0 tw:text-sm tw:font-semibold">Who has what</p>
        {[["Theo", 3], ["Maya", 2], ["Nobody yet", 2]].map(([n, k]) => <div key={n} className="tw:grid tw:grid-cols-[84px_minmax(0,1fr)_16px] tw:items-center tw:gap-3 tw:text-sm"><span>{n}</span><span aria-hidden="true" className="tw:h-2 tw:rounded-full tw:bg-secondary"><span className={`tw:block tw:h-2 tw:rounded-full ${n === "Nobody yet" ? "tw:bg-[var(--zella-warning)]" : "tw:bg-primary"}`} style={{ width: `${(k / 3) * 100}%` }} /></span><span className="tw:text-right tw:tabular-nums">{k}</span></div>)}
      </div>
    </Card>
  );
}

const Owner = ({ has }) => has ? <Avatar className="tw:size-7" role="img" aria-label={`${has} has it`}><AvatarFallback className="tw:text-xs">{initials(`${has} Example`)}</AvatarFallback></Avatar> : <span role="img" aria-label="Nobody has it yet" className="tw:grid tw:size-7 tw:place-items-center tw:rounded-full tw:border tw:border-dashed tw:border-muted-foreground"><Icon name="person_add" size="sm" /></span>;

function TaskCard({ id, done, lifted }) {
  const [icon, tint, what, about, when, has, from, step] = T[id];
  if (done) return (
    <li className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:px-3 tw:py-2">
      <span aria-hidden="true" className={`tw:grid tw:size-7 tw:shrink-0 tw:place-items-center tw:rounded-full ${TINT.success}`}><Icon name="check" size="sm" /></span>
      <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:text-sm tw:text-muted-foreground tw:line-through">{what}</span><span className={SMALL}>{has}, {when}</span></span>
    </li>
  );
  return (
    <li>
      <article aria-label={what} className={`tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-3 ${lifted ? "tw:rotate-2 tw:border-primary tw:shadow-lg" : "tw:border-border tw:shadow-xs"}`}>
        <div className="tw:flex tw:items-start tw:gap-3">
          <span aria-hidden="true" className={`tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] ${TINT[tint]}`}><Icon name={icon} size="sm" /></span>
          <div className="tw:min-w-0 tw:flex-1"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">{what}</h3>{about && <p className={`tw:m-0 ${SMALL}`}>{about}</p>}</div>
          <button type="button" role="checkbox" aria-checked="false" aria-label={`Done: ${what}`} className="tw:-m-2 tw:grid tw:size-11 tw:shrink-0 tw:place-items-center"><span className="tw:size-5 tw:rounded-full tw:border-2 tw:border-muted-foreground" /></button>
        </div>
        {step && <Button variant="outline" className="tw:h-11 tw:w-full"><Icon name={step[0]} size="sm" />{step[1]}</Button>}
        <div className="tw:flex tw:items-center tw:gap-2"><span title={from} className={`tw:flex tw:min-w-0 tw:flex-1 tw:items-center tw:gap-1 ${SMALL}`}><Icon name={from.startsWith(RECEPTIONIST) ? "support_agent" : from === "Your team" ? "person" : "bolt"} size="sm" /><span className="tw:truncate">{from}</span></span><span className={`tw:shrink-0 tw:text-xs tw:font-medium ${when === "Due yesterday" ? "tw:text-[var(--zella-danger)]" : ""}`}>{when === "Due yesterday" ? "Yesterday" : when}</span><Owner has={has} /></div>
      </article>
    </li>
  );
}

function Board({ moving, only }) {
  return (
    <div className="tw:grid tw:items-start tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
      {COLUMNS.filter(([n]) => !only || n === only).map(([name, tone, ids]) => {
        const target = moving && name === "Later", cards = moving ? (name === "Today" ? ids.filter((i) => i !== "price") : ids) : ids;
        return (
          <section key={name} aria-label={name} className={`tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:p-3 ${target ? "tw:bg-[var(--zella-info-bg)] tw:outline-2 tw:outline-dashed tw:outline-[var(--zella-info)]" : "tw:bg-secondary"}`}>
            <div className="tw:flex tw:min-h-11 tw:items-center tw:gap-2 tw:px-1"><span aria-hidden="true" className={`tw:size-2.5 tw:rounded-full ${DOT[tone]}`} /><h2 className="tw:m-0 tw:text-sm tw:font-semibold">{name}</h2><Badge variant="outline" className="tw:bg-card tw:tabular-nums">{cards.length + (target ? 1 : 0)}</Badge><span className="tw:ms-auto" />{name !== "Late" && name !== "Done today" ? <Button variant="ghost" size="icon" className="tw:size-11" aria-label={`Add a task to ${name}`}><Icon name="add" size="sm" /></Button> : name === "Done today" ? <Button variant="ghost" className="tw:h-11 tw:px-2">See all</Button> : null}</div>
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{target && <><li><p className="tw:m-0 tw:rounded-[var(--zella-radius-md)] tw:bg-card tw:p-3 tw:text-center tw:text-sm tw:font-medium">Drop it here, then pick the day</p></li><TaskCard id="price" lifted /></>}{cards.map((id) => <TaskCard key={id} id={id} done={name === "Done today"} />)}</ul>
          </section>
        );
      })}
    </div>
  );
}

// the kit's To do list, for who wants everything in rows
function Rows() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-5">
      <InputGroup className="tw:h-11 tw:max-w-md"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search tasks" placeholder="Search task or name" /></InputGroup>
      {COLUMNS.slice(0, 3).map(([name, tone, ids]) => (
        <section key={name} aria-label={name} className="tw:flex tw:flex-col tw:gap-2">
          <h2 className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-semibold"><span aria-hidden="true" className={`tw:size-2.5 tw:rounded-full ${DOT[tone]}`} />{name}</h2>
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">{(name === "Late" ? ["ben", ...ids] : ids).map((id) => { const [icon, tint, what, about, when, has, , step] = T[id]; return (
            <li key={id} className="tw:flex tw:min-h-16 tw:flex-wrap tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:px-3 tw:py-2">
              <button type="button" role="checkbox" aria-checked="false" aria-label={`Done: ${what}`} className="tw:grid tw:size-11 tw:place-items-center"><span className="tw:size-5 tw:rounded-full tw:border-2 tw:border-muted-foreground" /></button>
              <span aria-hidden="true" className={`tw:grid tw:size-9 tw:place-items-center tw:rounded-[var(--zella-radius-md)] ${TINT[tint]}`}><Icon name={icon} size="sm" /></span>
              <div className="tw:min-w-0 tw:flex-1 tw:basis-48"><p className="tw:m-0 tw:text-sm tw:font-semibold">{what}</p><p className={`tw:m-0 ${SMALL}`}>{[about, has ? `${has} has it` : "Nobody has it yet"].filter(Boolean).join(", ")}</p></div>
              <StatusBadge tone={tone === "danger" ? "danger" : tone === "brand" ? "warning" : "neutral"}>{when}</StatusBadge>
              {step && <Button variant="secondary" className="tw:h-11"><Icon name={step[0]} size="sm" />{step[1]}</Button>}
            </li>); })}</ul>
        </section>
      ))}
    </div>
  );
}

function SheetOver() {
  return (
    <div className="tw:fixed tw:inset-0 tw:z-50 tw:flex tw:justify-end tw:bg-[color-mix(in_srgb,var(--zella-ink)_35%,transparent)]">
      <aside role="dialog" aria-label="Send Mia the bridal price list" className="tw:flex tw:h-full tw:w-full tw:max-w-md tw:flex-col tw:bg-card tw:shadow-lg">
        <div className="tw:flex tw:flex-col tw:gap-3 tw:border-b tw:border-border tw:p-5">
          <div className="tw:flex tw:items-center tw:justify-between"><StatusBadge tone="warning">Today, 3:00 PM</StatusBadge><Button variant="ghost" size="icon" className="tw:size-11" aria-label="Close"><Icon name="close" size="sm" /></Button></div>
          <h2 className="tw:m-0 tw:text-xl tw:font-bold">Send Mia the bridal price list</h2>
          <div className="tw:flex tw:flex-wrap tw:gap-2"><Button className="tw:h-11"><Icon name="sms" size="sm" />Message Mia</Button><Button variant="outline" className="tw:h-11"><Icon name="check" size="sm" />Done</Button></div>
        </div>
        <div className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-5 tw:overflow-y-auto tw:p-5">
          <a href="#" className="tw:flex tw:items-center tw:gap-3 tw:text-foreground tw:no-underline"><Avatar className="tw:size-11" aria-hidden="true"><AvatarFallback>ME</AvatarFallback></Avatar><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-semibold">Mia Example</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{formatPhoneUs("+15555550105")}, client since June 2026</span></span><Icon name="chevron_right" size="sm" /></a>
          <div className="tw:grid tw:grid-cols-2 tw:gap-2">{[["event", "Change the day"], ["person_add", "Give to someone"]].map(([i, l]) => <Button key={l} variant="outline" className="tw:h-11 tw:justify-start"><Icon name={i} size="sm" />{l}</Button>)}</div>
          <section aria-label="The story so far" className="tw:flex tw:flex-col">
            <h3 className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">The story so far</h3>
            {[["sms", "info", "Mia wrote: \"It is for four people in June\"", "Today, 1:20 PM", "Open message"], ["support_agent", "brand", `${RECEPTIONIST} made this task`, "Today, 1:21 PM"], ["sticky_note_2", "warning", "Theo: use the new list, not last year's", "Today, 1:45 PM"]].map(([i, t, text, when, link], n, all) => (
              <div key={when} className="tw:flex tw:gap-3">
                <span className="tw:flex tw:flex-col tw:items-center"><span aria-hidden="true" className={`tw:grid tw:size-9 tw:place-items-center tw:rounded-full ${TINT[t]}`}><Icon name={i} size="sm" /></span>{n < all.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</span>
                <div className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-wrap tw:items-start tw:justify-between tw:gap-2 tw:pb-5"><p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:text-sm">{text}<span className={`tw:block ${SMALL}`}>{when}</span></p>{link && <Button variant="link" className="tw:h-9 tw:px-0">{link}</Button>}</div>
              </div>
            ))}
          </section>
        </div>
        <div className="tw:flex tw:items-end tw:gap-2 tw:border-t tw:border-border tw:p-4"><Textarea rows={1} aria-label="Add a note" placeholder="Add a note for your team" className="tw:min-h-11 tw:flex-1" /><Button variant="outline" className="tw:h-11" disabled>Add</Button></div>
      </aside>
    </div>
  );
}

function Page({ view = "board", moving, open }) {
  return (
    <>
      <Header view={view} />
      {view === "board" && <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1.7fr)_minmax(0,1fr)]"><NextUp /><Day /></div>}
      {view === "board" ? <Board moving={moving} /> : <Rows />}
      {open && <SheetOver />}
    </>
  );
}
const screen = (more) => () => <Shell current="tasks"><Page {...more} /></Shell>;
export const TASKS_FULL = { "tasks-board": screen({}), "tasks-move": screen({ moving: true }), "tasks-open": screen({ open: true }), "tasks-list": screen({ view: "list" }) };
