// Mock-up only (owner, 22 Dec 2026): the business CRM's base in the shadcn UI Kit, so every CRM page is built on it.
// The owner asked that the industry CRMs follow the kit's own industry templates (Real Estate, the POS app's Tables,
// the CRM dashboard). /dev/mockups/crmb-*:
//   crmb-home-salon         Home for a salon: clients and appointments (kit CRM dashboard layout)
//   crmb-home-plumbing      Home for a plumber: customers and jobs, with today's jobs board
//   crmb-home-realestate    Home for a real estate office: buyers and viewings (kit Real Estate dashboard layout)
//   crmb-home-restaurant    Home for a restaurant: guests and tables (kit POS Tables layout)
//   crmb-list-salon         the Clients list (kit Listings table layout)
//   crmb-list-plumbing      the Customers list, the same page in a plumber's words
//   crmb-detail-salon       one client (kit Detail page layout: back, breadcrumb, actions, main card, side card)
//   crmb-listings           a real estate office's own records, Listings (kit Listings)
//   crmb-home-empty, crmb-home-loading, crmb-list-empty, crmb-list-loading   empty and loading states
// The shell is the real AppShell (shadcn sidebar) and the menu is the real CRM menu configuration (navConfig.js), so a
// page shows only when the industry has the module, the business has it on and the person's role allows it (BIZ-10).
// Static example data only (made up names, numbers on the 555 range); nothing here reads or writes the server.
import { Area, AreaChart, CartesianGrid, XAxis } from "recharts";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { ChartContainer, ChartTooltip, ChartTooltipContent } from "@/components/ui/chart";
import { Empty, EmptyContent, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty";
import { Input } from "@/components/ui/input";
import { Progress } from "@/components/ui/progress";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { AppShell } from "@/components/zv/AppShell.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { SidebarBrand } from "@/navigation/SidebarBrand";
import { buildNavigation } from "@/navigation/navConfig.js";

// Four example businesses. The words come from the industry configuration (industry nouns in zellaVoice.js, terms
// in the workspace); the modules and capabilities decide the menu.
const BIZ = {
  salon: {
    name: "Example Salon", plan: "Nova", industry: "Beauty salon", owner: "Maya Example",
    words: { customer: "Client", customers: "Clients", appointment: "Appointment", appointments: "Appointments", staff_plural: "Stylists" },
    modules: ["calendar", "calls", "ai-receptionist", "automations"], caps: { scheduling: { enabled: true }, checkins: { enabled: true }, waitlist: { enabled: true }, tables: { enabled: false }, dispatch: { enabled: false }, money: { enabled: false } },
    records: [], operationsLabel: null,
  },
  plumbing: {
    name: "Example Pipe Pros", plan: "Apex", industry: "Plumbing", owner: "Sam Example",
    words: { customer: "Customer", customers: "Customers", appointment: "Job", appointments: "Jobs", staff_plural: "Technicians" },
    modules: ["calendar", "calls", "ai-receptionist", "automations"], caps: { scheduling: { enabled: true }, checkins: { enabled: false }, waitlist: { enabled: false }, tables: { enabled: false }, dispatch: { enabled: true }, money: { enabled: true } },
    records: [{ key: "estimates", plural: "Estimates", icon: "request_quote", enabled: true }], operationsLabel: "Field work",
  },
  realestate: {
    name: "Example Realty", plan: "Apex", industry: "Real estate", owner: "Jordan Example",
    words: { customer: "Buyer", customers: "Buyers", appointment: "Viewing", appointments: "Viewings", staff_plural: "Agents" },
    modules: ["calendar", "calls", "ai-receptionist", "automations"], caps: { scheduling: { enabled: true }, checkins: { enabled: false }, waitlist: { enabled: false }, tables: { enabled: false }, dispatch: { enabled: false }, money: { enabled: false } },
    records: [{ key: "listings", plural: "Listings", icon: "home_work", enabled: true }, { key: "offers", plural: "Offers", icon: "handshake", enabled: true }],
    operationsLabel: "Property",
  },
  restaurant: {
    name: "Example Bistro", plan: "Nova", industry: "Restaurant", owner: "Riley Example",
    words: { customer: "Guest", customers: "Guests", appointment: "Reservation", appointments: "Reservations", staff_plural: "Restaurant staff" },
    modules: ["calendar", "calls", "ai-receptionist", "automations"], caps: { scheduling: { enabled: true }, checkins: { enabled: false }, waitlist: { enabled: true }, tables: { enabled: true }, dispatch: { enabled: false }, money: { enabled: false } },
    records: [{ key: "events", plural: "Events and catering", icon: "celebration", enabled: true }], operationsLabel: "Restaurant operations",
  },
};

const term = (b) => (k) => b.words[k] || ({ staff: "Staff member", services: "Services", service: "Service" })[k] || k;

// The real CRM menu for this business and an owner, in the AppShell's shape.
function crmNav(b) {
  const groups = buildNavigation({
    role: "owner", modules: new Set(b.modules), recordTypes: b.records, operationsLabel: b.operationsLabel,
    configured: true, capabilities: b.caps,
  }, term(b));
  const open = (i) => ({
    id: i.id, label: i.label, icon: i.icon, href: "#",
    badge: i.badge === "attention" ? "3" : undefined,
    children: i.children?.map((c) => ({ id: c.id, label: c.label, href: "#" })),
  });
  return groups.map((g) => ({ label: g.label, items: g.items.map(open) })).map((g) => ({
    ...g, items: g.items.map((i) => (i.id === "today" ? { ...i, label: "Home", icon: "home" } : i)),
  }));
}

function Brand({ b }) {
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-3 tw:px-2 tw:pt-3">
      <SidebarBrand caption={`${b.industry} CRM`} />
      <button type="button" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-3 tw:text-left" aria-label={`${b.name}, ${b.plan} plan. Switch business`}>
        <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-primary tw:font-semibold tw:text-primary-foreground">{b.name.split(" ")[1][0]}</span>
        <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col">
          <span className="tw:truncate tw:font-semibold">{b.name}</span>
          <span className="tw:truncate tw:text-sm tw:text-muted-foreground">{b.plan} plan</span>
        </span>
        <Icon name="unfold_more" size="sm" className="tw:text-muted-foreground" />
      </button>
    </div>
  );
}

function Footer({ b }) {
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:p-3">
      <div className="tw:flex tw:items-center tw:gap-2 tw:text-sm">
        <span aria-hidden="true" className="tw:size-2.5 tw:rounded-full tw:bg-[var(--zella-success)]" />
        <span className="tw:font-semibold">Ava is answering</span>
      </div>
      <div className="tw:flex tw:items-center tw:gap-3">
        <Avatar className="tw:size-9"><AvatarFallback>{b.owner[0]}E</AvatarFallback></Avatar>
        <span className="tw:flex tw:min-w-0 tw:flex-col">
          <span className="tw:truncate tw:text-sm tw:font-semibold">{b.owner}</span>
          <span className="tw:truncate tw:text-sm tw:text-muted-foreground">Owner</span>
        </span>
      </div>
    </div>
  );
}

function TopBar({ b, crumbs }) {
  const people = b.words.customers.toLowerCase();
  return (
    <div className="zv tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
      <nav aria-label="Breadcrumb" className="tw:flex tw:min-w-0 tw:flex-wrap tw:items-center tw:gap-2">
        {crumbs.map((c, i) => (
          <span key={c} className={`tw:items-center tw:gap-2 ${i && i < crumbs.length - 1 ? "tw:hidden tw:md:flex" : "tw:flex"}`}>
            {i ? <Icon name="chevron_right" size="sm" className="tw:text-muted-foreground" /> : null}
            <span className={i === crumbs.length - 1 ? "tw:font-semibold" : "tw:text-muted-foreground"} aria-current={i === crumbs.length - 1 ? "page" : undefined}>{c}</span>
          </span>
        ))}
      </nav>
      <div className="tw:flex tw:items-center tw:gap-2">
        <label className="tw:hidden tw:h-[var(--zella-tap-min)] tw:w-72 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-card tw:px-3 tw:text-muted-foreground tw:lg:flex">
          <Icon name="search" size="sm" />
          <input aria-label={`Search ${people}, calls and messages`} placeholder={`Search ${people}, calls, messages`} className="tw:min-w-0 tw:flex-1 tw:bg-transparent tw:text-foreground tw:outline-none" />
          <kbd className="tw:rounded-md tw:border tw:border-border tw:px-1.5 tw:text-xs">⌘K</kbd>
        </label>
        <Button variant="outline" size="icon" className="tw:size-11 tw:lg:hidden" aria-label="Search"><Icon name="search" size="sm" /></Button>
        <Button variant="outline" size="icon" className="tw:size-11" aria-label="Notifications, 2 new"><Icon name="notifications" size="sm" /></Button>
        <Button variant="outline" size="icon" className="tw:size-11" aria-label="Help"><Icon name="help" size="sm" /></Button>
      </div>
    </div>
  );
}

function Shell({ b, current, crumbs, children }) {
  return (
    <div className="owner-app">
      <AppShell nav={crmNav(b)} current={current} brand={<Brand b={b} />} footer={<Footer b={b} />} header={<TopBar b={b} crumbs={crumbs} />}>
        <div className="zv tw:mx-auto tw:flex tw:max-w-[1240px] tw:flex-col tw:gap-6">{children}</div>
      </AppShell>
    </div>
  );
}

// The page title row, as the kit puts it: title on the left, the date range and the page's main button on the right.
function PageTitle({ title, sub, children }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
      <div>
        <h1 className="tw:text-2xl tw:font-semibold">{title}</h1>
        {sub ? <p className="tw:text-sm tw:text-muted-foreground">{sub}</p> : null}
      </div>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">{children}</div>
    </div>
  );
}

// One figure card, the kit's "Active Leads 120, +12% vs last month".
function Stat({ label, value, change, up = true, icon }) {
  return (
    <Card className="tw:gap-3 tw:py-5">
      <CardHeader className="tw:px-5">
        <CardDescription>{label}</CardDescription>
        <CardAction><Icon name={icon} size="sm" className="tw:text-muted-foreground" /></CardAction>
        <CardTitle className="tw:text-3xl tw:font-semibold tw:tabular-nums">{value}</CardTitle>
      </CardHeader>
      {change ? (
        <CardContent className="tw:px-5 tw:text-sm tw:text-muted-foreground">
          <span className={up ? "tw:text-[var(--zella-success)]" : "tw:text-[var(--zella-danger)]"}>{change}</span> vs last week
        </CardContent>
      ) : null}
    </Card>
  );
}

// The place the "Finish setting up" checklist goes once that is approved (claude/finish-setup-mockup).
function FinishSlot() {
  return (
    <div className="tw:flex tw:min-h-20 tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:px-5 tw:py-4 tw:text-sm tw:text-muted-foreground">
      <span><span className="tw:font-semibold tw:text-foreground">Finish setting up, 2 of 5 done.</span> The checklist card sits here until setup is complete.</span>
      <Button variant="outline">Continue setup</Button>
    </div>
  );
}

const WEEK = [
  { d: "Mon", answered: 18, missed: 2 }, { d: "Tue", answered: 22, missed: 1 }, { d: "Wed", answered: 19, missed: 3 },
  { d: "Thu", answered: 27, missed: 1 }, { d: "Fri", answered: 31, missed: 2 }, { d: "Sat", answered: 24, missed: 0 }, { d: "Sun", answered: 9, missed: 1 },
];
const CHART = { answered: { label: "Answered by Ava", color: "var(--primary)" }, missed: { label: "Missed", color: "var(--zella-border-strong)" } };

function CallsCard() {
  return (
    <Card className="tw:h-full">
      <CardHeader>
        <CardTitle>Calls this week</CardTitle>
        <CardDescription>Answered by Ava and missed, by day</CardDescription>
        <CardAction>
          <Tabs defaultValue="w"><TabsList><TabsTrigger value="w">Week</TabsTrigger><TabsTrigger value="m">Month</TabsTrigger></TabsList></Tabs>
        </CardAction>
      </CardHeader>
      <CardContent>
        <ChartContainer config={CHART} className="tw:aspect-auto tw:h-56 tw:w-full" aria-hidden="true">
          <AreaChart data={WEEK} margin={{ left: 4, right: 4, top: 8 }}>
            <CartesianGrid vertical={false} strokeDasharray="3 3" />
            <XAxis dataKey="d" tickLine={false} axisLine={false} tickMargin={8} />
            <ChartTooltip cursor={false} content={<ChartTooltipContent />} />
            <Area dataKey="answered" type="monotone" fill="var(--color-answered)" fillOpacity={0.15} stroke="var(--color-answered)" strokeWidth={2} isAnimationActive={false} />
            <Area dataKey="missed" type="monotone" fill="var(--color-missed)" fillOpacity={0.1} stroke="var(--color-missed)" strokeWidth={2} isAnimationActive={false} />
          </AreaChart>
        </ChartContainer>
        <p className="tw:sr-only">150 calls answered by Ava and 10 missed this week.</p>
      </CardContent>
    </Card>
  );
}

// "Needs you now", the kit's Tasks card: what a person must act on (REQ-CRM-01).
function NeedsYou({ items }) {
  return (
    <Card className="tw:h-full">
      <CardHeader>
        <CardTitle>Needs you now</CardTitle>
        <CardDescription>Calls and messages a person should handle</CardDescription>
        <CardAction><Button variant="outline">Open all</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
        {items.map(([title, note, tone, when]) => (
          <div key={title} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:justify-between tw:gap-3 tw:py-3">
            <div className="tw:min-w-0">
              <p className="tw:font-medium">{title}</p>
              <p className="tw:text-sm tw:text-muted-foreground">{note}</p>
            </div>
            <div className="tw:flex tw:shrink-0 tw:flex-col tw:items-end tw:gap-1">
              <StatusBadge tone={tone}>{tone === "danger" ? "Urgent" : tone === "warning" ? "Due soon" : "Open"}</StatusBadge>
              <span className="tw:text-xs tw:text-muted-foreground">{when}</span>
            </div>
          </div>
        ))}
      </CardContent>
    </Card>
  );
}

function AvaCard() {
  return (
    <Card className="tw:h-full">
      <CardHeader>
        <CardTitle>Ava, your receptionist</CardTitle>
        <CardDescription>Answering on (555) 555 0142</CardDescription>
        <CardAction><StatusBadge tone="success">Online</StatusBadge></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        <div>
          <div className="tw:mb-2 tw:flex tw:justify-between tw:text-sm"><span>Minutes used this month</span><span className="tw:tabular-nums">312 of 500</span></div>
          <Progress value={62} aria-label="312 of 500 minutes used" />
        </div>
        <dl className="tw:grid tw:grid-cols-2 tw:gap-3 tw:text-sm">
          <div><dt className="tw:text-muted-foreground">Voice</dt><dd className="tw:font-medium">Katie</dd></div>
          <div><dt className="tw:text-muted-foreground">Answered without help</dt><dd className="tw:font-medium">91%</dd></div>
          <div><dt className="tw:text-muted-foreground">Questions she couldn't answer</dt><dd className="tw:font-medium">2 to review</dd></div>
          <div><dt className="tw:text-muted-foreground">Hours</dt><dd className="tw:font-medium">Open now until 7:00 PM</dd></div>
        </dl>
        <Button variant="outline" className="tw:w-full">Teach Ava</Button>
      </CardContent>
    </Card>
  );
}

function Activity({ rows }) {
  return (
    <Card className="tw:h-full">
      <CardHeader><CardTitle>Recent activity</CardTitle><CardDescription>Everything Ava and your team did today</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {rows.map(([icon, text, when]) => (
          <div key={text} className="tw:flex tw:items-start tw:gap-3">
            <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name={icon} size="sm" /></span>
            <div className="tw:min-w-0 tw:flex-1"><p className="tw:text-sm">{text}</p><p className="tw:text-xs tw:text-muted-foreground">{when}</p></div>
          </div>
        ))}
      </CardContent>
    </Card>
  );
}

function TodayTable({ title, desc, head, rows }) {
  return (
    <Card>
      <CardHeader><CardTitle>{title}</CardTitle><CardDescription>{desc}</CardDescription><CardAction><Button variant="outline">Open calendar</Button></CardAction></CardHeader>
      <CardContent className="tw:px-0">
        <Table>
          <TableHeader><TableRow>{head.map((h, i) => <TableHead key={h} className={i === 0 ? "tw:ps-6" : i === head.length - 1 ? "tw:pe-6 tw:text-right" : "tw:hidden tw:md:table-cell"}>{h}</TableHead>)}</TableRow></TableHeader>
          <TableBody>
            {rows.map((r) => (
              <TableRow key={r[0] + r[1]}>
                <TableCell className="tw:ps-6 tw:font-medium tw:tabular-nums">{r[0]}<span className="tw:block tw:font-normal tw:text-muted-foreground tw:md:hidden">{r[1]}</span></TableCell>
                <TableCell className="tw:hidden tw:md:table-cell">{r[1]}</TableCell>
                <TableCell className="tw:hidden tw:md:table-cell tw:text-muted-foreground">{r[2]}</TableCell>
                <TableCell className="tw:pe-6 tw:text-right"><StatusBadge tone={r[4]}>{r[3]}</StatusBadge></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </CardContent>
    </Card>
  );
}

function DateRange() {
  return <Button variant="outline"><Icon name="calendar_today" size="sm" />Today, Dec 22</Button>;
}

// Home: the base page (REQ-CRM-01, Today). Same frame for every industry; the figures and the lower cards come
// from the industry's words and capabilities.
function Home({ b, kind }) {
  const C = b.words.customers, A = b.words.appointments.toLowerCase();
  const needs = [
    ["Caller asked for a person", `${b.words.customer} wants to talk about a refund. Ava took a message.`, "danger", "12 minutes ago"],
    ["Callback due at 2:30 PM", `New ${b.words.customer.toLowerCase()} asked about prices and wants a call back.`, "warning", "Due in 25 minutes"],
    ["Reply waiting", "Text: \"Can I move my time to Friday?\"", "info", "1 hour ago"],
  ];
  const activity = [
    ["call", `Ava booked ${/^[aeiou]/i.test(b.words.appointment) ? "an" : "a"} ${b.words.appointment.toLowerCase()} for Ana Example, Thursday 10:00 AM`, "9 minutes ago"],
    ["sms", "Reminder text sent to 6 people for tomorrow", "40 minutes ago"],
    ["person_add", "New lead from your website form: Leo Example", "1 hour ago"],
    ["task_alt", "Maya marked a callback done", "2 hours ago"],
  ];
  return (
    <>
      <PageTitle title="Home" sub={`Monday, December 22 at ${b.name}`}><DateRange /><Button><Icon name="add" size="sm" />{kind === "realestate" ? "Book a viewing" : kind === "restaurant" ? "Add a reservation" : `Book ${/^[aeiou]/i.test(b.words.appointment) ? "an" : "a"} ${b.words.appointment.toLowerCase()}`}</Button></PageTitle>
      <FinishSlot />
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-5">
        <Stat label="Calls answered by Ava" value="24" change="+8%" icon="call" />
        <Stat label="Missed calls" value="2" change="+1" up={false} icon="phone_missed" />
        <Stat label={`${b.words.appointments} booked`} value="9" change="+12%" icon="event_available" />
        <Stat label="Messages waiting" value="3" icon="sms" />
        <Stat label="Tasks due today" value="5" icon="task_alt" />
      </div>
      {kind === "restaurant" ? <TablesCard /> : null}
      {kind === "realestate" ? <RealEstateRow /> : null}
      <div className="tw:grid tw:gap-4 tw:xl:grid-cols-3">
        <div className="tw:xl:col-span-2"><CallsCard /></div>
        <AvaCard />
      </div>
      <div className="tw:grid tw:gap-4 tw:xl:grid-cols-3">
        <NeedsYou items={needs} />
        <div className="tw:xl:col-span-2">
          {kind === "plumbing" ? (
            <TodayTable title="Today's jobs" desc="Where each technician is" head={["Time", "Customer", "Technician", "Status"]}
              rows={[["8:00 AM", "Ana Example, leaking water heater", "Chris", "Finished", "success"], ["10:30 AM", "Ben Example, blocked drain", "Chris", "On site", "info"], ["1:00 PM", "Cara Example, new faucet", "Dee", "On the way", "warning"], ["3:30 PM", "Dan Example, estimate", "Dee", "Scheduled", "neutral"]]} />
          ) : kind === "realestate" ? (
            <TodayTable title="Today's viewings" desc="Booked by Ava and your agents" head={["Time", "Buyer", "Listing", "Status"]}
              rows={[["11:00 AM", "Ana Example", "12 Oak Lane", "Confirmed", "success"], ["2:00 PM", "Ben Example", "48 River Road", "Confirmed", "success"], ["4:30 PM", "Cara Example", "7 Hill Court", "Requested", "warning"]]} />
          ) : kind === "restaurant" ? (
            <TodayTable title="Tonight's reservations" desc="Booked by Ava and your restaurant staff" head={["Time", "Guest", "Table", "Status"]}
              rows={[["6:00 PM", "Ana Example, party of 4", "Table 3", "Confirmed", "success"], ["6:30 PM", "Ben Example, party of 2", "Table 2", "Seated", "info"], ["7:00 PM", "Cara Example, party of 6", "Tables 4 and 5", "Requested", "warning"], ["8:15 PM", "Dan Example, party of 2", "Table 1", "Confirmed", "success"]]} />
          ) : (
            <TodayTable title={`Today's ${A}`} desc={`Booked by Ava and your ${b.words.staff_plural.toLowerCase()}`} head={["Time", C.slice(0, -1), "With", "Status"]}
              rows={[["9:00 AM", "Ana Example, cut and color", "Maya", "Checked in", "success"], ["11:30 AM", "Ben Example, beard trim", "Theo", "Confirmed", "success"], ["2:00 PM", "Cara Example, highlights", "Maya", "Requested", "warning"], ["4:00 PM", "Dan Example, cut", "Theo", "Confirmed", "success"]]} />
          )}
        </div>
      </div>
      <Activity rows={activity} />
    </>
  );
}

// Real estate: the kit Real Estate dashboard's featured listing and deals cards under the figures.
function RealEstateRow() {
  return (
    <div className="tw:grid tw:gap-4 tw:xl:grid-cols-3">
      <Card className="tw:xl:col-span-2">
        <CardHeader><CardTitle>12 Oak Lane</CardTitle><CardDescription>House for sale, the listing buyers ask Ava about most</CardDescription><CardAction><Button variant="outline">Open listing</Button></CardAction></CardHeader>
        <CardContent className="tw:grid tw:grid-cols-3 tw:gap-4">
          {[["Calls about it", "38"], ["Viewings booked", "11"], ["Offers", "2"]].map(([l, v]) => (
            <div key={l} className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-4"><p className="tw:text-sm tw:text-muted-foreground">{l}</p><p className="tw:text-2xl tw:font-semibold tw:tabular-nums">{v}</p></div>
          ))}
        </CardContent>
      </Card>
      <Card>
        <CardHeader><CardTitle>Offers</CardTitle><CardAction><span className="tw:text-sm tw:text-muted-foreground">24% accepted</span></CardAction></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          <Progress value={24} aria-label="24% of offers accepted" />
          <div className="tw:flex tw:justify-between"><span><span className="tw:block tw:text-sm tw:text-muted-foreground">Accepted</span><span className="tw:text-2xl tw:font-semibold">4</span></span><span className="tw:text-right"><span className="tw:block tw:text-sm tw:text-muted-foreground">In progress</span><span className="tw:text-2xl tw:font-semibold">13</span></span></div>
        </CardContent>
      </Card>
    </div>
  );
}

// Restaurant: the kit POS app's Tables grid, by area.
function TablesCard() {
  const tables = [["Table 1", "Main room", "Free", "success"], ["Table 2", "Patio", "Seated", "info"], ["Table 3", "Main room", "Reserved 7:00 PM", "warning"], ["Table 4", "Patio", "Free", "success"], ["Table 5", "Bar", "Needs clearing", "danger"], ["Table 6", "Main room", "Seated", "info"]];
  return (
    <Card>
      <CardHeader><CardTitle>Tables right now</CardTitle><CardDescription>Ava books real tables, not just seats</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-3 tw:sm:grid-cols-2 tw:xl:grid-cols-3">
        <Tabs defaultValue="all" className="tw:max-w-full tw:overflow-x-auto tw:sm:col-span-2 tw:xl:col-span-3"><TabsList><TabsTrigger value="all">All</TabsTrigger><TabsTrigger value="main">Main room</TabsTrigger><TabsTrigger value="patio">Patio</TabsTrigger><TabsTrigger value="bar">Bar</TabsTrigger></TabsList></Tabs>
        {tables.map(([n, area, s, tone]) => (
          <button key={n} type="button" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4 tw:text-left">
            <span aria-hidden="true" className="tw:grid tw:size-10 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-secondary"><Icon name="table_restaurant" size="sm" /></span>
            <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{n}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{area}</span></span>
            <StatusBadge tone={tone}>{s}</StatusBadge>
          </button>
        ))}
      </CardContent>
    </Card>
  );
}

// The list page every list reuses (kit Listings): search, Filters, status tabs, a table with a row menu, paging.
const PEOPLE = [
  ["Ana Example", "an•••@example.com", "Dec 18", "Thu, Dec 25 at 10:00 AM", "Regular", "success", "Phone call"],
  ["Ben Example", "be•••@example.com", "Dec 12", "None booked", "Active", "info", "Website form"],
  ["Cara Example", "ca•••@example.com", "Nov 30", "Mon, Dec 29 at 2:00 PM", "New", "warning", "Phone call"],
  ["Dan Example", "da•••@example.com", "Oct 2", "None booked", "Not seen lately", "neutral", "Referral"],
  ["Eve Example", "ev•••@example.com", "Dec 20", "Sat, Dec 27 at 11:30 AM", "Regular", "success", "Text"],
];

function ListPage({ b, state }) {
  const C = b.words.customers, one = b.words.customer.toLowerCase();
  return (
    <>
      <PageTitle title={C} sub={`${state === "empty" ? "No" : "248"} ${C.toLowerCase()}`}>
        <Button variant="outline"><Icon name="upload" size="sm" />Import</Button>
        <Button><Icon name="add" size="sm" />Add {one}</Button>
      </PageTitle>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:border-b tw:border-border tw:p-4">
          <label className="tw:flex tw:h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-3 tw:sm:max-w-80">
            <Icon name="search" size="sm" className="tw:text-muted-foreground" />
            <Input aria-label={`Search ${C.toLowerCase()}`} placeholder="Search name, email or phone" className="tw:h-auto tw:border-0 tw:p-0 tw:shadow-none tw:focus-visible:ring-0" />
          </label>
          <Button variant="outline" className="tw:h-11"><Icon name="filter_list" size="sm" />Filters</Button>
          <Tabs defaultValue="all" className="tw:w-full tw:overflow-x-auto tw:md:ms-auto tw:md:w-auto"><TabsList><TabsTrigger value="all">All</TabsTrigger><TabsTrigger value="new">New</TabsTrigger><TabsTrigger value="regular">Regulars</TabsTrigger><TabsTrigger value="away">Not seen lately</TabsTrigger></TabsList></Tabs>
        </div>
        {state === "loading" ? (
          <div className="tw:flex tw:flex-col tw:gap-4 tw:p-6" role="status" aria-label={`Loading ${C.toLowerCase()}`}>
            {[0, 1, 2, 3, 4].map((i) => <div key={i} className="tw:flex tw:items-center tw:gap-3"><Skeleton className="tw:size-10 tw:rounded-full" /><Skeleton className="tw:h-4 tw:flex-1" /><Skeleton className="tw:h-4 tw:w-24" /><Skeleton className="tw:h-6 tw:w-20" /></div>)}
          </div>
        ) : state === "empty" ? (
          <Empty className="tw:py-16">
            <EmptyHeader>
              <EmptyMedia variant="icon"><Icon name="group" /></EmptyMedia>
              <EmptyTitle>No {C.toLowerCase()} yet</EmptyTitle>
              <EmptyDescription>Every person who calls, texts or fills in your form appears here. Ava adds them for you, or you can add or import them.</EmptyDescription>
            </EmptyHeader>
            <EmptyContent className="tw:flex-row tw:justify-center tw:gap-2"><Button><Icon name="add" size="sm" />Add {one}</Button><Button variant="outline">Import a list</Button></EmptyContent>
          </Empty>
        ) : (
          <>
            <Table>
              <TableHeader><TableRow>
                <TableHead className="tw:ps-4">{b.words.customer}</TableHead>
                <TableHead className="tw:hidden tw:md:table-cell">Last {b.words.appointment.toLowerCase()}</TableHead>
                <TableHead className="tw:hidden tw:lg:table-cell">Next {b.words.appointment.toLowerCase()}</TableHead>
                <TableHead className="tw:hidden tw:xl:table-cell">First came from</TableHead>
                <TableHead>Status</TableHead>
                <TableHead className="tw:pe-4 tw:text-right"><span className="tw:sr-only">Actions</span></TableHead>
              </TableRow></TableHeader>
              <TableBody>
                {PEOPLE.map(([n, e, last, next, s, tone, src]) => (
                  <TableRow key={n}>
                    <TableCell className="tw:ps-4">
                      <span className="tw:flex tw:items-center tw:gap-3">
                        <Avatar className="tw:size-10"><AvatarFallback>{n[0]}E</AvatarFallback></Avatar>
                        <span className="tw:min-w-0"><span className="tw:block tw:font-medium">{n}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{e}</span><span className="tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">Last {b.words.appointment.toLowerCase()} {last}</span></span>
                      </span>
                    </TableCell>
                    <TableCell className="tw:hidden tw:md:table-cell">{last}</TableCell>
                    <TableCell className="tw:hidden tw:lg:table-cell">{next}</TableCell>
                    <TableCell className="tw:hidden tw:xl:table-cell tw:text-muted-foreground">{src}</TableCell>
                    <TableCell><StatusBadge tone={tone}>{s}</StatusBadge></TableCell>
                    <TableCell className="tw:pe-4 tw:text-right"><Button variant="ghost" size="icon" className="tw:size-11" aria-label={`More for ${n}`}><Icon name="more_horiz" size="sm" /></Button></TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
            <div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:p-4 tw:text-sm tw:text-muted-foreground">
              <span>Showing 1 to 5 of 248</span>
              <span className="tw:flex tw:gap-2"><Button variant="outline" className="tw:h-11" disabled>Previous</Button><Button variant="outline" className="tw:h-11">Next</Button></span>
            </div>
          </>
        )}
      </Card>
    </>
  );
}

// One person (kit Detail page): back and breadcrumb, actions on the right, the main card with figures and tabs, and a
// side card with the contact details (the only place the phone number shows), consent and Ava's notes.
function DetailPage({ b }) {
  const one = b.words.customer, A = b.words.appointment;
  const timeline = [
    ["call", "Call answered by Ava", `Asked to move Thursday's ${A.toLowerCase()} to Friday. Ava offered 10:00 AM and 2:00 PM.`, "Today, 9:41 AM"],
    ["sms", "Text sent", "Reminder for Thursday at 10:00 AM.", "Yesterday, 6:00 PM"],
    ["event_available", `${A} booked`, "Cut and color with Maya, Thursday Dec 25 at 10:00 AM, booked by Ava.", "Dec 18, 3:12 PM"],
    ["sticky_note_2", "Note by Maya", "Prefers a quiet chair near the window.", "Dec 18, 4:00 PM"],
    ["block", "Automation skipped", "Review request not sent: she asked for no marketing texts.", "Dec 12, 6:00 PM"],
  ];
  return (
    <>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <div className="tw:flex tw:items-center tw:gap-3">
          <Button variant="outline" size="icon" className="tw:size-11" aria-label={`Back to ${b.words.customers}`}><Icon name="arrow_back" size="sm" /></Button>
          <div className="tw:flex tw:items-center tw:gap-3">
            <Avatar className="tw:size-12"><AvatarFallback>AE</AvatarFallback></Avatar>
            <div><h1 className="tw:text-2xl tw:font-semibold">Ana Example</h1><p className="tw:text-sm tw:text-muted-foreground">{one} since March 2025</p></div>
          </div>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button variant="outline"><Icon name="edit" size="sm" />Edit</Button>
          <Button variant="outline"><Icon name="sms" size="sm" />Message</Button>
          <Button><Icon name="add" size="sm" />Book {/^[aeiou]/i.test(A) ? "an" : "a"} {A.toLowerCase()}</Button>
        </div>
      </div>
      <div className="tw:grid tw:gap-4 tw:xl:grid-cols-3">
        <div className="tw:flex tw:flex-col tw:gap-4 tw:xl:col-span-2">
          <Card>
            <CardContent className="tw:flex tw:flex-col tw:gap-4">
              <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone="success">Regular</StatusBadge><StatusBadge>Prefers texts</StatusBadge><StatusBadge tone="warning">No marketing</StatusBadge></div>
              <div className="tw:grid tw:grid-cols-2 tw:gap-px tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-border tw:sm:grid-cols-4">
                {[["14", `${b.words.appointments}`], ["$1,240", "Spent"], ["0", "No shows"], ["Thu, Dec 25", `Next ${A.toLowerCase()}`]].map(([v, l]) => (
                  <div key={l} className="tw:flex tw:flex-col tw:items-center tw:gap-1 tw:bg-card tw:p-4 tw:text-center"><span className="tw:text-xl tw:font-semibold tw:tabular-nums">{v}</span><span className="tw:text-sm tw:text-muted-foreground">{l}</span></div>
                ))}
              </div>
            </CardContent>
          </Card>
          <Card>
            <CardHeader>
              <CardTitle>Timeline</CardTitle>
              <CardDescription>Every call, message, {A.toLowerCase()} and note</CardDescription>
            </CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-5">
              <Tabs defaultValue="all" className="tw:max-w-full tw:overflow-x-auto"><TabsList><TabsTrigger value="all">All</TabsTrigger><TabsTrigger value="calls">Calls</TabsTrigger><TabsTrigger value="msg">Messages</TabsTrigger><TabsTrigger value="notes">Notes</TabsTrigger></TabsList></Tabs>
              {timeline.map(([icon, t, note, when]) => (
                <div key={t + when} className="tw:flex tw:gap-3">
                  <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name={icon} size="sm" /></span>
                  <div className="tw:min-w-0 tw:flex-1"><div className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2"><p className="tw:font-medium">{t}</p><span className="tw:text-sm tw:text-muted-foreground">{when}</span></div><p className="tw:text-sm tw:text-muted-foreground">{note}</p></div>
                </div>
              ))}
            </CardContent>
          </Card>
        </div>
        <div className="tw:flex tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><CardTitle>Contact</CardTitle><CardAction><Button variant="ghost" size="icon" className="tw:size-11" aria-label="Edit contact"><Icon name="edit" size="sm" /></Button></CardAction></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
              <p className="tw:flex tw:items-center tw:gap-2"><Icon name="call" size="sm" className="tw:text-muted-foreground" />(555) 555 0101</p>
              <p className="tw:flex tw:items-center tw:gap-2"><Icon name="mail" size="sm" className="tw:text-muted-foreground" />ana@example.com</p>
              <p className="tw:flex tw:items-center tw:gap-2"><Icon name="schedule" size="sm" className="tw:text-muted-foreground" />Eastern Time (New York)</p>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle>Consent</CardTitle><CardDescription>What she agreed to receive</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
              {[["Reminder texts", "Yes", "success"], ["Marketing texts", "No", "neutral"], ["Emails", "Yes", "success"], ["Call recording", "Told at the start of calls", "info"]].map(([l, v, t]) => (
                <div key={l} className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span>{l}</span><StatusBadge tone={t}>{v}</StatusBadge></div>
              ))}
            </CardContent>
          </Card>
          <Card>
            <CardHeader><CardTitle>Ava's summary</CardTitle><CardDescription>From her last 3 calls</CardDescription></CardHeader>
            <CardContent className="tw:text-sm">Books every 6 weeks with Maya. Usually asks to move Thursday times to Friday. Paid on time every visit.</CardContent>
          </Card>
        </div>
      </div>
    </>
  );
}

// A real estate office's own records (Business operations, REQ-CRM-11), laid out like the kit's Listings.
function ListingsPage() {
  const rows = [["12 Oak Lane", "House, 4 beds", "For sale", "info", "$659,000", 70, "11 viewings"], ["48 River Road", "Condo, 2 beds", "For rent", "success", "$2,400 a month", 44, "6 viewings"], ["7 Hill Court", "House, 3 beds", "Offer accepted", "warning", "$512,000", 90, "14 viewings"], ["3 Park Place", "Townhouse, 3 beds", "Coming soon", "neutral", "$598,000", 10, "No viewings yet"]];
  return (
    <>
      <PageTitle title="Listings" sub="Property / Listings"><Button><Icon name="add" size="sm" />Add listing</Button></PageTitle>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:border-b tw:border-border tw:p-4">
          <label className="tw:flex tw:h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:px-3 tw:sm:max-w-80"><Icon name="search" size="sm" className="tw:text-muted-foreground" /><Input aria-label="Search listings" placeholder="Search address" className="tw:h-auto tw:border-0 tw:p-0 tw:shadow-none tw:focus-visible:ring-0" /></label>
          <Button variant="outline" className="tw:h-11"><Icon name="filter_list" size="sm" />Filters</Button>
        </div>
        <Table>
          <TableHeader><TableRow><TableHead className="tw:ps-4">Listing</TableHead><TableHead>Status</TableHead><TableHead className="tw:hidden tw:md:table-cell">Price</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Buyer interest</TableHead><TableHead className="tw:pe-4 tw:text-right"><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
          <TableBody>
            {rows.map(([a, k, s, tone, p, pct, v]) => (
              <TableRow key={a}>
                <TableCell className="tw:ps-4"><span className="tw:flex tw:items-center tw:gap-3"><span aria-hidden="true" className="tw:grid tw:size-12 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-secondary"><Icon name="home_work" size="sm" /></span><span><span className="tw:block tw:font-medium">{a}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{k}</span></span></span></TableCell>
                <TableCell><StatusBadge tone={tone}>{s}</StatusBadge></TableCell>
                <TableCell className="tw:hidden tw:md:table-cell tw:tabular-nums">{p}</TableCell>
                <TableCell className="tw:hidden tw:lg:table-cell"><span className="tw:flex tw:items-center tw:gap-3"><Progress value={pct} className="tw:w-24" aria-label={`${v}`} /><span className="tw:text-sm tw:text-muted-foreground">{v}</span></span></TableCell>
                <TableCell className="tw:pe-4 tw:text-right"><Button variant="ghost" size="icon" className="tw:size-11" aria-label={`More for ${a}`}><Icon name="more_horiz" size="sm" /></Button></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </Card>
    </>
  );
}

function HomeLoading({ b }) {
  return (
    <>
      <PageTitle title="Home" sub={`Monday, December 22 at ${b.name}`} />
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-5" role="status" aria-label="Loading your day">
        {[0, 1, 2, 3, 4].map((i) => <Card key={i} className="tw:py-5"><CardContent className="tw:flex tw:flex-col tw:gap-3 tw:px-5"><Skeleton className="tw:h-4 tw:w-32" /><Skeleton className="tw:h-8 tw:w-16" /><Skeleton className="tw:h-3 tw:w-24" /></CardContent></Card>)}
      </div>
      <div className="tw:grid tw:gap-4 tw:xl:grid-cols-3"><Skeleton className="tw:h-72 tw:xl:col-span-2" /><Skeleton className="tw:h-72" /></div>
    </>
  );
}

function HomeEmpty({ b }) {
  return (
    <>
      <PageTitle title="Home" sub={`Monday, December 22 at ${b.name}`} />
      <FinishSlot />
      <Card>
        <Empty className="tw:py-16">
          <EmptyHeader>
            <EmptyMedia variant="icon"><Icon name="support_agent" /></EmptyMedia>
            <EmptyTitle>Ava is ready for your first call</EmptyTitle>
            <EmptyDescription>Calls, bookings and messages show here as they happen. Call your Zella Voice number to hear Ava answer.</EmptyDescription>
          </EmptyHeader>
          <EmptyContent className="tw:flex-row tw:justify-center tw:gap-2"><Button>Teach Ava</Button><Button variant="outline">See your number</Button></EmptyContent>
        </Empty>
      </Card>
    </>
  );
}

const crumbsHome = (b) => [b.name, "Home"];
export const CRM_BASE = {
  "crmb-home-salon": () => <Shell b={BIZ.salon} current="today" crumbs={crumbsHome(BIZ.salon)}><Home b={BIZ.salon} kind="salon" /></Shell>,
  "crmb-home-plumbing": () => <Shell b={BIZ.plumbing} current="today" crumbs={crumbsHome(BIZ.plumbing)}><Home b={BIZ.plumbing} kind="plumbing" /></Shell>,
  "crmb-home-realestate": () => <Shell b={BIZ.realestate} current="today" crumbs={crumbsHome(BIZ.realestate)}><Home b={BIZ.realestate} kind="realestate" /></Shell>,
  "crmb-home-restaurant": () => <Shell b={BIZ.restaurant} current="today" crumbs={crumbsHome(BIZ.restaurant)}><Home b={BIZ.restaurant} kind="restaurant" /></Shell>,
  "crmb-list-salon": () => <Shell b={BIZ.salon} current="customers" crumbs={[BIZ.salon.name, "CRM", "Clients"]}><ListPage b={BIZ.salon} /></Shell>,
  "crmb-list-plumbing": () => <Shell b={BIZ.plumbing} current="customers" crumbs={[BIZ.plumbing.name, "CRM", "Customers"]}><ListPage b={BIZ.plumbing} /></Shell>,
  "crmb-detail-salon": () => <Shell b={BIZ.salon} current="customers" crumbs={[BIZ.salon.name, "Clients", "Ana Example"]}><DetailPage b={BIZ.salon} /></Shell>,
  "crmb-listings": () => <Shell b={BIZ.realestate} current="rec:listings" crumbs={[BIZ.realestate.name, "Property", "Listings"]}><ListingsPage /></Shell>,
  "crmb-home-empty": () => <Shell b={BIZ.salon} current="today" crumbs={crumbsHome(BIZ.salon)}><HomeEmpty b={BIZ.salon} /></Shell>,
  "crmb-home-loading": () => <Shell b={BIZ.salon} current="today" crumbs={crumbsHome(BIZ.salon)}><HomeLoading b={BIZ.salon} /></Shell>,
  "crmb-list-empty": () => <Shell b={BIZ.salon} current="customers" crumbs={[BIZ.salon.name, "CRM", "Clients"]}><ListPage b={BIZ.salon} state="empty" /></Shell>,
  "crmb-list-loading": () => <Shell b={BIZ.salon} current="customers" crumbs={[BIZ.salon.name, "CRM", "Clients"]}><ListPage b={BIZ.salon} state="loading" /></Shell>,
};

// Shared with the common base mock-ups (KitCrmCommonBase.jsx).
export { BIZ, term, Brand, Footer, TopBar, PageTitle, Stat, FinishSlot, CallsCard, AvaCard, Activity, TodayTable, DateRange, ListPage, DetailPage };
