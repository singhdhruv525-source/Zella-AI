// Mock-up only (24 Dec 2026): the Staff page, waiting for the owner's approval. Built like the approved CRM pages (Clients, Calendar, Siva): the summary card,
// the wide and narrow columns. Its own part is the week: every person across, every day down the top. The title is the industry's word (Stylists, Technicians...).
// /dev/mockups/staff-page and staff-person. Made-up data only; nothing reads or writes the server.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";
import { Act, Dot, H, MUTED, TINT, Title } from "./KitSivaPage.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const STATS = [["Working now", "3", "of 5 stylists"], ["Away today", "1", "Lena, until Monday"], ["Booked today", "14", "3 openings left"], ["Hours this week", "192", "Across 5 stylists"], ["Time off requests", "2", "Waiting for an answer"]];
const DAYS = [["Mon", 11], ["Tue", 12], ["Wed", 13], ["Thu", 14], ["Fri", 15], ["Sat", 16], ["Sun", 17]], TODAY = 3;
const OFF = "", AWAY = "Time off";
const PEOPLE = [
  ["Maya Example", "Senior stylist", "coral", "Working until 6 PM", "success", ["9 to 6", "9 to 6", OFF, "9 to 6", "9 to 6", "10 to 4", OFF], "4 booked"],
  ["Theo Example", "Colorist", "info", "On a break until 1:30 PM", "warning", [OFF, "10 to 7", "10 to 7", "10 to 7", "10 to 7", "10 to 5", OFF], "5 booked"],
  ["Nora Example", "Stylist", "success", "Working until 5 PM", "success", ["8 to 5", "8 to 5", "8 to 5", "8 to 5", OFF, "9 to 3", OFF], "3 booked"],
  ["Sam Example", "Junior stylist", "warning", "Working until 7 PM", "success", ["11 to 7", OFF, "11 to 7", "11 to 7", "11 to 7", "10 to 4", OFF], "2 booked"],
  ["Lena Example", "Nail artist", "coral", "Away until Monday", "off", ["9 to 5", "9 to 5", "9 to 5", AWAY, AWAY, AWAY, OFF], ""],
];
const DOT = { success: "tw:bg-[var(--zella-success)]", warning: "tw:bg-[var(--zella-warning)]", off: "tw:bg-[var(--zella-border-strong)]" };
const Face = ({ name, tint, big }) => <span aria-hidden="true" className={cn("tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:font-semibold", big ? "tw:size-14 tw:text-xl" : "tw:size-10 tw:text-sm", TINT[tint])}>{name[0]}</span>;
const Now = ({ tone, children }) => <span className={cn("tw:flex tw:items-center tw:gap-2 tw:text-xs", MUTED)}><span aria-hidden="true" className={cn("tw:size-2 tw:shrink-0 tw:rounded-full", DOT[tone])} />{children}</span>;
const Stats = ({ rows }) => <Card className="tw:p-0"><dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:gap-y-1 tw:px-2 tw:py-4 tw:md:grid-cols-5">{rows.map(([l, v, n]) => <div key={l} className="tw:px-4 tw:py-2"><dt className={cn("tw:text-xs", MUTED)}>{l}</dt><dd className="tw:m-0 tw:pt-1 tw:text-xl tw:font-semibold tw:tabular-nums">{v}<span className={cn("tw:block tw:pt-0.5 tw:text-xs tw:font-normal", MUTED)}>{n}</span></dd></div>)}</dl></Card>;
const Cell = ({ v }) => v === AWAY ? <span className="tw:inline-block tw:rounded-md tw:bg-[var(--zella-warning-bg)] tw:px-2 tw:py-1.5 tw:text-xs tw:font-medium tw:text-[var(--zella-warning)]">Time off</span>
  : v ? <span className="tw:tabular-nums">{v}</span> : <span className={MUTED}>Off</span>;

const Page = () => (
  <Shell current="team" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4">
      <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Stylists</h1><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>5 stylists, Thursday, January 14</p></div>
      <div className="tw:flex tw:gap-2"><Button variant="outline" className={H}><Icon name="event_busy" size="sm" />Add time off</Button><Button className={H}><Icon name="add" size="sm" />Add stylist</Button></div>
    </div>
    <Tabs value="Schedule" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Schedule", "Time off", "On call", "Access"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}{t === "Time off" && <Badge variant="secondary" aria-label="2 requests waiting">2</Badge>}</TabsTrigger>)}</TabsList></Tabs>
    <Stats rows={STATS} />
    <Card className="tw:gap-3 tw:pb-2"><CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><Title><span className="tw:max-md:hidden">January 11 to 17</span><span className="tw:md:hidden">Today</span></Title><div className="tw:flex tw:items-center tw:gap-1 tw:max-md:hidden"><Button variant="ghost" size="icon" className="tw:size-11" aria-label="Previous week"><Icon name="chevron_left" /></Button><Button variant="outline" className={H}>This week</Button><Button variant="ghost" size="icon" className="tw:size-11" aria-label="Next week"><Icon name="chevron_right" /></Button></div></CardHeader>
      <CardContent className="tw:px-0">
        <Table className="tw:max-md:hidden"><TableHeader><TableRow className="tw:hover:bg-transparent"><TableHead className="tw:ps-6">Stylist</TableHead>{DAYS.map(([d, n], i) => <TableHead key={d} className="tw:text-center" aria-current={i === TODAY ? "date" : undefined}><span className={cn("tw:inline-flex tw:items-center tw:gap-1.5", i === TODAY && "tw:font-semibold tw:text-foreground")}>{d}<span className={cn("tw:flex tw:size-7 tw:items-center tw:justify-center tw:rounded-full tw:tabular-nums", i === TODAY && "tw:bg-primary tw:text-primary-foreground")}>{n}</span></span></TableHead>)}</TableRow></TableHeader>
          <TableBody>{PEOPLE.map(([n, role, tint, now, tone, week, booked]) => <TableRow key={n} className="tw:cursor-pointer"><TableCell className="tw:py-4 tw:ps-6"><span className="tw:flex tw:items-center tw:gap-3"><Face name={n} tint={tint} /><span><b className="tw:block tw:font-semibold">{n}</b><span className={cn("tw:block tw:pt-0.5 tw:pb-1.5 tw:text-xs", MUTED)}>{role}</span><Now tone={tone}>{now}</Now></span></span></TableCell>
            {week.map((v, i) => <TableCell key={i} className={cn("tw:text-center tw:text-sm", i === TODAY && "tw:bg-[var(--zella-alt)]")}><Cell v={v} />{i === TODAY && booked && <span className={cn("tw:block tw:pt-1 tw:text-xs", MUTED)}>{booked}</span>}</TableCell>)}</TableRow>)}</TableBody></Table>
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:md:hidden">{PEOPLE.map(([n, role, tint, now, tone, week, booked]) => <li key={n} className="tw:flex tw:items-center tw:gap-3 tw:px-6 tw:py-4"><Face name={n} tint={tint} /><span className="tw:min-w-0 tw:flex-1"><b className="tw:block tw:font-semibold">{n}</b><span className={cn("tw:block tw:pt-0.5 tw:pb-1.5 tw:text-xs", MUTED)}>{role}</span><Now tone={tone}>{now}</Now></span><span className="tw:text-end tw:text-sm"><Cell v={week[TODAY]} /><span className={cn("tw:block tw:pt-1 tw:text-xs", MUTED)}>{booked}</span></span></li>)}</ul>
      </CardContent></Card>
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
      <Card className="tw:gap-3"><CardHeader><Title>Time off requests</Title><Act label="View all time off">View all</Act></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{[["Theo Example", "info", "January 22 to 24", "Family visit", "6 appointments to move"], ["Sam Example", "warning", "January 29", "Training", "No appointments"]].map(([n, tint, when, why, effect]) => <li key={n} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3 tw:text-sm"><Face name={n} tint={tint} /><span className="tw:min-w-44 tw:flex-1"><b className="tw:font-semibold">{n}</b><span className="tw:block tw:pt-0.5">{when}</span><span className={cn("tw:block tw:pt-0.5 tw:text-xs", MUTED)}>{why}. {effect}</span></span><span className="tw:flex tw:gap-2"><Button variant="outline" className={H} aria-label={`Decline ${n}, ${when}`}>Decline</Button><Button className={H} aria-label={`Approve ${n}, ${when}`}>Approve</Button></span></li>)}</ul></CardContent></Card>
      <Card className="tw:gap-3"><CardHeader><Title>On call</Title><Act label="Edit on call">Edit</Act></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:p-0">{[["support_agent", "coral", "Tonight", "Maya, 6 PM to 8 AM"], ["event", "info", "Tomorrow", "Theo, 7 PM to 8 AM"], ["weekend", "success", "Weekend", "Nora, all day"]].map(([icon, tint, l, v]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={icon} tint={tint} /><span><b className="tw:font-medium">{l}</b><span className={cn("tw:block tw:pt-0.5 tw:text-xs", MUTED)}>{v}</span></span></li>)}</ul></CardContent></Card>
    </div>
  </Shell>
);

const Rows = ({ rows }) => <dl className="tw:m-0 tw:divide-y tw:divide-border tw:text-sm">{rows.map(([l, v]) => <div key={l} className="tw:flex tw:justify-between tw:gap-4 tw:py-3"><dt className={MUTED}>{l}</dt><dd className="tw:m-0 tw:text-end tw:font-medium">{v}</dd></div>)}</dl>;
const DAY = [["9:00 AM", "Haircut", "Leo Example", "Completed", "success"], ["10:30 AM", "Color and cut", "Priya Example", "Completed", "success"], ["1:00 PM", "Highlights", "Ana Example", "In service", "info"], ["4:00 PM", "Blowout", "Mia Example", "Confirmed", "coral"]];
const Person = () => (
  <Shell current="team" biz={BIZ}>
    <Button variant="ghost" className={cn(H, "tw:-ms-3 tw:self-start tw:px-3")}><Icon name="arrow_back" size="sm" />Stylists</Button>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4">
      <div className="tw:flex tw:items-center tw:gap-4"><Face name="Maya Example" tint="coral" big /><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Maya Example</h1><p className={cn("tw:m-0 tw:pt-1 tw:pb-1.5 tw:text-sm", MUTED)}>Senior stylist</p><Now tone="success">Working until 6 PM</Now></div></div>
      <div className="tw:flex tw:flex-wrap tw:gap-2"><Button variant="outline" className={H}><Icon name="swap_horiz" size="sm" />Hand over work</Button><Button variant="outline" className={H}><Icon name="event_busy" size="sm" />Add time off</Button><Button className={H}>Edit</Button></div>
    </div>
    <Stats rows={[["Booked", "86", "Last 30 days"], ["Completed", "79", "92 percent of booked"], ["No shows", "3", "2 fewer than before"], ["Tasks completed", "24", "1 overdue now"], ["First call back", "12 min", "Typical time"]]} />
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card className="tw:gap-3"><CardHeader><Title>Today</Title><Act>View calendar</Act></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{DAY.map(([at, what, who, state, tint]) => <li key={at} className="tw:flex tw:items-center tw:gap-4 tw:py-3 tw:text-sm"><span className="tw:w-18 tw:shrink-0 tw:tabular-nums">{at}</span><span className="tw:min-w-0 tw:flex-1"><b className="tw:font-semibold">{what}</b><span className={cn("tw:block tw:pt-0.5", MUTED)}>{who}</span></span><Badge className={TINT[tint]}>{state}</Badge></li>)}</ul></CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><Title>Weekly hours</Title><Act label="Edit weekly hours">Edit</Act></CardHeader><CardContent><Rows rows={[["Monday", "9 AM to 6 PM, break 1 to 2 PM"], ["Tuesday", "9 AM to 6 PM, break 1 to 2 PM"], ["Wednesday", "Off"], ["Thursday", "9 AM to 6 PM, break 12 to 1 PM"], ["Friday", "9 AM to 6 PM, break 1 to 2 PM"], ["Saturday", "10 AM to 4 PM"], ["Sunday", "Off"]]} /></CardContent></Card>
      </div>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card className="tw:gap-3"><CardHeader><Title>Details</Title></CardHeader><CardContent><Rows rows={[["Phone", "(555) 555-0118"], ["Email", "maya@example.com"], ["Calendar color", <span key="c" className="tw:inline-flex tw:items-center tw:gap-2"><span aria-hidden="true" className="tw:size-3 tw:rounded-full tw:bg-[var(--zella-live)]" />Coral</span>]]} /></CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><Title>Access</Title><Act label="Change access">Change</Act></CardHeader><CardContent><Rows rows={[["Sign in", "Active"], ["Role", "Manager"], ["Urgent texts", "On"]]} /></CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><Title>Time off</Title></CardHeader><CardContent><ul className="tw:m-0 tw:list-none tw:p-0">{[["beach_access", "coral", "February 8 to 12", "Vacation"], ["school", "info", "March 3", "Training"]].map(([icon, tint, l, v]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={icon} tint={tint} /><span><b className="tw:font-medium">{l}</b><span className={cn("tw:block tw:pt-0.5 tw:text-xs", MUTED)}>{v}</span></span></li>)}</ul></CardContent></Card>
      </div>
    </div>
  </Shell>
);
export const STAFF_PAGE = { "staff-page": Page, "staff-person": Person };
