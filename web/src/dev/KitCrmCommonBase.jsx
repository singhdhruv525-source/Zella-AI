// Mock-up only (owner, 22 Dec 2026): the CRM common base every industry shares, in the shadcn UI Kit, following
// ARCHITECTURE 18.4a (D-352 six groups, D-353 Calls and Messages apart, "Needs attention" combined on Home).
// /dev/mockups/base-*. Salon words (client, appointment, stylists), the kit CRM Dashboard look and the kit apps
// (Mail and Chat for Messages, Tasks, Event Calendar, Users, Settings). The menu keeps today's gates (industry module,
// business switch, role, capability; REQ-CRM-IND-02): base-nav-staff shows the same menu for a staff member.
// Static made-up data only (names "Example", numbers in the 555 range); nothing reads or writes the server.
import { Area, AreaChart, CartesianGrid, XAxis } from "recharts";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { ChartContainer, ChartTooltip, ChartTooltipContent } from "@/components/ui/chart";
import { Button } from "@/components/ui/button";
import { Calendar } from "@/components/ui/calendar";
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuGroup, DropdownMenuItem, DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuShortcut, DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu";
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover";
import {
  Sidebar, SidebarContent, SidebarGroup, SidebarGroupContent, SidebarGroupLabel, SidebarHeader, SidebarInset, SidebarMenu,
  SidebarMenuBadge, SidebarMenuButton, SidebarMenuItem, SidebarProvider, SidebarTrigger,
} from "@/components/ui/sidebar";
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
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { SidebarBrand } from "@/navigation/SidebarBrand";
import {
  Activity, BIZ, DetailPage, FinishSlot, ListPage, TodayTable,
} from "./KitCrmBase.jsx";
import { MockTheme, ModeButton, ThemeCustomizer } from "./KitThemePanel.jsx";

const b = BIZ.salon;
const LEAD = ["owner", "admin", "manager"], MANAGE = ["owner", "admin"], WORK = ["owner", "admin", "manager", "staff"];

// The six groups (D-352). Each item keeps its gate: capability (the business's kinds of work), roles, module.
const GROUPS = [
  { label: null, items: [{ id: "home", label: "Home", icon: "home", badge: "2" }] },
  { label: "Customers", items: [
    { id: "calls", label: "Calls", icon: "call", badge: "5", module: "calls" },
    { id: "messages", label: "Messages", icon: "chat", badge: "3" },
    { id: "customers", label: "Clients", icon: "group" },
    { id: "tasks", label: "Tasks", icon: "task_alt" },
  ] },
  { label: "Schedule", items: [{ id: "calendar", label: "Calendar", icon: "calendar_today", capability: "scheduling" }] },
  { label: "Salon", items: [
    { id: "memberships", label: "Memberships and packages", icon: "card_membership" },
    { id: "cards", label: "Client cards", icon: "palette" },
  ] },
  { label: "Siva and growth", items: [
    { id: "ava", label: "Siva", icon: "record_voice_over", module: "ai-receptionist" },
    { id: "automations", label: "Automations", icon: "bolt", module: "automations", roles: LEAD },
    { id: "reports", label: "Reports", icon: "monitoring", roles: LEAD },
  ] },
  { label: "Business", items: [
    { id: "money", label: "Billing", icon: "receipt_long", capability: "money", roles: WORK },
    { id: "team", label: "Team", icon: "badge", roles: MANAGE },
    { id: "settings", label: "Settings", icon: "settings", roles: MANAGE },
  ] },
];

// biz: another industry's name, customer word and own group, for a mock-up that shows more than one
function nav(role, biz) {
  const caps = { ...b.caps, money: { enabled: true } };
  const ok = (i) => (!i.roles || i.roles.includes(role)) && (!i.module || b.modules.includes(i.module))
    && (!i.capability || caps[i.capability]?.enabled);
  const groups = !biz ? GROUPS : GROUPS.map((g) => (g.label === "Salon" ? { label: biz.group, items: biz.items } : { ...g, items: g.items.map((i) => (i.id === "customers" ? { ...i, label: biz.customers } : i)) }));
  return groups.map((g) => ({ label: g.label, items: g.items.filter(ok).map((i) => ({ ...i, href: "#" })) })).filter((g) => g.items.length);
}

// The top bar, as the UI Kit's Dashboard Shell header (owner, 22 Dec 2026: "Header will be like this and inside options
// as well"): sidebar toggle, the business switcher (the kit's store switcher), then on the right a text link, the
// notifications bell, the light and dark toggle, the theme customizer and the account menu. Search lives in the sidebar
// and the command palette (⌘K), where the kit puts it. open: which menu is shown open in a mock-up.
const BUSINESSES = [["Example Salon", "Nova plan", "tw:bg-primary"], ["Example Salon Downtown", "Apex plan", "tw:bg-[var(--zella-info)]"]];

function IconButton({ label, icon, dot, ...props }) {
  return (
    <Button variant="ghost" size="icon" className="tw:relative tw:size-11" aria-label={label} {...props}>
      <Icon name={icon} size="sm" />
      {dot ? <span aria-hidden="true" className="tw:absolute tw:top-2.5 tw:right-2.5 tw:size-2 tw:rounded-full tw:bg-[var(--zella-danger)]" /> : null}
    </Button>
  );
}

function BusinessSwitcher({ open, name = b.name }) {
  return (
    <DropdownMenu defaultOpen={open} modal={false}>
      <DropdownMenuTrigger asChild>
        <Button variant="ghost" className="tw:h-11 tw:gap-2 tw:px-2.5" aria-label={`${name}. Switch business`}>
          <span aria-hidden="true" className={`tw:size-4 tw:shrink-0 tw:rounded-full ${BUSINESSES[0][2]}`} />
          <span className="tw:hidden tw:font-medium tw:md:inline">{name}</span>
          <Icon name="unfold_more" size="sm" className="tw:text-muted-foreground" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="start" className="tw:w-64">
        <DropdownMenuLabel className="tw:text-xs tw:text-muted-foreground">Your businesses</DropdownMenuLabel>
        {BUSINESSES.map(([n, plan, g], i) => (
          <DropdownMenuItem key={n} className="tw:min-h-11 tw:gap-2">
            <span aria-hidden="true" className={`tw:size-4 tw:shrink-0 tw:rounded-full ${g}`} />
            <span className="tw:flex tw:flex-1 tw:flex-col tw:leading-tight"><span className="tw:font-medium">{n}</span><span className="tw:text-xs tw:text-muted-foreground">{plan}</span></span>
            {i === 0 ? <Icon name="check" size="sm" /> : null}
          </DropdownMenuItem>
        ))}
        <DropdownMenuSeparator />
        <DropdownMenuItem className="tw:min-h-11 tw:gap-2"><Icon name="add" size="sm" />Add business</DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

function Notifications({ open }) {
  const items = [["call", "Ben Example asked for a person", "Ava took a message about a refund", "12 min ago", true], ["phone_callback", "Callback overdue", "New client asked about prices, due at 1:30 PM", "35 min ago", true], ["event_available", "Ava booked Ana Example", "Thursday at 10:00 AM with Maya", "1 hr ago", false], ["star", "New 5 star review", "Google Business Profile (reviews)", "Yesterday", false]];
  return (
    <Popover defaultOpen={open} modal={false}>
      <PopoverTrigger asChild><IconButton label="Notifications, 2 new" icon="notifications" dot /></PopoverTrigger>
      <PopoverContent align="end" className="tw:w-80 tw:p-0">
        <div className="tw:flex tw:items-center tw:justify-between tw:border-b tw:border-border tw:px-4 tw:py-3"><span className="tw:font-semibold">Notifications</span><Button variant="ghost" className="tw:min-h-11 tw:px-2 tw:text-sm">Mark all as read</Button></div>
        <div className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
          {items.map(([i, t, d, when, unread]) => (
            <div key={t} className="tw:flex tw:gap-3 tw:px-4 tw:py-3">
              <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name={i} size="sm" /></span>
              <span className="tw:min-w-0 tw:flex-1"><span className={`tw:block tw:text-sm ${unread ? "tw:font-semibold" : ""}`}>{t}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{d}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{when}</span></span>
              {unread ? <span aria-label="Unread" className="tw:mt-1.5 tw:size-2 tw:rounded-full tw:bg-primary" /> : null}
            </div>
          ))}
        </div>
        <div className="tw:border-t tw:border-border tw:p-2"><Button variant="ghost" className="tw:min-h-11 tw:w-full">View all notifications</Button></div>
      </PopoverContent>
    </Popover>
  );
}

function UserMenu({ open }) {
  return (
    <DropdownMenu defaultOpen={open} modal={false}>
      <DropdownMenuTrigger asChild>
        <Button variant="ghost" size="icon" className="tw:size-11 tw:rounded-full" aria-label="Your account"><Avatar className="tw:size-8"><AvatarFallback className="tw:text-xs">ME</AvatarFallback></Avatar></Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="tw:w-64">
        <DropdownMenuLabel className="tw:flex tw:items-center tw:gap-3 tw:py-2">
          <Avatar className="tw:size-9"><AvatarFallback className="tw:text-xs">ME</AvatarFallback></Avatar>
          <span className="tw:flex tw:flex-col tw:leading-tight"><span className="tw:font-semibold">{b.owner}</span><span className="tw:text-xs tw:font-normal tw:text-muted-foreground">maya@example.com</span></span>
        </DropdownMenuLabel>
        <DropdownMenuSeparator />
        <DropdownMenuGroup>
          {[["person", "Profile"], ["manage_accounts", "Account and sign in"], ["credit_card", "Plan and billing"], ["notifications", "Notification settings"]].map(([i, l]) => <DropdownMenuItem key={l} className="tw:min-h-11 tw:gap-2"><Icon name={i} size="sm" />{l}</DropdownMenuItem>)}
        </DropdownMenuGroup>
        <DropdownMenuSeparator />
        <DropdownMenuItem className="tw:min-h-11 tw:gap-2"><Icon name="help" size="sm" />Help and support<DropdownMenuShortcut>?</DropdownMenuShortcut></DropdownMenuItem>
        <DropdownMenuSeparator />
        <DropdownMenuItem className="tw:min-h-11 tw:gap-2"><Icon name="logout" size="sm" />Sign out</DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

function CrmHeader({ open, name }) {
  return (
    <div className="zv tw:flex tw:w-full tw:items-center tw:gap-1.5">
      <SidebarTrigger className="tw:hidden tw:size-11 tw:lg:inline-flex" aria-label="Collapse or expand the menu" />
      <BusinessSwitcher open={open === "switcher"} name={name} />
      <div className="tw:ms-auto tw:flex tw:items-center tw:gap-1">
        <Button variant="link" className="tw:hidden tw:min-h-11 tw:px-2.5 tw:font-medium tw:sm:inline-flex">Get the app</Button>
        <Notifications open={open === "notifications"} />
        <ModeButton />
        <ThemeCustomizer open={open === "theme"} />
        <UserMenu open={open === "user"} />
      </div>
    </div>
  );
}

// The kit's date range picker in the page title row (US dates, "to" between them).
function DateRangePicker({ open }) {
  return (
    <Popover defaultOpen={open} modal={false}>
      <PopoverTrigger asChild><Button variant="outline" className="tw:min-h-11"><Icon name="calendar_today" size="sm" />Nov 25 to Dec 22, 2026</Button></PopoverTrigger>
      <PopoverContent align="end" className="tw:w-auto tw:p-0">
        <div className="tw:flex tw:flex-col tw:sm:flex-row">
          <div className="tw:flex tw:flex-row tw:flex-wrap tw:gap-1 tw:border-b tw:border-border tw:p-2 tw:sm:flex-col tw:sm:border-e tw:sm:border-b-0">
            {["Today", "Last 7 days", "Last 28 days", "This month", "Last month"].map((l, i) => <Button key={l} variant={i === 2 ? "secondary" : "ghost"} className="tw:min-h-11 tw:justify-start">{l}</Button>)}
          </div>
          <Calendar mode="range" numberOfMonths={2} defaultMonth={new Date(2026, 10, 1)} selected={{ from: new Date(2026, 10, 25), to: new Date(2026, 11, 22) }} />
        </div>
      </PopoverContent>
    </Popover>
  );
}

// The page title row as the kit lays it out: title left; date range and the dark main button right.
export function PageHead({ title, sub, range, rangeOpen, children }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
      <div><h1 className="tw:text-2xl tw:font-semibold">{title}</h1>{sub ? <p className="tw:text-sm tw:text-muted-foreground">{sub}</p> : null}</div>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">{range ? <DateRangePicker open={rangeOpen} /> : null}{children}</div>
    </div>
  );
}

// Search where the kit puts it: at the top of the sidebar, opening the command palette.
function SidebarSearch() {
  return (
    <button type="button" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:w-full tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:px-2.5 tw:text-sm tw:text-muted-foreground tw:group-data-[collapsible=icon]:justify-center tw:group-data-[collapsible=icon]:border-0" aria-label="Search clients, calls and messages">
      <Icon name="search" size="sm" />
      <span className="tw:flex-1 tw:text-left tw:group-data-[collapsible=icon]:hidden">Search</span>
      <kbd className="tw:rounded-md tw:border tw:border-border tw:px-1.5 tw:text-xs tw:group-data-[collapsible=icon]:hidden">⌘K</kbd>
    </button>
  );
}

// The CRM sidebar's own brand row: the logo and the business switcher, compact so every menu item fits at 900px tall.
// In the collapsed dock only the bars and the business initial show (group-data collapsible=icon).
function CrmBrand() {
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-2 tw:px-1 tw:pt-2">
      <SidebarBrand />
      <SidebarSearch />
    </div>
  );
}

// Phones: the four most used places as a bottom tab bar, beside the drawer menu (owner, 22 Dec 2026).
function BottomTabs({ current }) {
  const tabs = [["home", "Home", "home", "2"], ["calls", "Calls", "call", "5"], ["messages", "Messages", "chat", "3"], ["calendar", "Calendar", "calendar_today"]];
  return (
    <nav aria-label="Main" className="zv tw:fixed tw:inset-x-0 tw:bottom-0 tw:z-20 tw:grid tw:grid-cols-4 tw:border-t tw:border-border tw:bg-card tw:pb-[env(safe-area-inset-bottom)] tw:lg:hidden">
      {tabs.map(([id, label, icon, n]) => (
        <a key={id} href="#" aria-current={id === current ? "page" : undefined} className={`tw:relative tw:flex tw:min-h-14 tw:flex-col tw:items-center tw:justify-center tw:gap-0.5 tw:text-xs ${id === current ? "tw:font-semibold tw:text-primary" : "tw:text-muted-foreground"}`}>
          <Icon name={icon} size="sm" />{label}
          {n ? <span className="tw:absolute tw:top-1.5 tw:left-[calc(50%+6px)] tw:grid tw:h-4 tw:min-w-4 tw:place-items-center tw:rounded-full tw:bg-primary tw:px-1 tw:text-[10px] tw:text-primary-foreground" aria-label={`${n} waiting`}>{n}</span> : null}
        </a>
      ))}
    </nav>
  );
}

// Spacing pass (owner, 22 Dec 2026): the kit sidebar's tight rhythm with our 44px rows. The badge sits in the middle of
// its 44px row (the kit's top offset assumes a 32px row; the real fix belongs in ui/sidebar.jsx when this is built).
const CRM_CSS = `
[data-sidebar="group"] { padding-block: 0; }
[data-sidebar="group-label"] { height: 20px; margin-top: 2px; }
[data-sidebar="menu"] { gap: 0; }
[data-sidebar="menu-badge"] { top: 50% !important; translate: none !important; transform: translateY(-50%); right: 8px; }
[data-sidebar="footer"] { padding-top: 0; }
[data-collapsible="icon"] .zv-brand { padding-left: 0; padding-right: 0; }
[data-collapsible="icon"] .zv-brand-full { opacity: 0; }
[data-collapsible="icon"] [data-sidebar="menu-button"] { margin-inline: auto; }
[data-collapsible="icon"] .zv-brand-mark { left: calc(50% - var(--zv-mark-w) / 2); }
`;

// The shared AppShell's frame with the theme panel's sidebar choices (variant, collapse) passed in. The real build gives
// AppShell these two props instead of a copy.
function Frame({ theme, nav: groups, current, brand, header, children }) {
  return (
    <SidebarProvider>
      <Sidebar collapsible={theme.collapsible} variant={theme.variant}>
        <SidebarHeader>{brand}</SidebarHeader>
        <SidebarContent>
          {groups.map((g, gi) => (
            <SidebarGroup key={g.label ?? gi}>
              {g.label ? <SidebarGroupLabel>{g.label}</SidebarGroupLabel> : null}
              <SidebarGroupContent><SidebarMenu>
                {g.items.map((item) => (
                  <SidebarMenuItem key={item.id}>
                    <SidebarMenuButton asChild isActive={item.id === current} tooltip={item.label} aria-current={item.id === current ? "page" : undefined}><a href={item.href}><Icon name={item.icon} size="sm" /><span>{item.label}</span></a></SidebarMenuButton>
                    {item.badge ? <SidebarMenuBadge>{item.badge}</SidebarMenuBadge> : null}
                  </SidebarMenuItem>
                ))}
              </SidebarMenu></SidebarGroupContent>
            </SidebarGroup>
          ))}
        </SidebarContent>
      </Sidebar>
      <SidebarInset>
        <header className="tw:sticky tw:top-0 tw:z-10 tw:flex tw:min-h-16 tw:items-center tw:gap-3 tw:border-b tw:border-border tw:bg-background/90 tw:px-4 tw:backdrop-blur tw:lg:px-8">
          <SidebarTrigger className="tw:lg:hidden" />
          <div className="tw:min-w-0 tw:flex-1">{header}</div>
        </header>
        <main id="zv-main" tabIndex={-1} className="tw:min-w-0 tw:flex-1 tw:px-4 tw:py-8 tw:outline-none tw:lg:px-10">{children}</main>
      </SidebarInset>
    </SidebarProvider>
  );
}

export function Shell({ current, role = "owner", open, biz, children }) {
  return (
    <MockTheme>
      {(theme) => (
        <div className="owner-app crm-base">
          <style>{CRM_CSS}</style>
          <Frame theme={theme} nav={nav(role, biz)} current={current} brand={<CrmBrand />} header={<CrmHeader open={open} name={biz?.name} />}>
            <div className={`zv tw:flex tw:flex-col tw:gap-6 ${theme.layout === "centered" ? "tw:mx-auto tw:max-w-[1240px]" : ""}`}>{children}</div>
            <div aria-hidden="true" className="tw:h-16 tw:lg:hidden" />
          </Frame>
          <BottomTabs current={current} />
        </div>
      )}
    </MockTheme>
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

// The kit stat card's proportions: small label, one figure, one comparison line (spacing pass, 22 Dec 2026).
function Stat({ label, value, change, up = true, icon }) {
  return (
    <Card className="tw:gap-1 tw:py-4">
      <CardHeader className="tw:gap-1 tw:px-4">
        <CardDescription className="tw:text-sm">{label}</CardDescription>
        <CardAction><Icon name={icon} size="sm" className="tw:text-muted-foreground" /></CardAction>
        <CardTitle className="tw:text-2xl tw:font-semibold tw:tabular-nums">{value}</CardTitle>
      </CardHeader>
      <CardContent className="tw:px-4 tw:text-xs tw:text-muted-foreground">
        {change ? <><span className={up ? "tw:text-[var(--zella-success)]" : "tw:text-[var(--zella-danger)]"}>{change}</span> vs last week</> : "Right now"}
      </CardContent>
    </Card>
  );
}

const WEEK = [
  { d: "Mon", answered: 18, missed: 2 }, { d: "Tue", answered: 22, missed: 1 }, { d: "Wed", answered: 19, missed: 3 },
  { d: "Thu", answered: 27, missed: 1 }, { d: "Fri", answered: 31, missed: 2 }, { d: "Sat", answered: 24, missed: 0 }, { d: "Sun", answered: 9, missed: 1 },
];
const CHART = { answered: { label: "Answered by Ava", color: "var(--chart-1)" }, missed: { label: "Missed", color: "var(--chart-3)" } };

// The calls chart fills its card, so a row's cards end at the same line.
function CallsCard() {
  return (
    <Card className="tw:h-full">
      <CardHeader>
        <CardTitle>Calls this week</CardTitle>
        <CardDescription>Answered by Ava and missed, by day</CardDescription>
        <CardAction><Tabs defaultValue="w"><TabsList><TabsTrigger value="w">Week</TabsTrigger><TabsTrigger value="m">Month</TabsTrigger></TabsList></Tabs></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:min-h-56 tw:flex-1">
        <ChartContainer config={CHART} className="tw:aspect-auto tw:min-h-56 tw:w-full tw:flex-1" aria-hidden="true">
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

// Ava's card as a clean label and value list. The AI model is not shown here: only the Zella Voice team sees it (owner).
function AvaCard() {
  const rows = [["Voice", "Katie"], ["Hours", "Open until 7:00 PM"], ["Answered without help", "91%"], ["Passed to your team today", "2"], ["Questions to review", "2"]];
  return (
    <Card className="tw:h-full">
      <CardHeader>
        <CardTitle>Ava, your receptionist</CardTitle>
        <CardDescription>Answering on (555) 555 0142</CardDescription>
        <CardAction><StatusBadge tone="success">Online</StatusBadge></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-4">
        <div>
          <div className="tw:mb-2 tw:flex tw:justify-between tw:text-sm"><span>Minutes this month</span><span className="tw:tabular-nums">312 of 500</span></div>
          <Progress value={62} aria-label="312 of 500 minutes used" />
        </div>
        <dl className="tw:flex tw:flex-1 tw:flex-col tw:divide-y tw:divide-border tw:text-sm">
          {rows.map(([k, v]) => <div key={k} className="tw:flex tw:flex-1 tw:items-center tw:justify-between tw:gap-3 tw:py-2"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:font-medium tw:text-right">{v}</dd></div>)}
        </dl>
        <Button variant="outline" className="tw:mt-auto tw:w-full">Teach Ava</Button>
      </CardContent>
    </Card>
  );
}

// 1. Home with Needs attention as one combined view of calls and messages waiting (D-353).
function NeedsAttention() {
  const rows = [
    ["call", "Caller asked for a person", "Client wants to talk about a refund. Ava took a message.", "danger", "Urgent", "12 min ago"],
    ["phone_callback", "Callback overdue", "New client asked about prices. It was due at 1:30 PM.", "danger", "Urgent", "35 min late"],
    ["sms", "Text waiting", "\"Can I move my time to Friday?\"", "info", "Reply", "1 hr ago"],
    ["mail", "Email waiting", "Gift card question from Leo Example", "info", "Reply", "2 hr ago"],
    ["phone_missed", "Missed call", "Ava was busy on another call; no message left.", "warning", "Call back", "3 hr ago"],
  ];
  return (
    <Card className="tw:h-full">
      <CardHeader>
        <CardTitle>Needs attention</CardTitle>
        <CardDescription>Calls and messages a person should handle</CardDescription>
        <CardAction><StatusBadge tone="danger">2 urgent</StatusBadge></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:divide-y tw:divide-border">
        {rows.map(([icon, t, n, tone, w, when]) => (
          <button key={t} type="button" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:gap-3 tw:py-3 tw:text-left">
            <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name={icon} size="sm" /></span>
            <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:line-clamp-2 tw:text-sm tw:text-muted-foreground">{n}</span></span>
            <span className="tw:flex tw:shrink-0 tw:flex-col tw:items-end tw:gap-1"><StatusBadge tone={tone}>{w}</StatusBadge><span className="tw:text-xs tw:text-muted-foreground">{when}</span></span>
          </button>
        ))}
      </CardContent>
    </Card>
  );
}

function Home({ rangeOpen }) {
  return (
    <>
      <PageHead title="Home" sub={`Monday, December 22 at ${b.name}`} range rangeOpen={rangeOpen}><Button><Icon name="add" size="sm" />Book an appointment</Button></PageHead>
      <FinishSlot />
      <div className="tw:grid tw:grid-cols-2 tw:gap-4 tw:sm:gap-6 tw:xl:grid-cols-5">
        <Stat label="Calls answered by Ava" value="24" change="+8%" icon="call" />
        <Stat label="Missed calls" value="2" change="+1" up={false} icon="phone_missed" />
        <Stat label="Appointments booked" value="9" change="+12%" icon="event_available" />
        <Stat label="Messages waiting" value="3" icon="sms" />
        <Stat label="Tasks due today" value="3" icon="task_alt" />
      </div>
      <div className="tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-6 tw:xl:grid-cols-12">
        <div className="tw:min-w-0 tw:xl:col-span-8"><NeedsAttention /></div>
        <div className="tw:min-w-0 tw:xl:col-span-4"><AvaCard /></div>
      </div>
      <div className="tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-6 tw:xl:grid-cols-12">
        <div className="tw:min-w-0 tw:xl:col-span-8"><CallsCard /></div>
        <div className="tw:min-w-0 tw:xl:col-span-4"><Activity rows={[["call", "Ava booked Ana Example, Thursday 10:00 AM", "9 minutes ago"], ["sms", "Reminder texts sent to 6 clients", "40 minutes ago"], ["person_add", "New lead from your website: Leo Example", "1 hour ago"], ["task_alt", "Maya marked a callback done", "2 hours ago"]]} /></div>
      </div>
      <TodayTable title="Today's appointments" desc="Booked by Ava and your stylists" head={["Time", "Client", "With", "Status"]}
        rows={[["9:00 AM", "Ana Example, cut and color", "Maya", "Checked in", "success"], ["11:30 AM", "Ben Example, beard trim", "Theo", "Confirmed", "success"], ["2:00 PM", "Cara Example, highlights", "Maya", "Requested", "warning"], ["4:00 PM", "Dan Example, cut", "Theo", "Confirmed", "success"]]} />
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
      <PageHead title="Calls" sub="Every call Ava and your team handled" range><Button><Icon name="download" size="sm" />Export</Button></PageHead>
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
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-3">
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
      <PageHead title="Messages" sub="Texts and emails with your clients" range><Button><Icon name="edit" size="sm" />New message</Button></PageHead>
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
    ["Call back a new client about prices", "From a call", "Today, 1:30 PM", "danger", "Overdue", "Maya"],
    ["Call Ben Example about a refund", "From a call · Asked for a person", "Today, 2:30 PM", "danger", "Urgent", "Maya"],
    ["Confirm Cara's highlights", "From Ava", "Today, 5:00 PM", "warning", "Due today", "Theo"],
    ["Order more color stock", "Added by Maya", "Tomorrow", "neutral", "Open", "Maya"],
    ["Ask Dan for a review", "Automation", "Dec 26", "neutral", "Open", "Ava"],
  ];
  return (
    <>
      <PageHead title="Tasks" sub="Callbacks, follow ups and to dos"><Button><Icon name="add" size="sm" />Add task</Button></PageHead>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:border-b tw:border-border tw:p-4"><TabRow tabs={[["mine", "Mine", "3"], ["today", "Due today", "3"], ["all", "All", "5"], ["done", "Done"]]} /></div>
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
      <PageHead title="Calendar" sub="Monday, December 22">
        <Button variant="outline" size="icon" className="tw:size-11" aria-label="Previous day"><Icon name="chevron_left" size="sm" /></Button>
        <Button variant="outline">Today</Button>
        <Button variant="outline" size="icon" className="tw:size-11" aria-label="Next day"><Icon name="chevron_right" size="sm" /></Button>
        <Button><Icon name="add" size="sm" />Book</Button>
      </PageHead>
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
      <PageHead title="Ava" sub="Your AI receptionist"><StatusBadge tone="success">Answering now</StatusBadge><Button variant="outline"><Icon name="call" size="sm" />Test call</Button></PageHead>
      <TabRow tabs={[["voice", "Voice and setup"], ["knowledge", "Knowledge"], ["rules", "Call rules"], ["transcripts", "Transcripts"]]} />
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-2">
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
      <PageHead title="Automations" sub="Messages and actions that run for you"><Button><Icon name="add" size="sm" />New automation</Button></PageHead>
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
      <PageHead title="Reports" sub="How your business is doing" range><Button><Icon name="download" size="sm" />Export</Button></PageHead>
      <TabRow tabs={[["overview", "Overview"], ["calls", "Calls"], ["bookings", "Bookings"], ["sources", "Lead sources"], ["reviews", "Reviews"]]} />
      <div className="tw:grid tw:gap-6 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
        <Stat label="Calls answered" value="412" change="+9%" icon="call" />
        <Stat label="Booked by Ava" value="138" change="+14%" icon="event_available" />
        <Stat label="New clients" value="47" change="+6%" icon="person_add" />
        <Stat label="Average rating" value="4.8" icon="star" />
      </div>
      <div className="tw:grid tw:grid-cols-[minmax(0,1fr)] tw:gap-6 tw:xl:grid-cols-12">
        <div className="tw:min-w-0 tw:xl:col-span-8"><CallsCard /></div>
        <Card className="tw:xl:col-span-4">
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
      <PageHead title="Money" sub="Invoices and payments" range><Button><Icon name="add" size="sm" />New invoice</Button></PageHead>
      <div className="tw:grid tw:gap-6 tw:sm:grid-cols-3">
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
      <PageHead title="Team" sub="4 of 5 seats on the Nova plan"><Button><Icon name="person_add" size="sm" />Invite</Button></PageHead>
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
      <PageHead title="Settings" sub="Your business, account and safety" />
      <div className="tw:grid tw:gap-6 tw:md:grid-cols-2">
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
  "base-home": () => <Shell current="home"><Home /></Shell>,
  "base-header-switcher": () => <Shell current="home" open="switcher"><Home /></Shell>,
  "base-header-notifications": () => <Shell current="home" open="notifications"><Home /></Shell>,
  "base-header-user-menu": () => <Shell current="home" open="user"><Home /></Shell>,
  "base-header-theme": () => <Shell current="home" open="theme"><Home /></Shell>,
  "base-header-date-range": () => <Shell current="home"><Home rangeOpen /></Shell>,
  "base-nav-staff": () => <Shell current="home" role="staff"><Home /></Shell>,
  "base-calls": () => <Shell current="calls"><CallsPage /></Shell>,
  "base-call": () => <Shell current="calls"><CallDetail /></Shell>,
  "base-calls-empty": () => <Shell current="calls"><CallsPage state="empty" /></Shell>,
  "base-calls-loading": () => <Shell current="calls"><CallsPage state="loading" /></Shell>,
  "base-messages": () => <Shell current="messages"><MessagesPage /></Shell>,
  "base-messages-empty": () => <Shell current="messages"><MessagesPage state="empty" /></Shell>,
  "base-messages-loading": () => <Shell current="messages"><MessagesPage state="loading" /></Shell>,
  "base-customers": () => <Shell current="customers"><ListPage b={b} /></Shell>,
  "base-customer": () => <Shell current="customers"><DetailPage b={b} /></Shell>,
  "base-tasks": () => <Shell current="tasks"><TasksPage /></Shell>,
  "base-schedule": () => <Shell current="calendar"><SchedulePage /></Shell>,
  "base-ava": () => <Shell current="ava"><AvaPage /></Shell>,
  "base-automations": () => <Shell current="automations"><AutomationsPage /></Shell>,
  "base-reports": () => <Shell current="reports"><ReportsPage /></Shell>,
  "base-money": () => <Shell current="money"><MoneyPage /></Shell>,
  "base-team": () => <Shell current="team"><TeamPage /></Shell>,
  "base-settings": () => <Shell current="settings"><SettingsPage /></Shell>,
};
