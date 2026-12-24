// Mock-up only (24 Dec 2026): the Staff page, second look, waiting for the owner's approval ("too plain" was the first: a table of hours). Every person has a color;
// today is a timeline across the day, the week is colored shifts. From the approved Calendar: the booked bar, the time now, hatched breaks, tinted notice buttons.
// /dev/mockups/staff-page, staff-week and staff-person. Made-up data only; nothing reads or writes the server.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";
import { Act, Dot, H, MUTED, Title } from "./KitSivaPage.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
// a person's color: the soft fill, the strong edge
const TONE = { coral: ["var(--zella-primary-soft)", "var(--zella-live)"], info: ["var(--zella-info-bg)", "var(--zella-info)"], success: ["var(--zella-success-bg)", "var(--zella-success)"], warning: ["var(--zella-warning-bg)", "var(--zella-warning)"], plain: ["var(--zella-alt)", "var(--zella-border-strong)"] };
const HATCH = { backgroundImage: "repeating-linear-gradient(135deg, transparent 0 6px, var(--zella-border) 6px 7px)" };
const FROM = 8, HOURS = 12, NOW = 13.2, at = (h) => `${((h - FROM) / HOURS) * 100}%`, clock = (h) => `${((Math.floor(h) + 11) % 12) + 1}${h % 1 ? ":30" : ""}`, ap = (h) => (h < 12 ? "AM" : "PM");
const PEOPLE = [
  { n: "Maya Example", role: "Senior stylist", c: "coral", now: "With Ana until 3 PM", state: "success", shift: [9, 18], rest: [12, 13], done: 69, booked: 4, jobs: [[9, 10, "Haircut", "Leo"], [10.5, 12, "Color and cut", "Priya"], [13, 15, "Highlights", "Ana"], [16, 17, "Blowout", "Mia"]], week: [[9, 6], [9, 6], 0, [9, 6], [9, 6], [10, 4], 0] },
  { n: "Theo Example", role: "Colorist", c: "info", now: "Break until 1:30 PM", state: "warning", shift: [10, 19], rest: [12.5, 13.5], done: 88, booked: 5, jobs: [[10, 11.5, "Color", "Eva"], [11.5, 12.5, "Gloss", "Zoe"], [14, 16, "Highlights", "Cara"], [16, 17.5, "Color", "Dan"], [18, 19, "Toner", "Ben"]], week: [0, [10, 7], [10, 7], [10, 7], [10, 7], [10, 5], 0] },
  { n: "Nora Example", role: "Stylist", c: "success", now: "Free until 2 PM", state: "success", shift: [8, 17], rest: [12, 13], done: 38, booked: 3, jobs: [[8, 9, "Haircut", "Max"], [10, 11, "Beard trim", "Sam"], [14, 15, "Haircut", "Ivy"]], week: [[8, 5], [8, 5], [8, 5], [8, 5], 0, [9, 3], 0] },
  { n: "Sam Example", role: "Junior stylist", c: "warning", now: "Free until 3 PM", state: "success", shift: [11, 19], rest: [17, 18], done: 29, booked: 2, jobs: [[11, 12, "Haircut", "Leo"], [15, 16, "Blowout", "Kai"]], week: [[11, 7], 0, [11, 7], [11, 7], [11, 7], [10, 4], 0] },
  { n: "Lena Example", role: "Nail artist", c: "plain", now: "Time off until Monday", state: "off", week: [[9, 5], [9, 5], [9, 5], "off", "off", "off", 0] },
];
const LIGHT = { success: "tw:bg-[var(--zella-success)]", warning: "tw:bg-[var(--zella-warning)]", off: "tw:bg-[var(--zella-border-strong)]" };
const Face = ({ p, className }) => <span className={cn("tw:relative tw:flex tw:size-11 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-sm tw:font-semibold", className)} style={{ background: TONE[p.c][0], boxShadow: `inset 0 0 0 2px ${TONE[p.c][1]}` }} aria-hidden="true">{p.n[0]}E{p.state && <span className={cn("tw:absolute tw:-end-0.5 tw:-bottom-0.5 tw:size-3.5 tw:rounded-full tw:border-2 tw:border-card", LIGHT[p.state])} />}</span>;
const Bar = ({ value, tone }) => <span aria-hidden="true" className="tw:block tw:h-1.5 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-border)]"><span className="tw:block tw:h-full tw:rounded-full" style={{ width: `${value}%`, background: tone }} /></span>;

const Cards = () => <ul className="tw:m-0 tw:grid tw:list-none tw:grid-cols-2 tw:gap-3 tw:p-0 tw:lg:grid-cols-5">{PEOPLE.map((p) => (
  <li key={p.n} className="tw:max-lg:last:col-span-2"><button type="button" className="tw:flex tw:h-full tw:w-full tw:cursor-pointer tw:flex-col tw:gap-3 tw:rounded-2xl tw:border-0 tw:bg-card tw:p-4 tw:text-start tw:text-foreground tw:shadow-sm">
    <span className="tw:flex tw:items-center tw:gap-3"><Face p={p} /><span className="tw:min-w-0"><b className="tw:block tw:truncate tw:text-sm tw:font-semibold">{p.n}</b><span className={cn("tw:block tw:truncate tw:pt-0.5 tw:text-xs", MUTED)}>{p.role}</span></span></span>
    <span className="tw:mt-auto tw:block"><Bar value={p.done ?? 0} tone={TONE[p.c][1]} /></span>
    <span className="tw:flex tw:flex-wrap tw:justify-between tw:gap-x-2 tw:text-xs"><b className="tw:font-semibold">{p.booked ? `${p.booked} booked` : "Away"}</b><span className={MUTED}>{p.now}</span></span>
  </button></li>))}</ul>;

const Block = ({ from, to, style, className, children }) => <span className={cn("tw:absolute tw:inset-y-2 tw:overflow-hidden tw:rounded-md tw:px-2 tw:py-1.5 tw:text-xs", className)} style={{ left: `calc(${at(from)} + 2px)`, width: `calc(${((to - from) / HOURS) * 100}% - 4px)`, ...style }}>{children}</span>;
const Day = () => (
  <div className="tw:overflow-x-auto"><div className="tw:min-w-[880px]">
    <div className="tw:flex tw:border-b tw:border-border tw:pb-2 tw:text-xs"><span className="tw:sticky tw:start-0 tw:z-1 tw:w-44 tw:shrink-0 tw:bg-card tw:max-md:w-20" /><div className="tw:relative tw:h-6 tw:flex-1">{Array.from({ length: HOURS }, (_, i) => FROM + i).map((h) => Math.abs(h - NOW) > 0.6 && <span key={h} className={cn("tw:absolute tw:pt-1", MUTED)} style={{ left: at(h) }}>{clock(h)} {ap(h)}</span>)}<span className="tw:absolute tw:-translate-x-1/2 tw:rounded-full tw:bg-primary tw:px-2 tw:py-1 tw:font-semibold tw:text-primary-foreground" style={{ left: at(NOW) }}>1:12 PM</span></div></div>
    <ul className="tw:relative tw:m-0 tw:list-none tw:p-0">{PEOPLE.map((p) => <li key={p.n} className="tw:flex tw:items-stretch tw:border-b tw:border-border tw:last:border-0"><span className="tw:sticky tw:start-0 tw:z-1 tw:flex tw:w-44 tw:shrink-0 tw:items-center tw:gap-3 tw:bg-card tw:py-3 tw:max-md:w-20"><Face p={p} className="tw:size-9 tw:text-xs tw:max-md:hidden" /><span className="tw:text-sm"><b className="tw:block tw:font-semibold">{p.n.split(" ")[0]}</b><span className={cn("tw:block tw:text-xs", MUTED)}>{p.shift ? `${clock(p.shift[0])} to ${clock(p.shift[1])}` : "Time off"}</span></span></span>
      <div className="tw:relative tw:h-18 tw:flex-1" style={{ backgroundImage: "linear-gradient(90deg, var(--zella-border) 1px, transparent 1px)", backgroundSize: `${100 / HOURS}% 100%` }}>
        <span aria-hidden="true" className="tw:absolute tw:inset-y-0 tw:w-0.5 tw:bg-[var(--zella-live)]" style={{ left: at(NOW) }} />
        {p.shift ? <><Block from={p.shift[0]} to={p.shift[1]} className="tw:border tw:border-dashed tw:border-[var(--zella-border-strong)]" /><Block from={p.rest[0]} to={p.rest[1]} className="tw:bg-[var(--zella-alt)]" style={HATCH}><span className={cn("tw:rounded tw:bg-card tw:px-1", MUTED)}>Break</span></Block>
          {p.jobs.map(([a, z, what, who]) => <Block key={a} from={a} to={z} style={{ background: TONE[p.c][0], borderLeft: `4px solid ${TONE[p.c][1]}` }} className={z <= NOW ? "tw:opacity-55" : ""}><b className="tw:block tw:truncate tw:font-semibold">{what}</b><span className="tw:block tw:truncate tw:pt-0.5">{who}</span></Block>)}</>
          : <Block from={FROM} to={FROM + HOURS} style={HATCH} className="tw:flex tw:items-center tw:bg-[var(--zella-alt)]"><span className="tw:flex tw:items-center tw:gap-2 tw:rounded tw:bg-card tw:px-2 tw:py-1 tw:font-medium"><Icon name="beach_access" size="sm" />Time off until Monday</span></Block>}
      </div></li>)}</ul>
  </div></div>
);
const WEEK = [["Mon", 11, 4], ["Tue", 12, 4], ["Wed", 13, 4], ["Today", 14, 4], ["Fri", 15, 3], ["Sat", 16, 4], ["Sun", 17, 0]];
const Week = () => (
  <div className="tw:overflow-x-auto"><div className="tw:grid tw:min-w-[880px] tw:grid-cols-[176px_repeat(7,minmax(0,1fr))] tw:gap-2"><span />
    {WEEK.map(([d, n, on]) => <span key={d} className={cn("tw:rounded-xl tw:p-3 tw:text-sm", d === "Today" ? "tw:bg-primary tw:text-primary-foreground" : "tw:bg-[var(--zella-alt)]")}><span className="tw:flex tw:justify-between tw:font-semibold"><span>{d}</span><span className="tw:tabular-nums">{n}</span></span><span className={cn("tw:block tw:pt-1 tw:text-xs", d !== "Today" && MUTED)}>{on ? `${on} working` : "Closed"}</span></span>)}
    {PEOPLE.flatMap((p) => [<span key={p.n} className="tw:flex tw:items-center tw:gap-3"><Face p={p} className="tw:size-9 tw:text-xs" /><span className="tw:text-sm"><b className="tw:block tw:font-semibold">{p.n.split(" ")[0]}</b><span className={cn("tw:block tw:text-xs", MUTED)}>{p.role}</span></span></span>,
      ...p.week.map((v, i) => { const c = p.c === "plain" ? "plain" : p.c; return v === "off" ? <span key={p.n + i} className="tw:flex tw:h-16 tw:items-center tw:gap-1.5 tw:rounded-md tw:bg-[var(--zella-alt)] tw:p-2 tw:text-xs tw:font-medium" style={HATCH}><span className="tw:flex tw:items-center tw:gap-1 tw:rounded tw:bg-card tw:px-1.5 tw:py-0.5">Time off</span></span>
        : v ? <span key={p.n + i} className="tw:flex tw:h-16 tw:flex-col tw:justify-center tw:rounded-md tw:px-3 tw:text-sm" style={{ background: TONE[c][0], borderLeft: `4px solid ${TONE[c][1]}` }}><b className="tw:font-semibold tw:tabular-nums">{v[0]} to {v[1]}</b><span className="tw:pt-0.5 tw:text-xs">{v[1] + 12 - v[0] - 1} hours</span></span>
          : <span key={p.n + i} className={cn("tw:flex tw:h-16 tw:items-center tw:justify-center tw:rounded-md tw:border tw:border-dashed tw:border-border tw:text-xs", MUTED)}>Off</span>; })])}
  </div></div>
);
const Asks = () => (
  <Card className="tw:gap-3"><CardHeader><Title>Time off requests</Title><Act label="View all time off">View all</Act></CardHeader><CardContent className="tw:grid tw:gap-3 tw:md:grid-cols-2">{[[PEOPLE[1], "January 22 to 24", "Family visit", "6 appointments to move", "warning"], [PEOPLE[3], "January 29", "Training", "No appointments", "check_circle"]].map(([p, when, why, effect, icon]) => (
    <div key={p.n} className="tw:flex tw:flex-col tw:gap-3 tw:rounded-xl tw:p-4 tw:text-sm" style={{ background: TONE[p.c][0] }}><span className="tw:flex tw:items-center tw:gap-3"><Face p={{ ...p, state: null }} className="tw:bg-card!" /><span><b className="tw:font-semibold">{p.n}</b><span className="tw:block tw:pt-0.5">{when}, {why.toLowerCase()}</span></span></span><span className="tw:flex tw:items-center tw:gap-2 tw:text-xs"><Icon name={icon} size="sm" />{effect}</span><span className="tw:flex tw:gap-2"><Button className={cn(H, "tw:flex-1")} aria-label={`Approve ${p.n}, ${when}`}>Approve</Button><Button variant="outline" className={cn(H, "tw:flex-1")} aria-label={`Decline ${p.n}, ${when}`}>Decline</Button></span></div>))}</CardContent></Card>
);
const OnCall = () => (
  <Card className="tw:gap-3"><CardHeader><Title>On call tonight</Title><Act label="Edit on call">Edit</Act></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4"><div className="tw:flex tw:items-center tw:gap-3 tw:rounded-xl tw:bg-primary tw:p-4 tw:text-primary-foreground"><Face p={{ ...PEOPLE[0], state: null }} className="tw:text-foreground" /><span className="tw:text-sm"><b className="tw:font-semibold">Maya Example</b><span className="tw:block tw:pt-0.5 tw:text-xs">6 PM to 8 AM, urgent calls only</span></span></div>
    <ul className="tw:m-0 tw:flex tw:list-none tw:justify-between tw:p-0 tw:text-center tw:text-xs">{[["Fri", 1], ["Sat", 2], ["Sun", 2], ["Mon", 3], ["Tue", 0], ["Wed", 1]].map(([d, i]) => <li key={d}><Face p={{ ...PEOPLE[i], state: null }} className="tw:size-9 tw:text-xs" /><span className="tw:sr-only">{PEOPLE[i].n}</span><span className={cn("tw:block tw:pt-1.5", MUTED)}>{d}</span></li>)}</ul></CardContent></Card>
);
const Staff = ({ view }) => (
  <Shell current="team" biz={BIZ}>
    <Tabs value="Schedule" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Schedule", "Time off", "On call", "Access"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}{t === "Time off" && <Badge variant="secondary" aria-label="2 requests waiting">2</Badge>}</TabsTrigger>)}</TabsList></Tabs>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Stylists</h1><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>4 working today, 1 away, 14 appointments</p></div>
      <div className="tw:flex tw:flex-wrap tw:gap-2"><Button variant="outline" className={H}><Icon name="event_busy" size="sm" />Add time off</Button><Button className={H}><Icon name="add" size="sm" />Add stylist</Button></div></div>
    <Cards />
    <Card><CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3"><Title>{view === "Day" ? "Thursday, January 14" : "January 11 to 17"}</Title><div className="tw:flex tw:items-center tw:gap-1"><Button variant="ghost" size="icon" className="tw:size-11" aria-label="Previous"><Icon name="chevron_left" /></Button><Button variant="ghost" size="icon" className="tw:size-11" aria-label="Next"><Icon name="chevron_right" /></Button><Tabs value={view}><TabsList className="tw:h-auto!">{["Day", "Week"].map((v) => <TabsTrigger key={v} value={v} className="tw:h-10 tw:px-5">{v}</TabsTrigger>)}</TabsList></Tabs></div></CardHeader><CardContent>{view === "Day" ? <Day /> : <Week />}</CardContent></Card>
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><Asks /><OnCall /></div>
  </Shell>
);

const M = PEOPLE[0], [SOFT, EDGE] = TONE.coral;
const HOURS_OF = [["Mon", 9, 18, 13], ["Tue", 9, 18, 13], ["Wed"], ["Thu", 9, 18, 12], ["Fri", 9, 18, 13], ["Sat", 10, 16], ["Sun"]], BOOKED = [["Nov 30", 17], ["Dec 7", 19], ["Dec 14", 23], ["Dec 21", 14], ["Dec 28", 18], ["Jan 4", 21], ["This week", 16]];
const Person = () => (
  <Shell current="team" biz={BIZ}>
    <Button variant="ghost" className={cn(H, "tw:-ms-3 tw:self-start tw:px-3")}><Icon name="arrow_back" size="sm" />Stylists</Button>
    <section className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-6 tw:rounded-2xl tw:p-6" style={{ background: SOFT }}>
      <div className="tw:flex tw:items-center tw:gap-5"><Face p={M} className="tw:size-20 tw:bg-card! tw:text-2xl" /><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">{M.n}</h1><p className="tw:m-0 tw:pt-1 tw:text-sm">Senior stylist, manager</p><p className="tw:m-0 tw:flex tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:pt-3 tw:text-sm"><span className="tw:flex tw:items-center tw:gap-1.5"><Icon name="call" size="sm" />(555) 555-0118</span><span className="tw:flex tw:items-center tw:gap-1.5"><Icon name="mail" size="sm" />maya@example.com</span></p></div></div>
      <div className="tw:flex tw:flex-wrap tw:gap-2"><Button variant="outline" className={H}><Icon name="swap_horiz" size="sm" />Hand over work</Button><Button variant="outline" className={H}><Icon name="event_busy" size="sm" />Add time off</Button><Button className={H}>Edit</Button></div>
    </section>
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card className="tw:gap-4"><CardHeader><Title>Today, 4 appointments</Title><Act>View calendar</Act></CardHeader><CardContent className="tw:grid tw:grid-cols-2 tw:gap-3 tw:md:grid-cols-4">{M.jobs.map(([a, z, what, who]) => { const live = a <= NOW && z > NOW, done = z <= NOW; return <div key={a} className={cn("tw:rounded-xl tw:p-4 tw:text-sm", live ? "tw:bg-primary tw:text-primary-foreground" : done ? "tw:bg-[var(--zella-alt)]" : "")} style={!live && !done ? { background: SOFT } : undefined}><span className="tw:text-xs">{clock(a)} {ap(a)}</span><b className="tw:block tw:pt-2 tw:font-semibold">{what}</b><span className="tw:block tw:pt-0.5">{who} Example</span><span className="tw:flex tw:items-center tw:gap-1.5 tw:pt-3 tw:text-xs"><Icon name={done ? "check_circle" : live ? "timelapse" : "schedule"} size="sm" />{done ? "Completed" : live ? "In service" : "Confirmed"}</span></div>; })}</CardContent></Card>
        <Card className="tw:gap-4"><CardHeader><Title>Weekly hours</Title><Act label="Edit weekly hours">Edit</Act></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-2">{HOURS_OF.map(([d, a, z, b]) => <div key={d} className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><span className={cn("tw:w-10", d === "Thu" && "tw:font-semibold")}>{d}</span><div className="tw:relative tw:h-9 tw:flex-1 tw:overflow-hidden tw:rounded-md tw:bg-[var(--zella-alt)]">{a ? <><span className="tw:absolute tw:inset-y-0 tw:flex tw:items-center tw:rounded-md tw:px-3 tw:text-xs tw:font-semibold tw:whitespace-nowrap" style={{ left: at(a), width: `${((z - a) / HOURS) * 100}%`, background: SOFT, borderLeft: `4px solid ${EDGE}` }}>{clock(a)} to {clock(z)}</span>{b && <span className="tw:absolute tw:inset-y-0 tw:bg-card" style={{ left: at(b), width: `${100 / HOURS}%`, ...HATCH }}><span className="tw:sr-only">Break {clock(b)} to {clock(b + 1)}</span></span>}</> : <span className={cn("tw:flex tw:h-full tw:items-center tw:px-3 tw:text-xs", MUTED)}>Off</span>}</div></div>)}</CardContent></Card>
      </div>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card className="tw:gap-4"><CardHeader><Title>Appointments</Title></CardHeader><CardContent><p className="tw:m-0 tw:text-3xl tw:font-semibold tw:tabular-nums">86<span className={cn("tw:ps-2 tw:text-xs tw:font-normal", MUTED)}>in the last 30 days</span></p><div className="tw:flex tw:h-28 tw:items-end tw:gap-2 tw:pt-4" role="img" aria-label="Appointments each week, 14 to 23">{BOOKED.map(([w, v], i) => <span key={w} className="tw:flex-1 tw:rounded-t-md" style={{ height: `${v * 4}%`, background: i === BOOKED.length - 1 ? EDGE : SOFT }} />)}</div><p className={cn("tw:m-0 tw:flex tw:justify-between tw:pt-2 tw:text-xs", MUTED)}><span>Nov 30</span><span>This week</span></p>
          <dl className="tw:m-0 tw:mt-4 tw:grid tw:grid-cols-3 tw:gap-2 tw:border-t tw:border-border tw:pt-4 tw:text-sm">{[["Completed", "79"], ["No shows", "3"], ["Tasks", "24"]].map(([l, v]) => <div key={l}><dt className={cn("tw:text-xs", MUTED)}>{l}</dt><dd className="tw:m-0 tw:pt-1 tw:text-lg tw:font-semibold tw:tabular-nums">{v}</dd></div>)}</dl></CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><Title>Time off</Title></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:p-0">{[["beach_access", "coral", "February 8 to 12", "Vacation"], ["school", "info", "March 3", "Training"]].map(([icon, tint, l, v]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={icon} tint={tint} /><span><b className="tw:font-medium">{l}</b><span className={cn("tw:block tw:pt-0.5 tw:text-xs", MUTED)}>{v}</span></span></li>)}</ul></CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><Title>Access</Title><Act label="Change access">Change</Act></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:p-0">{[["verified_user", "success", "Can sign in", "Manager"], ["sms", "warning", "Urgent texts", "On"]].map(([icon, tint, l, v]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={icon} tint={tint} /><span><b className="tw:font-medium">{l}</b><span className={cn("tw:block tw:pt-0.5 tw:text-xs", MUTED)}>{v}</span></span></li>)}</ul></CardContent></Card>
      </div>
    </div>
  </Shell>
);
export const STAFF_PAGE = { "staff-page": () => <Staff view="Day" />, "staff-week": () => <Staff view="Week" />, "staff-person": Person };
