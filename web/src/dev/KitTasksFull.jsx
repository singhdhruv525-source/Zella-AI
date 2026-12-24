// Mock-up only (24 Dec 2026): Tasks in the approved Calls and Messages layout (D-367), one page for every industry: only the words change.
// The title and buttons, the choices as plain words with a line, the list (late, today, later) with a tick on each, the open task on the
// right: who it is about, where it came from, notes, and what to do. Follow through: approvals and dates from the records. A possible
// duplicate is compared side by side. /dev/mockups/tasks-*. Made-up data only; nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatPhoneUs } from "@/lib/format.js";
import { RECEPTIONIST } from "../receptionistName.js";
import { Shell } from "./KitCrmCommonBase.jsx";

const SMALL = "tw:text-xs tw:text-muted-foreground";
const BOX = "tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border";
const initials = (name) => name.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase();
const VIEWS = [["todo", "To do", 6], ["all", "All"], ["done", "Done"], ["follow", "Follow through", 2]];
const FROM = { text: ["support_agent", `${RECEPTIONIST}, after a text`], ai: ["support_agent", `${RECEPTIONIST}, after a call`], auto: ["bolt", "Automation"], team: ["person", "Your team"] };

// what, about whom, from, who has it, due, tone
const REFUND = ["Call Ben about the refund for Saturday", "Ben Example", "ai", "Maya", "Due yesterday", "danger"];
const COLOR = ["Order the color for Ana's visit", "Ana Example", "team", "Maya", "10:00 AM", "warning"];
const PRICE = ["Send Mia the bridal price list", "Mia Example", "text", "Nobody yet", "3:00 PM", "warning"];
const TWICE = ["Is this the same person twice?", "Leo Example", "auto", "Nobody yet", "Today", "warning"];
const WINBACK = ["Check in with Cara, no visit in 4 months", "Cara Example", "auto", "Theo", "Mon, Dec 28", "neutral"];
const TOWELS = ["Count the towels", "", "team", "Theo", "Wed, Dec 30", "neutral"];
const done = (t, by, when) => [t[0], t[1], t[2], by, when, "success"];
const LISTS = {
  todo: [["Late", [REFUND]], ["Today", [COLOR, PRICE, TWICE]], ["Later", [WINBACK, TOWELS]]],
  done: [["Today", [done(["Confirm Dan's visit", "Dan Example", "team"], "Theo", "Done 9:40 AM")]], ["Yesterday", [done(["Call Leo about gift cards", "Leo Example", "ai"], "Maya", "Done 4:15 PM"), done(["Restock shampoo", "", "team"], "Theo", "Done 11:02 AM")]]],
  follow: [["Waiting for approval", [["Discount for Mia's bridal package", "Mia Example", "team", "Maya", "Approve", "warning"]]], ["Dates coming up", [["Ana's membership ends", "Ana Example", "auto", "Nobody yet", "Dec 31", "info"]]]],
};

function Top({ at, mine }) {
  return (
    <div className="tw:flex tw:shrink-0 tw:flex-col tw:border-b tw:border-border tw:px-4 tw:pt-3">
      <div className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-4">
        <h1 className="tw:m-0 tw:text-xl tw:font-bold">Tasks</h1>
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" className="tw:h-11" aria-label={`Whose tasks: ${mine ? "mine" : "everyone's"}`}><Icon name="person" size="sm" /><span className="tw:max-sm:hidden">{mine ? "Mine" : "Everyone"}</span></Button>
          <Button className="tw:h-11" aria-label="Add task"><Icon name="add" size="sm" /><span className="tw:max-sm:hidden">Add task</span></Button>
        </div>
      </div>
      <Tabs value={at} className="tw:-mx-4 tw:-mb-px tw:overflow-x-auto tw:px-4">
        <TabsList variant="line" aria-label="Tasks to show" className="tw:h-auto! tw:gap-6 tw:border-0 tw:p-0">
          {VIEWS.map(([id, l, n]) => <TabsTrigger key={id} value={id} className="tw:min-h-11 tw:flex-none tw:border-0 tw:-mx-2 tw:px-2 tw:data-[state=active]:bg-transparent! tw:after:inset-x-2! tw:after:bottom-0! tw:after:bg-[var(--zella-live)]">{l}{n ? <Badge variant="secondary" className="tw:tabular-nums">{n}</Badge> : null}</TabsTrigger>)}
        </TabsList>
      </Tabs>
    </div>
  );
}

function Row({ t, on, at }) {
  const isDone = at === "done";
  return (
    <li className={`tw:flex tw:items-start tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border ${on ? "tw:lg:border-primary tw:lg:bg-secondary" : ""}`}>
      {at !== "follow" && <button type="button" role="checkbox" aria-checked={isDone} aria-label={`${isDone ? "Open again" : "Done"}: ${t[0]}`} className="tw:grid tw:size-11 tw:shrink-0 tw:place-items-center"><span className={`tw:grid tw:size-5 tw:place-items-center tw:rounded-full tw:border-2 ${isDone ? "tw:border-[var(--zella-success)] tw:bg-[var(--zella-success)] tw:text-[var(--zella-surface)]" : "tw:border-muted-foreground"}`}>{isDone && <Icon name="check" size="sm" />}</span></button>}
      <a href="#" aria-current={on ? "true" : undefined} className={`tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-1 tw:py-3 tw:pe-3 tw:text-foreground tw:no-underline ${at === "follow" ? "tw:ps-3" : ""}`}>
        <span className={`tw:text-sm tw:font-semibold ${isDone ? "tw:font-normal tw:text-muted-foreground" : ""}`}>{t[0]}</span>
        <span className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-2 tw:gap-y-1"><span className={`tw:flex tw:min-w-0 tw:items-center tw:gap-1 ${SMALL}`}><Icon name={FROM[t[2]][0]} size="sm" />{[t[1], t[3]].filter(Boolean).join(", ")}</span><StatusBadge tone={t[5]}>{t[4]}</StatusBadge></span>
      </a>
    </li>
  );
}

function List({ at, open, phone }) {
  return (
    <section aria-label="Tasks" className={`tw:min-h-0 tw:w-full tw:flex-col tw:gap-3 tw:overflow-y-auto tw:p-3 tw:lg:flex tw:lg:w-80 tw:lg:shrink-0 tw:lg:border-e tw:lg:border-border tw:xl:w-96 ${phone === "open" ? "tw:hidden" : "tw:flex"}`}>
      <InputGroup className="tw:h-11 tw:shrink-0"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search tasks" placeholder="Search task or name" /></InputGroup>
      {LISTS[at].map(([title, rows]) => (
        <div key={title} className="tw:flex tw:flex-col tw:gap-2">
          <h2 className={`tw:m-0 tw:px-1 tw:text-xs tw:font-semibold ${title === "Late" ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>{title}</h2>
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">{rows.map((t) => <Row key={t[0]} t={t} at={at} on={t[0] === open} />)}</ul>
        </div>
      ))}
    </section>
  );
}

const Tool = ({ icon, label, primary, outline }) => <Button variant={primary ? "default" : outline ? "outline" : "ghost"} className="tw:h-11 tw:px-3"><Icon name={icon} size="sm" /><span className={primary ? "" : "tw:max-xl:sr-only"}>{label}</span></Button>;
const Fact = ({ label, children }) => <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-1"><dt className={SMALL}>{label}</dt><dd className="tw:m-0 tw:text-sm tw:font-medium">{children}</dd></div>;

function Open({ t, phone, number, about, due, has, urgent, story, came, notes, history, twice, view }) {
  const isDone = view === "done";
  return (
    <section aria-label={t[0]} className={`tw:min-h-0 tw:min-w-0 tw:flex-1 tw:flex-col tw:lg:flex ${phone === "open" ? "tw:flex" : "tw:hidden"}`}>
      <div className="tw:flex tw:h-14 tw:shrink-0 tw:items-center tw:gap-1 tw:border-b tw:border-border tw:px-2">
        <Button variant="ghost" size="icon" className="tw:size-11 tw:lg:hidden" aria-label="Back to the list"><Icon name="arrow_back" size="sm" /></Button>
        {twice ? null : isDone ? <Tool icon="undo" label="Open again" /> : view === "follow" ? <Tool icon="open_in_new" label="Open the record" /> : <><Tool icon="event" label="Change the date" /><Tool icon="person_add" label="Give to someone" />{number && <><Tool icon="call" label="Call" /><Tool icon="sms" label="Message" /></>}</>}
        <span className="tw:ms-auto" />
        {twice ? <><Button variant="outline" className="tw:h-11">Two different people</Button><Button className="tw:h-11">Same person, join them</Button></> : view === "follow" ? <><Tool outline icon="close" label="Say no" /><Tool primary icon="check" label="Approve" /></> : !isDone && <Tool primary icon="check" label="Done" />}
        <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button variant="ghost" size="icon" className="tw:size-11" aria-label="More for this task"><Icon name="more_vert" size="sm" /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end" className="tw:w-56">{[["edit", "Change the task"], ["priority_high", "Mark as urgent"], ["event", "Book a visit"], ["close", "Dismiss"]].map(([i, l]) => <DropdownMenuItem key={l} className="tw:min-h-11 tw:gap-2"><Icon name={i} size="sm" />{l}</DropdownMenuItem>)}</DropdownMenuContent></DropdownMenu>
      </div>
      <div className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-4 tw:overflow-y-auto tw:p-4 tw:*:shrink-0">
        <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-2"><h2 className="tw:m-0 tw:text-lg tw:font-semibold">{t[0]}</h2><span className="tw:flex tw:gap-1">{urgent && <StatusBadge tone="danger">Urgent</StatusBadge>}<StatusBadge tone={t[5]}>{t[4]}</StatusBadge></span></div>
        {story && <p className="tw:m-0 tw:text-sm">{story}</p>}
        {!twice && <dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:gap-4 tw:sm:grid-cols-3"><Fact label="Due">{due}</Fact><Fact label="Who has it">{has}</Fact><Fact label="Added by">{FROM[t[2]][1]}</Fact></dl>}
        {t[1] && !twice && (
          <a href="#" className={`tw:flex tw:min-h-14 tw:items-center tw:gap-3 tw:p-3 tw:text-foreground tw:no-underline ${BOX}`}>
            <Avatar className="tw:size-11" aria-hidden="true"><AvatarFallback>{initials(t[1])}</AvatarFallback></Avatar>
            <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-semibold">{t[1]}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{number ? `${formatPhoneUs(number)}, ` : ""}{about}</span></span><span className="tw:text-sm tw:font-medium">Open client</span>
          </a>
        )}
        {came && (
          <section aria-label="Where it came from" className={BOX}>
            <div className="tw:flex tw:items-center tw:justify-between tw:border-b tw:border-border tw:ps-4 tw:pe-1"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Where it came from</h3><Button variant="ghost" className="tw:h-11 tw:px-3">{came.open}</Button></div>
            <p className="tw:m-0 tw:flex tw:items-start tw:gap-3 tw:p-4 tw:text-sm"><Icon name={came.icon} size="sm" /><span><span className="tw:block tw:font-medium">{came.what}</span><span className="tw:text-muted-foreground">{came.said}</span></span></p>
          </section>
        )}
        {twice && <Twice />}
        {!twice && <section aria-label="Notes" className={BOX}>
          <h3 className="tw:m-0 tw:border-b tw:border-border tw:px-4 tw:py-3 tw:text-sm tw:font-semibold">Notes</h3>
          <div className="tw:flex tw:flex-col tw:gap-3 tw:p-4">
            {(notes ?? []).map(([who, when, text]) => <p key={when} className="tw:m-0 tw:text-sm"><b>{who}</b> <span className={SMALL}>{when}</span><span className="tw:block">{text}</span></p>)}
            {!isDone && <div className="tw:flex tw:items-end tw:gap-2"><Textarea rows={1} aria-label="Add a note" placeholder="Add a note for your team" className="tw:min-h-11 tw:flex-1" /><Button variant="outline" className="tw:h-11" disabled>Add</Button></div>}
          </div>
        </section>}
        {history && <p className={`tw:m-0 ${SMALL}`}>{history}</p>}
      </div>
    </section>
  );
}

// two entries that may be one person: what is the same, what isn't, and the choice
function Twice() {
  const people = [["Leo Example", "+15555550104", "leo@example.com", "May 2026", "2 visits"], ["Leonard Example", "+15555550104", "No email", "Today", "no visits"]];
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {people.map(([name, phone, email, since, visits], n) => (
          <section key={name} aria-label={name} className={`tw:flex tw:flex-col tw:gap-3 tw:p-4 ${BOX}`}>
            <div className="tw:flex tw:items-center tw:gap-3"><Avatar className="tw:size-11" aria-hidden="true"><AvatarFallback>{initials(name)}</AvatarFallback></Avatar><div><p className="tw:m-0 tw:font-semibold">{name}</p><p className={`tw:m-0 ${SMALL}`}>{n ? "Added by a call today" : "The older entry"}</p></div></div>
            <dl className="tw:m-0 tw:grid tw:gap-3"><Fact label="Phone">{formatPhoneUs(phone)} <StatusBadge tone="warning">Same</StatusBadge></Fact><Fact label="Email">{email}</Fact><Fact label="Client since">{since}, {visits}</Fact></dl>
          </section>
        ))}
      </div>
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Joining keeps every visit, call and message, on the older entry.</p>
    </div>
  );
}

function Add() {
  return (
    <div className="tw:absolute tw:inset-0 tw:z-10 tw:grid tw:place-items-center tw:bg-[color-mix(in_srgb,var(--zella-ink)_40%,transparent)] tw:p-4">
      <form role="dialog" aria-label="Add task" className="tw:flex tw:w-full tw:max-w-lg tw:flex-col tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-6 tw:[&_[data-slot=native-select-wrapper]]:w-full">
        <h2 className="tw:m-0 tw:text-lg tw:font-semibold">Add task</h2>
        <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="t-what">What needs doing?</Label><Input id="t-what" defaultValue="Send Mia the bridal price list" className="tw:h-11" /></div>
        <div className="tw:flex tw:flex-col tw:gap-2"><Label>Due</Label><div className="tw:flex tw:flex-wrap tw:gap-2">{["Today", "Tomorrow", "Next week", "Pick a day"].map((d, n) => <Button key={d} type="button" variant={n ? "outline" : "secondary"} aria-pressed={!n} className="tw:h-11">{d}</Button>)}<Input aria-label="Time" type="time" defaultValue="15:00" className="tw:h-11 tw:w-32" /></div></div>
        <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="t-who">About</Label><Input id="t-who" defaultValue="Mia Example" className="tw:h-11" /></div>
          <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="t-has">Who does it</Label><NativeSelect id="t-has" className="tw:h-11"><NativeSelectOption>Me</NativeSelectOption></NativeSelect></div>
        </div>
        <label className="tw:flex tw:min-h-11 tw:items-center tw:gap-2 tw:text-sm"><input type="checkbox" className="tw:size-5" />Urgent</label>
        <div className="tw:flex tw:justify-end tw:gap-2"><Button type="button" variant="outline" className="tw:h-11">Cancel</Button><Button type="button" className="tw:h-11">Add task</Button></div>
      </form>
    </div>
  );
}

const refund = { t: REFUND, number: "+15555550101", about: "client since April 2026, 4 visits", due: "Yesterday, 5:00 PM", has: "Maya Example", urgent: true, story: "Ben wants a refund for Saturday's visit and asked for a call back.",
  came: { icon: "call", what: `Call answered by ${RECEPTIONIST}, yesterday at 12:28 PM, 1 min 30 s`, said: "\"I want to talk to someone about a refund for Saturday.\"", open: "Open call" }, notes: [["Theo Example", "Yesterday, 4:10 PM", "Tried once, no answer. The color was redone for free."]], history: `Added by ${RECEPTIONIST} yesterday at 12:30 PM. Given to Maya Example by Theo Example.` };
const price = { t: PRICE, number: "+15555550105", about: "client since June 2026, 1 visit", due: "Today, 3:00 PM", has: "Nobody yet", story: "Mia asked what bridal hair costs for four people.",
  came: { icon: "sms", what: "Text message, today at 1:20 PM", said: "\"It is for four people in June\"", open: "Open message" }, history: `Added by ${RECEPTIONIST} today at 1:21 PM.` };
const twice = { t: TWICE, twice: true, story: "Two entries have the same phone number. Look at both, then choose." };
const finished = { t: LISTS.done[1][1][0], view: "done", number: "+15555550104", about: "client since May 2026, 2 visits", due: "Yesterday, 5:00 PM", has: "Maya Example", story: "Leo asked if gift cards expire.", notes: [["Maya Example", "Yesterday, 4:14 PM", "Told him they never expire. He'll buy two in January."]], history: "Done by Maya Example yesterday at 4:15 PM." };
finished.notes[0][2] = "They never expire. Leo will buy two in January.";
const follow = { t: LISTS.follow[0][1][0], view: "follow", about: "client since June 2026, 1 visit", due: "Before June 6", has: "Maya Example", story: "Theo asks to give 10% off the bridal package for four people.", history: "Asked by Theo Example today at 2:05 PM." };

const Page = ({ at, open, phone, adding, mine }) => (
  <div className="tw:relative tw:-mx-2 tw:-my-6 tw:flex tw:h-[calc(100dvh-64px-72px)] tw:flex-col tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:lg:-mx-6 tw:lg:-my-4 tw:lg:h-[calc(100dvh-64px-32px)]">
    <div className={phone === "open" ? "tw:hidden tw:lg:block" : ""}><Top at={at} mine={mine} /></div>
    <div className="tw:flex tw:min-h-0 tw:flex-1"><List at={at} open={open.t[0]} phone={phone} /><Open {...open} phone={phone} /></div>
    {adding && <Add />}
  </div>
);
const screen = (at, open, more) => () => <Shell current="tasks"><Page at={at} open={open} {...more} /></Shell>;
export const TASKS_FULL = {
  "tasks-todo": screen("todo", refund),
  "tasks-todo-open": screen("todo", refund, { phone: "open" }),
  "tasks-message": screen("todo", price),
  "tasks-twice": screen("todo", twice),
  "tasks-done": screen("done", finished),
  "tasks-follow": screen("follow", follow),
  "tasks-add": screen("todo", price, { adding: true }),
};
