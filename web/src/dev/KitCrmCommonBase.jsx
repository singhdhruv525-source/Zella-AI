// Mock-up only (owner, 22 Dec 2026): the CRM common base every industry shares, in the shadcn UI Kit, following
// ARCHITECTURE 18.4a (D-352 six groups, D-353 Calls and Messages apart, "Needs attention" combined on Home).
// /dev/mockups/base-*. Salon words (client, appointment, stylists), the kit CRM Dashboard look and the kit apps
// (Mail and Chat for Messages, Tasks, Event Calendar, Users, Settings). The menu keeps today's gates (industry module,
// business switch, role, capability; REQ-CRM-IND-02): base-nav-staff shows the same menu for a staff member.
// Static made-up data only (names "Example", numbers in the 555 range); nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Empty, EmptyContent, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { Input } from "@/components/ui/input";
import { Progress } from "@/components/ui/progress";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { AppShell } from "@/components/zv/AppShell.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import {
  Activity, AvaCard, BIZ, Brand, CallsCard, DateRange, DetailPage, FinishSlot, Footer, ListPage, PageTitle, Stat, TodayTable, TopBar,
} from "./KitCrmBase.jsx";

const b = BIZ.salon;
const LEAD = ["owner", "admin", "manager"], MANAGE = ["owner", "admin"], WORK = ["owner", "admin", "manager", "staff"];

// The six groups (D-352). Each item keeps its gate: capability (the business's kinds of work), roles, module.
const GROUPS = [
  { label: null, items: [{ id: "home", label: "Home", icon: "home", badge: "5" }] },
  { label: "Customers", items: [
    { id: "calls", label: "Calls", icon: "call", badge: "2", module: "calls" },
    { id: "messages", label: "Messages", icon: "chat", badge: "3" },
    { id: "customers", label: "Clients", icon: "group" },
    { id: "tasks", label: "Tasks", icon: "task_alt" },
  ] },
  { label: "Schedule", items: [{ id: "calendar", label: "Calendar", icon: "calendar_today", capability: "scheduling" }] },
  { label: "Salon", items: [
    { id: "memberships", label: "Memberships and packages", icon: "card_membership" },
    { id: "cards", label: "Client cards", icon: "palette" },
  ] },
  { label: "Ava and growth", items: [
    { id: "ava", label: "Ava", icon: "record_voice_over", module: "ai-receptionist" },
    { id: "automations", label: "Automations", icon: "bolt", module: "automations", roles: LEAD },
    { id: "reports", label: "Reports", icon: "monitoring", roles: LEAD },
  ] },
  { label: "Business", items: [
    { id: "money", label: "Money", icon: "payments", capability: "money", roles: WORK },
    { id: "team", label: "Team", icon: "badge", roles: MANAGE },
    { id: "settings", label: "Settings", icon: "settings", roles: MANAGE },
  ] },
];

function nav(role) {
  const caps = { ...b.caps, money: { enabled: true } };
  const ok = (i) => (!i.roles || i.roles.includes(role)) && (!i.module || b.modules.includes(i.module))
    && (!i.capability || caps[i.capability]?.enabled);
  return GROUPS.map((g) => ({ label: g.label, items: g.items.filter(ok).map((i) => ({ ...i, href: "#" })) })).filter((g) => g.items.length);
}

function Shell({ current, crumbs, role = "owner", children }) {
  return (
    <div className="owner-app">
      <AppShell nav={nav(role)} current={current} brand={<Brand b={b} />} footer={<Footer b={b} />} header={<TopBar b={b} crumbs={[b.name, ...crumbs]} />}>
        <div className="zv tw:mx-auto tw:flex tw:max-w-[1240px] tw:flex-col tw:gap-6">{children}</div>
      </AppShell>
    </div>
  );
}

function TabRow({ tabs, value }) {
  return (
    <Tabs defaultValue={value ?? tabs[0][0]} className="tw:w-full tw:overflow-x-auto">
      <TabsList>{tabs.map(([v, l, n]) => <TabsTrigger key={v} value={v} className="tw:min-h-9">{l}{n ? <span className="tw:ms-1 tw:rounded-full tw:bg-secondary tw:px-1.5 tw:text-xs tw:tabular-nums">{n}</span> : null}</TabsTrigger>)}</TabsList>
    </Tabs>
  );
}

const Search = ({ label, placeholder }) => (
  <label className="tw:flex tw:h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-3 tw:sm:max-w-80">
    <Icon name="search" size="sm" className="tw:text-muted-foreground" />
    <Input aria-label={label} placeholder={placeholder} className="tw:h-auto tw:border-0 tw:p-0 tw:shadow-none tw:focus-visible:ring-0" />
  </label>
);

// 1. Home with Needs attention as one combined view of calls and messages waiting (D-353).
function NeedsAttention() {
  const rows = [
    ["call", "Caller asked for a person", "Client wants to talk about a refund. Ava took a message.", "danger", "Urgent", "12 min ago"],
    ["phone_callback", "Callback due at 2:30 PM", "New client asked about prices.", "warning", "Due soon", "in 25 min"],
    ["sms", "Text waiting", "\"Can I move my time to Friday?\"", "info", "Reply", "1 hr ago"],
    ["mail", "Email waiting", "Gift card question from Leo Example", "info", "Reply", "2 hr ago"],
    ["phone_missed", "Missed call", "Ava was busy on another call; no message left.", "warning", "Call back", "3 hr ago"],
  ];
  return (
    <Card className="tw:h-full">
      <CardHeader>
        <CardTitle>Needs attention</CardTitle>
        <CardDescription>Calls and messages a person should handle</CardDescription>
        <CardAction><StatusBadge tone="danger">5 open</StatusBadge></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
        {rows.map(([icon, t, n, tone, w, when]) => (
          <button key={t} type="button" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:gap-3 tw:py-3 tw:text-left">
            <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name={icon} size="sm" /></span>
            <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:block tw:truncate tw:text-sm tw:text-muted-foreground">{n}</span></span>
            <span className="tw:flex tw:shrink-0 tw:flex-col tw:items-end tw:gap-1"><StatusBadge tone={tone}>{w}</StatusBadge><span className="tw:text-xs tw:text-muted-foreground">{when}</span></span>
          </button>
        ))}
      </CardContent>
    </Card>
  );
}

function Home() {
  return (
    <>
      <PageTitle title="Home" sub={`Monday, December 22 at ${b.name}`}><DateRange /><Button><Icon name="add" size="sm" />Book an appointment</Button></PageTitle>
      <FinishSlot />
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-5">
        <Stat label="Calls answered by Ava" value="24" change="+8%" icon="call" />
        <Stat label="Missed calls" value="2" change="+1" up={false} icon="phone_missed" />
        <Stat label="Appointments booked" value="9" change="+12%" icon="event_available" />
        <Stat label="Messages waiting" value="3" icon="sms" />
        <Stat label="Tasks due today" value="5" icon="task_alt" />
      </div>
      <div className="tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-4 tw:xl:grid-cols-3">
        <NeedsAttention />
        <div className="tw:min-w-0 tw:xl:col-span-2"><CallsCard /></div>
      </div>
      <div className="tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-4 tw:xl:grid-cols-3">
        <AvaCard />
        <div className="tw:min-w-0 tw:xl:col-span-2">
          <TodayTable title="Today's appointments" desc="Booked by Ava and your stylists" head={["Time", "Client", "With", "Status"]}
            rows={[["9:00 AM", "Ana Example, cut and color", "Maya", "Checked in", "success"], ["11:30 AM", "Ben Example, beard trim", "Theo", "Confirmed", "success"], ["2:00 PM", "Cara Example, highlights", "Maya", "Requested", "warning"], ["4:00 PM", "Dan Example, cut", "Theo", "Confirmed", "success"]]} />
        </div>
      </div>
      <Activity rows={[["call", "Ava booked an appointment for Ana Example, Thursday 10:00 AM", "9 minutes ago"], ["sms", "Reminder text sent to 6 clients for tomorrow", "40 minutes ago"], ["person_add", "New lead from your website form: Leo Example", "1 hour ago"], ["task_alt", "Maya marked a callback done", "2 hours ago"]]} />
    </>
  );
}

// 3. Calls (D-353): calls, missed calls and callbacks, voicemails and transcripts as tabs. No numbers in the list.
const CALLS = [
  ["Ana Example", "Booked a cut and color for Thursday", "Answered by Ava", "success", "Today, 10:42 AM", "2 min 14 s"],
  ["Unknown caller", "Asked for opening hours", "Answered by Ava", "success", "Today, 10:05 AM", "0 min 48 s"],
  ["Ben Example", "Wants to talk about a refund", "Needs a person", "danger", "Today, 9:31 AM", "1 min 30 s"],
  ["Cara Example", "No message left", "Missed", "warning", "Today, 8:55 AM", "–"],
  ["Dan Example", "Moved Friday's appointment to Monday", "Answered by Ava", "success", "Yesterday, 5:12 PM", "1 min 02 s"],
];

function CallsPage({ state }) {
  return (
    <>
      <PageTitle title="Calls" sub="Every call Ava and your team handled"><Button variant="outline"><Icon name="download" size="sm" />Export</Button></PageTitle>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:flex tw:flex-col tw:gap-3 tw:border-b tw:border-border tw:p-4">
          <TabRow tabs={[["all", "All"], ["missed", "Missed", state ? null : "2"], ["callbacks", "Callbacks", state ? null : "1"], ["voicemails", "Voicemails"], ["transcripts", "Transcripts"]]} />
          <div className="tw:flex tw:flex-wrap tw:gap-2"><Search label="Search calls" placeholder="Search name or what they asked" /><Button variant="outline" className="tw:h-11"><Icon name="filter_list" size="sm" />Filters</Button></div>
        </div>
        {state === "loading" ? (
          <div className="tw:flex tw:flex-col tw:gap-4 tw:p-6" role="status" aria-label="Loading calls">
            {[0, 1, 2, 3, 4].map((i) => <div key={i} className="tw:flex tw:items-center tw:gap-3"><Skeleton className="tw:size-10 tw:rounded-full" /><Skeleton className="tw:h-4 tw:flex-1" /><Skeleton className="tw:h-6 tw:w-28" /></div>)}
          </div>
        ) : state === "empty" ? (
          <Empty className="tw:py-16">
            <EmptyHeader>
              <EmptyMedia variant="icon"><Icon name="call" /></EmptyMedia>
              <EmptyTitle>No calls yet</EmptyTitle>
              <EmptyDescription>When someone calls your Zella Voice number, Ava answers and the call shows here with what they asked.</EmptyDescription>
            </EmptyHeader>
            <EmptyContent className="tw:flex-row tw:justify-center tw:gap-2"><Button>See your number</Button><Button variant="outline">Teach Ava</Button></EmptyContent>
          </Empty>
        ) : (
          <Table>
            <TableHeader><TableRow>
              <TableHead className="tw:ps-4">Caller</TableHead>
              <TableHead className="tw:hidden tw:md:table-cell">What happened</TableHead>
              <TableHead className="tw:hidden tw:lg:table-cell">When</TableHead>
              <TableHead className="tw:hidden tw:lg:table-cell">Length</TableHead>
              <TableHead className="tw:pe-4 tw:text-right">Result</TableHead>
            </TableRow></TableHeader>
            <TableBody>
              {CALLS.map(([who, what, res, tone, when, len]) => (
                <TableRow key={who + when}>
                  <TableCell className="tw:ps-4"><div className="tw:flex tw:items-center tw:gap-3"><Avatar className="tw:size-9"><AvatarFallback>{who[0]}</AvatarFallback></Avatar><span><span className="tw:block tw:font-medium">{who}</span><span className="tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">{what}</span><span className="tw:block tw:text-xs tw:text-muted-foreground tw:lg:hidden">{when}</span></span></div></TableCell>
                  <TableCell className="tw:hidden tw:md:table-cell">{what}</TableCell>
                  <TableCell className="tw:hidden tw:lg:table-cell tw:text-muted-foreground">{when}</TableCell>
                  <TableCell className="tw:hidden tw:lg:table-cell tw:tabular-nums tw:text-muted-foreground">{len}</TableCell>
                  <TableCell className="tw:pe-4 tw:text-right"><StatusBadge tone={tone}>{res}</StatusBadge></TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </Card>
    </>
  );
}

function CallDetail() {
  const lines = [
    ["Ava", "Thank you for calling Example Salon. I'm the AI receptionist. How can I help you today?"],
    ["Caller", "Hi, I'd like a cut and color sometime Thursday."],
    ["Ava", "Maya has 10:00 AM or 1:30 PM open on Thursday. Which works better?"],
    ["Caller", "10 is great."],
    ["Ava", "You're booked with Maya Thursday at 10:00 AM. I'll text you a reminder the day before."],
  ];
  return (
    <>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <div className="tw:flex tw:items-center tw:gap-3">
          <Button variant="outline" size="icon" className="tw:size-11" aria-label="Back to calls"><Icon name="arrow_back" size="sm" /></Button>
          <div><h1 className="tw:text-2xl tw:font-semibold">Call with Ana Example</h1><p className="tw:text-sm tw:text-muted-foreground">Today, 10:42 AM · 2 min 14 s · Answered by Ava</p></div>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button variant="outline"><Icon name="call" size="sm" />Call back</Button>
          <Button variant="outline"><Icon name="add_task" size="sm" />Create task</Button>
          <Button><Icon name="event" size="sm" />Book</Button>
        </div>
      </div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-3">
        <div className="tw:flex tw:flex-col tw:gap-4 tw:lg:col-span-2">
          <Card>
            <CardHeader><CardTitle>Recording</CardTitle><CardDescription>Kept for 90 days</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:items-center tw:gap-3">
              <Button size="icon" className="tw:size-11" aria-label="Play recording"><Icon name="play_arrow" size="sm" /></Button>
              <Progress value={35} aria-label="Played 0:47 of 2:14" className="tw:flex-1" />
              <span className="tw:text-sm tw:tabular-nums tw:text-muted-foreground">0:47 / 2:14</span>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle>Transcript</CardTitle></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3">
              {lines.map(([who, t], i) => (
                <div key={i} className={who === "Ava" ? "tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:bg-secondary tw:p-3" : "tw:ms-auto tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:bg-primary tw:p-3 tw:text-primary-foreground"}>
                  <p className="tw:text-xs tw:font-semibold">{who === "Ava" ? "Ava (AI)" : "Caller"}</p><p className="tw:text-sm">{t}</p>
                </div>
              ))}
            </CardContent>
          </Card>
        </div>
        <div className="tw:flex tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><CardTitle>Ava's summary</CardTitle></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
              <p>Ana booked a cut and color with Maya, Thursday at 10:00 AM. Reminder text set for Wednesday.</p>
              <StatusBadge tone="success" className="tw:self-start">Booked</StatusBadge>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle>Caller</CardTitle></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
              <p className="tw:font-medium">Ana Example</p>
              <p className="tw:text-muted-foreground">(555) 555 0187</p>
              <p className="tw:text-muted-foreground">Client since March 2026 · 7 visits</p>
              <Button variant="outline" className="tw:mt-2">Open client</Button>
            </CardContent>
          </Card>
        </div>
      </div>
    </>
  );
}

// 4. Messages: texts and emails, the kit Mail and Chat pattern (list on the left, thread on the right).
const THREADS = [
  ["Ana Example", "Text", "Can I move my time to Friday?", "10:12 AM", true],
  ["Leo Example", "Email", "Gift card question", "9:40 AM", true],
  ["Ben Example", "Text", "Thanks, see you then!", "Yesterday", false],
  ["Cara Example", "Email", "Your appointment is confirmed", "Yesterday", false],
  ["Dan Example", "Text", "Ava: Reminder for tomorrow at 4:00 PM", "Dec 20", false],
];

function MessagesPage({ state }) {
  return (
    <>
      <PageTitle title="Messages" sub="Texts and emails with your clients"><Button><Icon name="edit" size="sm" />New message</Button></PageTitle>
      <TabRow tabs={[["all", "All"], ["texts", "Texts", state ? null : "1"], ["emails", "Emails", state ? null : "1"], ["suggested", "Suggested by Ava", state ? null : "2"], ["failed", "Sending failed"]]} />
      {state === "loading" ? (
        <Card className="tw:p-6"><div role="status" aria-label="Loading messages" className="tw:flex tw:flex-col tw:gap-4">{[0, 1, 2, 3].map((i) => <div key={i} className="tw:flex tw:gap-3"><Skeleton className="tw:size-10 tw:rounded-full" /><div className="tw:flex tw:flex-1 tw:flex-col tw:gap-2"><Skeleton className="tw:h-4 tw:w-1/3" /><Skeleton className="tw:h-4 tw:w-2/3" /></div></div>)}</div></Card>
      ) : state === "empty" ? (
        <Card><Empty className="tw:py-16"><EmptyHeader><EmptyMedia variant="icon"><Icon name="chat" /></EmptyMedia><EmptyTitle>No messages yet</EmptyTitle><EmptyDescription>Texts and emails with your clients show here. Ava replies for you when she can, and asks you when she can't.</EmptyDescription></EmptyHeader><EmptyContent><Button><Icon name="edit" size="sm" />New message</Button></EmptyContent></Empty></Card>
      ) : (
        <Card className="tw:grid tw:gap-0 tw:overflow-hidden tw:py-0 tw:lg:grid-cols-[340px_1fr]">
          <div className="tw:flex tw:flex-col tw:border-b tw:border-border tw:lg:border-e tw:lg:border-b-0">
            <div className="tw:p-3"><Search label="Search messages" placeholder="Search messages" /></div>
            <Separator />
            {THREADS.map(([who, ch, last, when, unread], i) => (
              <button key={who} type="button" aria-current={i === 0 ? "true" : undefined} className={`tw:flex tw:min-h-16 tw:items-start tw:gap-3 tw:px-4 tw:py-3 tw:text-left ${i === 0 ? "tw:bg-secondary" : ""}`}>
                <Avatar className="tw:size-9"><AvatarFallback>{who[0]}</AvatarFallback></Avatar>
                <span className="tw:min-w-0 tw:flex-1">
                  <span className="tw:flex tw:justify-between tw:gap-2"><span className={unread ? "tw:font-semibold" : "tw:font-medium"}>{who}</span><span className="tw:text-xs tw:text-muted-foreground">{when}</span></span>
                  <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-muted-foreground"><Icon name={ch === "Text" ? "sms" : "mail"} size="sm" /><span className="tw:truncate">{last}</span></span>
                </span>
                {unread ? <span aria-label="Unread" className="tw:mt-2 tw:size-2.5 tw:rounded-full tw:bg-primary" /> : null}
              </button>
            ))}
          </div>
          <div className="tw:hidden tw:flex-col tw:lg:flex">
            <div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:border-b tw:border-border tw:p-4">
              <div><p className="tw:font-semibold">Ana Example</p><p className="tw:text-sm tw:text-muted-foreground">Text messages · Agreed to texts</p></div>
              <div className="tw:flex tw:gap-2"><Button variant="outline">Open client</Button><Button variant="outline">Mark done</Button></div>
            </div>
            <div className="tw:flex tw:flex-1 tw:flex-col tw:gap-3 tw:p-4">
              <div className="tw:max-w-[75%] tw:rounded-[var(--zella-radius-lg)] tw:bg-secondary tw:p-3 tw:text-sm"><p className="tw:text-xs tw:font-semibold">Ava (AI) · Dec 21, 9:00 AM</p>Hi Ana, a reminder of your cut and color with Maya on Thursday at 10:00 AM.</div>
              <div className="tw:ms-auto tw:max-w-[75%] tw:rounded-[var(--zella-radius-lg)] tw:bg-primary tw:p-3 tw:text-sm tw:text-primary-foreground"><p className="tw:text-xs tw:font-semibold">Ana · 10:12 AM</p>Can I move my time to Friday?</div>
              <div className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:p-3 tw:text-sm"><p className="tw:text-xs tw:font-semibold">Suggested by Ava</p>Of course! Maya has Friday at 11:00 AM or 3:00 PM. Which works better?<div className="tw:mt-2 tw:flex tw:gap-2"><Button size="sm" className="tw:min-h-9">Send</Button><Button size="sm" variant="outline" className="tw:min-h-9">Edit</Button></div></div>
            </div>
            <div className="tw:flex tw:items-end tw:gap-2 tw:border-t tw:border-border tw:p-4">
              <Textarea aria-label="Write a reply" placeholder="Write a reply" className="tw:min-h-11 tw:flex-1" />
              <Button className="tw:h-11"><Icon name="send" size="sm" />Send</Button>
            </div>
          </div>
        </Card>
      )}
    </>
  );
}

// 6. Tasks (kit Tasks app): one list, follow through merged in (D-352).
function TasksPage() {
  const rows = [
    ["Call Ben Example about his refund", "From a call · Needs a person", "Today, 2:30 PM", "danger", "Due soon", "Maya"],
    ["Confirm Cara's highlights", "From Ava", "Today, 5:00 PM", "warning", "Due today", "Theo"],
    ["Order more color stock", "Added by Maya", "Tomorrow", "neutral", "Open", "Maya"],
    ["Ask Dan for a review", "Automation", "Dec 26", "neutral", "Open", "Ava"],
  ];
  return (
    <>
      <PageTitle title="Tasks" sub="Callbacks, follow ups and to dos"><Button><Icon name="add" size="sm" />Add task</Button></PageTitle>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:border-b tw:border-border tw:p-4"><TabRow tabs={[["mine", "Mine", "2"], ["today", "Due today", "2"], ["all", "All", "4"], ["done", "Done"]]} /></div>
        <div className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
          {rows.map(([t, from, due, tone, s, who]) => (
            <label key={t} className="tw:flex tw:min-h-16 tw:items-center tw:gap-3 tw:px-4 tw:py-3">
              <Checkbox aria-label={`Mark "${t}" done`} className="tw:size-5" />
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{from} · {who}</span></span>
              <span className="tw:flex tw:shrink-0 tw:flex-col tw:items-end tw:gap-1"><StatusBadge tone={tone}>{s}</StatusBadge><span className="tw:text-xs tw:text-muted-foreground">{due}</span></span>
            </label>
          ))}
        </div>
      </Card>
    </>
  );
}

// 7. Schedule (kit Event Calendar). Tabs show only when that kind of work is on for the business.
function SchedulePage() {
  const staff = ["Maya", "Theo", "Priya"];
  const hours = ["9 AM", "10 AM", "11 AM", "12 PM", "1 PM", "2 PM", "3 PM", "4 PM"];
  const ev = { "Maya-9 AM": ["Ana Example", "Cut and color", "success"], "Theo-11 AM": ["Ben Example", "Beard trim", "info"], "Maya-2 PM": ["Cara Example", "Highlights", "warning"], "Theo-4 PM": ["Dan Example", "Cut", "info"], "Priya-10 AM": ["Eve Example", "Blowout", "info"] };
  return (
    <>
      <PageTitle title="Calendar" sub="Monday, December 22">
        <Button variant="outline" size="icon" className="tw:size-11" aria-label="Previous day"><Icon name="chevron_left" size="sm" /></Button>
        <Button variant="outline">Today</Button>
        <Button variant="outline" size="icon" className="tw:size-11" aria-label="Next day"><Icon name="chevron_right" size="sm" /></Button>
        <Button><Icon name="add" size="sm" />Book</Button>
      </PageTitle>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <TabRow tabs={[["calendar", "Calendar"], ["checkins", "Check ins", "1"], ["waitlist", "Waitlist", "3"], ["resources", "Chairs and rooms"], ["recurring", "Recurring visits"]]} />
        <Tabs defaultValue="day"><TabsList><TabsTrigger value="day">Day</TabsTrigger><TabsTrigger value="week">Week</TabsTrigger><TabsTrigger value="month">Month</TabsTrigger></TabsList></Tabs>
      </div>
      <Card className="tw:overflow-x-auto tw:py-0">
        <div className="tw:grid tw:min-w-[640px]" style={{ gridTemplateColumns: `72px repeat(${staff.length}, 1fr)` }}>
          <div className="tw:border-b tw:border-border" />
          {staff.map((s) => <div key={s} className="tw:flex tw:items-center tw:gap-2 tw:border-b tw:border-s tw:border-border tw:p-3 tw:font-semibold"><Avatar className="tw:size-7"><AvatarFallback>{s[0]}</AvatarFallback></Avatar>{s}</div>)}
          {hours.map((h) => (
            <div key={h} className="tw:contents">
              <div className="tw:border-b tw:border-border tw:p-2 tw:text-xs tw:text-muted-foreground">{h}</div>
              {staff.map((s) => {
                const e = ev[`${s}-${h}`];
                return (
                  <div key={s} className="tw:min-h-16 tw:border-b tw:border-s tw:border-border tw:p-1.5">
                    {e ? <button type="button" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:w-full tw:flex-col tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-secondary tw:p-2 tw:text-left tw:text-sm"><span className="tw:font-medium">{e[0]}</span><span className="tw:text-xs tw:text-muted-foreground">{e[1]}</span></button> : null}
                  </div>
                );
              })}
            </div>
          ))}
        </div>
      </Card>
    </>
  );
}

// 8. Ava: voice and setup, knowledge, call rules, transcripts in one page with tabs.
function AvaPage() {
  return (
    <>
      <PageTitle title="Ava" sub="Your AI receptionist"><StatusBadge tone="success">Answering now</StatusBadge><Button variant="outline"><Icon name="call" size="sm" />Test call</Button></PageTitle>
      <TabRow tabs={[["voice", "Voice and setup"], ["knowledge", "Knowledge"], ["rules", "Call rules"], ["transcripts", "Transcripts"]]} />
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><CardTitle>Voice</CardTitle><CardDescription>How Ava sounds on the phone</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            {[["Katie", "Warm and friendly, English", true], ["Daniela", "Friendly, Spanish", false], ["Marcus", "Calm, English", false]].map(([n, d, on]) => (
              <div key={n} className={`tw:flex tw:min-h-14 tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:p-3 ${on ? "tw:border-primary" : "tw:border-border"}`}>
                <Button variant="outline" size="icon" className="tw:size-11" aria-label={`Play ${n}`}><Icon name="play_arrow" size="sm" /></Button>
                <span className="tw:flex-1"><span className="tw:block tw:font-medium">{n}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{d}</span></span>
                {on ? <StatusBadge tone="success">Chosen</StatusBadge> : <Button variant="outline">Choose</Button>}
              </div>
            ))}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Greeting and hours</CardTitle></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
            <p className="tw:rounded-[var(--zella-radius-lg)] tw:bg-secondary tw:p-3">"Thank you for calling Example Salon. I'm the AI receptionist. How can I help you today?"</p>
            <dl className="tw:grid tw:grid-cols-2 tw:gap-3">
              <div><dt className="tw:text-muted-foreground">Answers</dt><dd className="tw:font-medium">All calls, any hour</dd></div>
              <div><dt className="tw:text-muted-foreground">Books into</dt><dd className="tw:font-medium">Your calendar</dd></div>
              <div><dt className="tw:text-muted-foreground">Questions it knows</dt><dd className="tw:font-medium">42 answers</dd></div>
              <div><dt className="tw:text-muted-foreground">Couldn't answer</dt><dd className="tw:font-medium">2 to review</dd></div>
            </dl>
            <Button variant="outline">Edit greeting</Button>
          </CardContent>
        </Card>
      </div>
    </>
  );
}

// 9. Automations list.
function AutomationsPage() {
  const rows = [
    ["Appointment reminders", "Text 24 hours and 2 hours before", true, "1,204 sent"],
    ["Missed call text", "Texts back within a minute when a call is missed", true, "38 sent"],
    ["No show follow up", "Offers a new time after a no show", true, "6 sent"],
    ["Rebook reminder", "Reminds clients 6 weeks after their visit", false, "Off"],
    ["Review request", "Asks happy clients for a review a day later", true, "64 sent"],
  ];
  return (
    <>
      <PageTitle title="Automations" sub="Messages and actions that run for you"><Button><Icon name="add" size="sm" />New automation</Button></PageTitle>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
          {rows.map(([t, d, on, n]) => (
            <div key={t} className="tw:flex tw:min-h-16 tw:items-center tw:gap-3 tw:px-4 tw:py-3">
              <span aria-hidden="true" className="tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name="bolt" size="sm" /></span>
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium" id={`au-${t}`}>{t}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{d}</span></span>
              <span className="tw:hidden tw:text-sm tw:text-muted-foreground tw:md:inline">This month: {n}</span>
              <label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center"><Switch defaultChecked={on} aria-labelledby={`au-${t}`} /></label>
            </div>
          ))}
        </div>
      </Card>
    </>
  );
}

// 10. Reports with reviews and lead sources folded in.
function ReportsPage() {
  return (
    <>
      <PageTitle title="Reports" sub="How your business is doing"><DateRange /></PageTitle>
      <TabRow tabs={[["overview", "Overview"], ["calls", "Calls"], ["bookings", "Bookings"], ["sources", "Lead sources"], ["reviews", "Reviews"]]} />
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
        <Stat label="Calls answered" value="412" change="+9%" icon="call" />
        <Stat label="Booked by Ava" value="138" change="+14%" icon="event_available" />
        <Stat label="New clients" value="47" change="+6%" icon="person_add" />
        <Stat label="Average rating" value="4.8" icon="star" />
      </div>
      <div className="tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-4 tw:xl:grid-cols-3">
        <div className="tw:min-w-0 tw:xl:col-span-2"><CallsCard /></div>
        <Card>
          <CardHeader><CardTitle>Where new clients came from</CardTitle></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
            {[["Phone calls", 46], ["Google Business Profile (listing)", 24], ["Website form", 18], ["Instagram (social)", 12]].map(([s, p]) => (
              <div key={s}><div className="tw:mb-1 tw:flex tw:justify-between"><span>{s}</span><span className="tw:tabular-nums">{p}%</span></div><Progress value={p} aria-label={`${s}, ${p}%`} /></div>
            ))}
          </CardContent>
        </Card>
      </div>
    </>
  );
}

// 11. Business: Money, Team, Settings.
function MoneyPage() {
  const rows = [["INV 1042", "Ana Example", "$185.00", "Paid", "success", "Dec 20"], ["INV 1043", "Ben Example", "$45.00", "Sent", "info", "Dec 21"], ["INV 1044", "Cara Example", "$240.00", "Overdue", "danger", "Dec 15"], ["INV 1045", "Dan Example", "$60.00", "Draft", "neutral", "Dec 22"]];
  return (
    <>
      <PageTitle title="Money" sub="Invoices and payments"><Button><Icon name="add" size="sm" />New invoice</Button></PageTitle>
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-3">
        <Stat label="Paid this month" value="$8,420" change="+11%" icon="payments" />
        <Stat label="Waiting to be paid" value="$1,135" icon="schedule" />
        <Stat label="Overdue" value="$240" icon="warning" />
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:border-b tw:border-border tw:p-4"><TabRow tabs={[["invoices", "Invoices"], ["payments", "Payments"], ["deposits", "Deposits"]]} /></div>
        <Table>
          <TableHeader><TableRow><TableHead className="tw:ps-4">Invoice</TableHead><TableHead className="tw:hidden tw:md:table-cell">Client</TableHead><TableHead className="tw:hidden tw:md:table-cell">Date</TableHead><TableHead>Amount</TableHead><TableHead className="tw:pe-4 tw:text-right">Status</TableHead></TableRow></TableHeader>
          <TableBody>{rows.map(([n, c, a, s, t, d]) => <TableRow key={n}><TableCell className="tw:ps-4 tw:font-medium">{n}<span className="tw:block tw:font-normal tw:text-muted-foreground tw:md:hidden">{c}</span></TableCell><TableCell className="tw:hidden tw:md:table-cell">{c}</TableCell><TableCell className="tw:hidden tw:md:table-cell tw:text-muted-foreground">{d}</TableCell><TableCell className="tw:tabular-nums">{a}</TableCell><TableCell className="tw:pe-4 tw:text-right"><StatusBadge tone={t}>{s}</StatusBadge></TableCell></TableRow>)}</TableBody>
        </Table>
      </Card>
    </>
  );
}

function TeamPage() {
  const rows = [["Maya Example", "Owner", "maya@example.com", "Active", "success"], ["Theo Example", "Staff", "theo@example.com", "Active", "success"], ["Priya Example", "Manager", "priya@example.com", "Active", "success"], ["Sam Example", "Staff", "sam@example.com", "Invited", "warning"]];
  return (
    <>
      <PageTitle title="Team" sub="4 of 5 seats on the Nova plan"><Button><Icon name="person_add" size="sm" />Invite</Button></PageTitle>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:border-b tw:border-border tw:p-4"><TabRow tabs={[["people", "Stylists"], ["scorecards", "Scorecards"], ["access", "Team access"], ["approvals", "Approvals", "1"]]} /></div>
        <Table>
          <TableHeader><TableRow><TableHead className="tw:ps-4">Person</TableHead><TableHead>Role</TableHead><TableHead className="tw:pe-4 tw:text-right">Status</TableHead></TableRow></TableHeader>
          <TableBody>{rows.map(([n, r, e, s, t]) => <TableRow key={n}><TableCell className="tw:ps-4"><div className="tw:flex tw:items-center tw:gap-3"><Avatar className="tw:size-9"><AvatarFallback>{n[0]}</AvatarFallback></Avatar><span><span className="tw:block tw:font-medium">{n}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{e}</span></span></div></TableCell><TableCell>{r}</TableCell><TableCell className="tw:pe-4 tw:text-right"><StatusBadge tone={t}>{s}</StatusBadge></TableCell></TableRow>)}</TableBody>
        </Table>
      </Card>
    </>
  );
}

function SettingsPage() {
  const sections = [
    ["storefront", "Business details", "Name, address, time zone, hours"],
    ["extension", "Integrations", "Google Calendar (calendar), Gmail (email sending), website form"],
    ["notifications", "Notifications", "What you hear about, and how"],
    ["gpp_maybe", "Spam protection", "Blocked numbers and spam rules"],
    ["history", "Security log", "Sign ins and changes to your account"],
    ["credit_card", "Plan and billing", "Nova plan, renews January 15"],
    ["shield_person", "Privacy and recording", "Call recording, consent, data requests"],
  ];
  return (
    <>
      <PageTitle title="Settings" sub="Your business, account and safety" />
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-2">
        {sections.map(([i, t, d]) => (
          <button key={t} type="button" className="tw:flex tw:min-h-20 tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4 tw:text-left">
            <span aria-hidden="true" className="tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name={i} size="sm" /></span>
            <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-semibold">{t}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{d}</span></span>
            <Icon name="chevron_right" size="sm" className="tw:text-muted-foreground" />
          </button>
        ))}
      </div>
    </>
  );
}

export const CRM_COMMON = {
  "base-home": () => <Shell current="home" crumbs={["Home"]}><Home /></Shell>,
  "base-nav-staff": () => <Shell current="home" crumbs={["Home"]} role="staff"><Home /></Shell>,
  "base-calls": () => <Shell current="calls" crumbs={["Customers", "Calls"]}><CallsPage /></Shell>,
  "base-call": () => <Shell current="calls" crumbs={["Customers", "Calls", "Ana Example"]}><CallDetail /></Shell>,
  "base-calls-empty": () => <Shell current="calls" crumbs={["Customers", "Calls"]}><CallsPage state="empty" /></Shell>,
  "base-calls-loading": () => <Shell current="calls" crumbs={["Customers", "Calls"]}><CallsPage state="loading" /></Shell>,
  "base-messages": () => <Shell current="messages" crumbs={["Customers", "Messages"]}><MessagesPage /></Shell>,
  "base-messages-empty": () => <Shell current="messages" crumbs={["Customers", "Messages"]}><MessagesPage state="empty" /></Shell>,
  "base-messages-loading": () => <Shell current="messages" crumbs={["Customers", "Messages"]}><MessagesPage state="loading" /></Shell>,
  "base-customers": () => <Shell current="customers" crumbs={["Customers", "Clients"]}><ListPage b={b} /></Shell>,
  "base-customer": () => <Shell current="customers" crumbs={["Customers", "Clients", "Ana Example"]}><DetailPage b={b} /></Shell>,
  "base-tasks": () => <Shell current="tasks" crumbs={["Customers", "Tasks"]}><TasksPage /></Shell>,
  "base-schedule": () => <Shell current="calendar" crumbs={["Schedule", "Calendar"]}><SchedulePage /></Shell>,
  "base-ava": () => <Shell current="ava" crumbs={["Ava and growth", "Ava"]}><AvaPage /></Shell>,
  "base-automations": () => <Shell current="automations" crumbs={["Ava and growth", "Automations"]}><AutomationsPage /></Shell>,
  "base-reports": () => <Shell current="reports" crumbs={["Ava and growth", "Reports"]}><ReportsPage /></Shell>,
  "base-money": () => <Shell current="money" crumbs={["Business", "Money"]}><MoneyPage /></Shell>,
  "base-team": () => <Shell current="team" crumbs={["Business", "Team"]}><TeamPage /></Shell>,
  "base-settings": () => <Shell current="settings" crumbs={["Business", "Settings"]}><SettingsPage /></Shell>,
};
