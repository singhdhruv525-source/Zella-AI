// Mock-up only (24 Dec 2026): the receptionist's Overview in two more looks, each from one whole UI Kit page.
// siva-dashboard: dashboards block 18 (small charts, one large chart, donut, journey). siva-profile: profile blocks 2, 3 and 5 (cover, setup, activity).
// /dev/mockups/siva-dashboard and /siva-profile. Made-up data only; nothing reads or writes the server.
import { Area, AreaChart, CartesianGrid, ComposedChart, Label, Line, Pie, PieChart, XAxis, YAxis } from "recharts";
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { ChartContainer } from "@/components/ui/chart";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Progress } from "@/components/ui/progress";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const H = "tw:h-11", MUTED = "tw:text-muted-foreground", T = "tw:text-base";
const TabRow = () => <Tabs defaultValue="Overview" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Overview", "Voice", "Call rules", "Knowledge base", "Versions"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}{t === "Knowledge base" && <Badge variant="secondary" aria-label="3 questions waiting">3</Badge>}</TabsTrigger>)}</TabsList></Tabs>;
const Link = ({ children }) => <CardAction className="tw:-mt-2.5 tw:-me-3"><Button variant="ghost" className={cn(H, "tw:px-3")}>{children}</Button></CardAction>;
const PHONE = "(555) 555-0142";
const CORAL = "var(--zella-bar-1)", PEACH = "var(--zella-bar-2)", INK = "var(--zella-primary)", BLUE = "var(--zella-info)", GREEN = "var(--zella-success)";
const ASKED = [["Do you do bridal hair at the venue?", 4], ["Is there parking behind the salon?", 2], ["Do you sell gift cards online?", 1]];
const Asked = ({ className }) => (
  <Card className={className}>
    <CardHeader><CardTitle className={T}>Unanswered questions</CardTitle><CardDescription>Add an answer and publish it</CardDescription><Link>View all</Link></CardHeader>
    <CardContent><ItemGroup className="tw:divide-y tw:divide-border">{ASKED.map(([q, n]) => <Item key={q} size="sm" className="tw:min-h-18 tw:rounded-none tw:px-0"><ItemContent><ItemTitle>{q}</ItemTitle><ItemDescription>Asked {n === 1 ? "once" : `${n} times`}</ItemDescription></ItemContent><ItemActions><Button variant="outline" className={H}>Add answer</Button></ItemActions></Item>)}</ItemGroup></CardContent>
  </Card>
);

// ---------- dashboard ----------
const WEEK = [["Fri", 14, 7, 4], ["Sat", 9, 6, 2], ["Sun", 1, 2, 0], ["Mon", 9, 5, 2], ["Tue", 13, 8, 3], ["Wed", 11, 5, 2], ["Thu", 15, 8, 5]].map(([day, calls, texts, booked]) => ({ day, calls, texts, booked }));
const SERIES = { calls: { label: "Calls", color: CORAL }, texts: { label: "Texts", color: BLUE }, booked: { label: "Bookings", color: GREEN } };
const KPIS = [["Calls answered", "72", "of 79 calls", CORAL, WEEK.map((d) => d.calls)], ["Texts answered", "41", "8 more than last week", BLUE, WEEK.map((d) => d.texts)], ["Bookings", "18", "3 more than last week", GREEN, WEEK.map((d) => d.booked)], ["Time on calls", "2h 36m", "About 2 min a call", INK, [26, 20, 3, 18, 29, 24, 36]]];
const Kpi = ([label, value, note, color, trend], i) => (
  <Card key={label} className="tw:py-5"><CardContent className="tw:flex tw:items-end tw:justify-between tw:gap-3 tw:px-5">
    <div><p className={cn("tw:m-0 tw:text-sm", MUTED)}>{label}</p><p className="tw:m-0 tw:pt-2 tw:text-2xl tw:font-semibold tw:tracking-tight tw:tabular-nums">{value}</p><p className={cn("tw:m-0 tw:pt-1 tw:text-xs", MUTED)}>{note}</p></div>
    <ChartContainer config={{ v: { color } }} className="tw:aspect-auto tw:h-12 tw:w-20 tw:shrink-0" aria-hidden="true"><AreaChart data={trend.map((v) => ({ v }))} margin={{ top: 2, bottom: 2, left: 0, right: 0 }}><defs><linearGradient id={`sk${i}`} x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stopColor={color} stopOpacity={0.3} /><stop offset="100%" stopColor={color} stopOpacity={0} /></linearGradient></defs><Area dataKey="v" type="monotone" stroke={color} strokeWidth={2} fill={`url(#sk${i})`} isAnimationActive={false} /></AreaChart></ChartContainer>
  </CardContent></Card>
);
const RESULT = [["Question answered", 31, CORAL], ["Appointment booked", 18, GREEN], ["Message taken", 9, BLUE], ["Transferred", 6, PEACH], ["Other", 8, "var(--zella-border-strong)"]];
const STEPS = [["Calls received", 79], ["Answered by Siva", 72], ["Completed without transfer", 66], ["Appointment booked", 18]];
const Dashboard = () => (
  <Shell current="ava" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div><div className="tw:flex tw:items-center tw:gap-3"><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><Badge variant="outline" className="tw:gap-2"><span aria-hidden="true" className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-success)]" />Answering</Badge></div><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>AI receptionist on (555) 555-0142</p></div>
      <div className="tw:flex tw:gap-2"><Button variant="outline" className={H}>Last 7 days<Icon name="expand_more" size="sm" /></Button><Button className={H}><Icon name="call" size="sm" />Test call</Button></div></div>
    <TabRow />
    <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">{KPIS.map(Kpi)}</div>
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-3">
      <Card className="tw:lg:col-span-2"><CardHeader><CardTitle className={T}>Activity by day</CardTitle><CardDescription className="tw:flex tw:flex-wrap tw:gap-x-4 tw:gap-y-1">{Object.values(SERIES).map((s) => <span key={s.label} className="tw:flex tw:items-center tw:gap-1.5"><span aria-hidden="true" className="tw:size-2 tw:rounded-full" style={{ background: s.color }} />{s.label}</span>)}</CardDescription></CardHeader>
        <CardContent className="tw:flex-1"><ChartContainer config={SERIES} className="tw:aspect-auto tw:h-72 tw:w-full tw:lg:h-full tw:lg:min-h-72" role="img" aria-label="Calls, texts and bookings by day. Thursday was the busiest: 15 calls, 8 texts and 5 bookings."><ComposedChart data={WEEK} margin={{ left: -24, right: 8, top: 8 }}><defs><linearGradient id="sd" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stopColor={CORAL} stopOpacity={0.32} /><stop offset="100%" stopColor={CORAL} stopOpacity={0} /></linearGradient></defs><CartesianGrid vertical={false} strokeDasharray="3 3" /><XAxis dataKey="day" tickLine={false} axisLine={false} tickMargin={8} /><YAxis tickLine={false} axisLine={false} /><Area dataKey="calls" type="monotone" stroke={CORAL} strokeWidth={2.5} fill="url(#sd)" isAnimationActive={false} /><Line dataKey="texts" type="monotone" stroke={BLUE} strokeWidth={2} dot={false} isAnimationActive={false} /><Line dataKey="booked" type="monotone" stroke={GREEN} strokeWidth={2} strokeDasharray="5 4" dot={false} isAnimationActive={false} /></ComposedChart></ChartContainer></CardContent></Card>
      <Card><CardHeader><CardTitle className={T}>Call results</CardTitle><CardDescription>How 72 answered calls ended</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-4"><ChartContainer config={{}} className="tw:mx-auto tw:aspect-square tw:h-44" aria-hidden="true"><PieChart><Pie data={RESULT.map(([name, n, fill]) => ({ name, n, fill }))} dataKey="n" nameKey="name" innerRadius={58} outerRadius={82} cornerRadius={5} paddingAngle={2} stroke="none" isAnimationActive={false}><Label content={({ viewBox: v }) => v && <text x={v.cx} y={v.cy} textAnchor="middle"><tspan x={v.cx} y={v.cy + 2} className="tw:fill-foreground tw:text-2xl tw:font-semibold">72</tspan><tspan x={v.cx} y={v.cy + 20} className="tw:fill-muted-foreground tw:text-xs">calls</tspan></text>} /></Pie></PieChart></ChartContainer>
          <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:text-sm">{RESULT.map(([l, n, c]) => <li key={l} className="tw:flex tw:items-center tw:gap-2 tw:py-2"><span aria-hidden="true" className="tw:size-2 tw:rounded-full" style={{ background: c }} /><span className="tw:flex-1">{l}</span><b className="tw:font-semibold tw:tabular-nums">{n}</b></li>)}</ul></CardContent></Card>
    </div>
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
      <Asked />
      <Card><CardHeader><CardTitle className={T}>From call to booking</CardTitle><CardDescription>Last 7 days</CardDescription><Link>View calls</Link></CardHeader><CardContent className="tw:flex tw:flex-1 tw:flex-col tw:justify-between tw:gap-4">{STEPS.map(([l, n]) => <div key={l}><p className="tw:m-0 tw:flex tw:justify-between tw:pb-2 tw:text-sm"><span>{l}</span><b className="tw:font-semibold tw:tabular-nums">{n}</b></p><Progress value={n / 0.79} aria-label={l} className="tw:h-2 tw:[&>*]:bg-[var(--zella-live)]" /></div>)}</CardContent></Card>
    </div>
  </Shell>
);

// ---------- profile ----------
const BARS = Array.from({ length: 72 }, (_, i) => 12 + Math.round(78 * Math.abs(Math.sin(i * 0.31) * Math.cos(i * 0.13 + 0.4))));
const SETUP = [["Phone number connected", 1], ["Voice and greeting", 1], ["Call rules", 1], ["Knowledge base", 1], ["Calendar connected", 1], ["Test call", 0]];
const ABOUT = [["Voice", "Katie, warm"], ["Transfers to", "Maya, during opening hours"], ["After hours", "Takes a message"], ["Emergencies", "Always on"], ["Knowledge base", "24 answers"]];
const DID = [["event_available", "Booked a haircut", "Leo Example, Friday at 10:30 AM", "2:06 PM"], ["phone_forwarded", "Transferred a call to Maya", "Priya Example, color correction", "1:47 PM"], ["mail", "Took a message", "Mia Example, bridal hair at the venue in June", "1:20 PM"], ["event_repeat", "Rescheduled an appointment", "Dan Example, Tuesday at 5 PM", "12:58 PM"], ["sms", "Answered a text", "Zoe Example, opening hours on Sunday", "12:31 PM"]];
const Profile = () => (
  <Shell current="ava" biz={BIZ}>
    <Card className="tw:gap-0 tw:overflow-hidden tw:p-0">
      <div aria-hidden="true" className="tw:flex tw:h-36 tw:items-end tw:gap-1 tw:bg-primary tw:px-6 tw:max-sm:h-28 tw:max-sm:px-4">{BARS.map((h, i) => <span key={i} className={cn("tw:min-w-0 tw:flex-1 tw:rounded-t-full tw:bg-linear-to-t tw:from-[var(--zella-bar-1)] tw:to-[var(--zella-bar-2)]", i % 2 && "tw:max-sm:hidden")} style={{ height: `${h}%`, opacity: 0.35 + h / 140 }} />)}</div>
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4 tw:px-6 tw:pb-6 tw:max-sm:px-4">
        <div className="tw:flex tw:items-end tw:gap-5 tw:max-sm:flex-col tw:max-sm:items-start tw:max-sm:gap-3">
          <span aria-hidden="true" className="tw:relative tw:-mt-12 tw:flex tw:size-28 tw:items-center tw:justify-center tw:gap-2 tw:rounded-3xl tw:border-4 tw:border-card tw:bg-[var(--zella-primary-soft)] tw:shadow-sm"><span className="tw:h-14 tw:w-3 tw:rounded-full" style={{ background: CORAL }} /><span className="tw:h-9 tw:w-3 tw:rounded-full" style={{ background: PEACH }} /></span>
          <div><div className="tw:flex tw:items-center tw:gap-3"><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><Badge variant="outline" className="tw:gap-2"><span aria-hidden="true" className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-success)]" />Answering</Badge></div><p className={cn("tw:m-0 tw:flex tw:flex-wrap tw:gap-x-5 tw:gap-y-1 tw:pt-2 tw:text-sm", MUTED)}>{[["support_agent", "AI receptionist"], ["call", PHONE], ["schedule", "Every day, 24 hours"]].map(([i, l]) => <span key={l} className="tw:flex tw:items-center tw:gap-1.5"><Icon name={i} size="sm" />{l}</span>)}</p></div>
        </div>
        <div className="tw:flex tw:gap-2"><Button variant="outline" className={H}><Icon name="play_arrow" size="sm" />Play voice</Button><Button className={H}><Icon name="call" size="sm" />Test call</Button></div>
      </div>
    </Card>
    <TabRow />
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[320px_minmax(0,1fr)]">
      <div className="tw:flex tw:flex-col tw:gap-6 tw:max-lg:order-last">
        <Card><CardHeader><CardTitle className={T}>Setup</CardTitle><CardDescription>5 of 6 complete</CardDescription></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4"><Progress value={83} aria-label="Setup, 5 of 6 complete" className="tw:h-2 tw:[&>*]:bg-[var(--zella-live)]" /><ul className="tw:m-0 tw:list-none tw:p-0 tw:text-sm">{SETUP.map(([l, ok]) => <li key={l} className="tw:flex tw:min-h-11 tw:items-center tw:gap-3"><Icon name={ok ? "check_circle" : "radio_button_unchecked"} size="sm" className={ok ? "tw:text-[var(--zella-success)]" : MUTED} /><span className="tw:flex-1">{l}</span>{!ok && <Button variant="outline" className={H}>Start</Button>}</li>)}</ul></CardContent></Card>
        <Card><CardHeader><CardTitle className={T}>About</CardTitle><Link>Edit</Link></CardHeader><CardContent><dl className="tw:m-0 tw:flex tw:flex-col tw:gap-4 tw:text-sm">{ABOUT.map(([l, v]) => <div key={l}><dt className={cn("tw:text-xs", MUTED)}>{l}</dt><dd className="tw:m-0 tw:pt-0.5">{v}</dd></div>)}</dl></CardContent></Card>
      </div>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card className="tw:gap-0 tw:p-0"><h2 className="tw:m-0 tw:px-6 tw:pt-6 tw:text-base tw:font-semibold">Last 7 days</h2><dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:sm:grid-cols-4 tw:pb-1">{[["Calls answered", "72"], ["Texts answered", "41"], ["Appointments", "18"], ["Messages taken", "9"]].map(([l, v]) => <div key={l} className="tw:px-6 tw:py-5"><dd className="tw:m-0 tw:text-3xl tw:font-semibold tw:tracking-tight tw:tabular-nums">{v}</dd><dt className={cn("tw:pt-1 tw:text-xs", MUTED)}>{l}</dt></div>)}</dl></Card>
        <Card><CardHeader><CardTitle className={T}>Today</CardTitle><Link>View calls</Link></CardHeader><CardContent><ol className="tw:m-0 tw:list-none tw:p-0">{DID.map(([icon, what, who, at], i) => <li key={at} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)_auto] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><span className="tw:flex tw:size-10 tw:items-center tw:justify-center tw:rounded-full tw:bg-muted"><Icon name={icon} size="sm" /></span>{i < DID.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div><p className="tw:m-0 tw:pb-6 tw:text-sm"><b className="tw:font-semibold">{what}</b><span className={cn("tw:block tw:pt-0.5", MUTED)}>{who}</span></p><span className={cn("tw:text-xs tw:leading-5 tw:tabular-nums", MUTED)}>{at}</span></li>)}</ol></CardContent></Card>
        <Asked />
      </div>
    </div>
  </Shell>
);
export const SIVA_PAGES = { "siva-dashboard": Dashboard, "siva-profile": Profile };
