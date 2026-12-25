// Mock-up only (25 Dec 2026): the Integrations tab of Settings, complete (owner: "we will first complete integration page then industry page"). The UI Kit has no integrations page
// of its own, so this borrows its figure cards (Finance Dashboard), its app tiles with a tinted icon (Workflow automation), its activity stream and connections list (Profile).
// Every service is one Zella Voice has built or plans (docs/PRODUCT.md §14); nothing here is a public API, a key or a webhook (ARCHITECTURE §36, not planned).
// /dev/mockups/integrations-page, integrations-panel, integrations-add and (admin) integrations-admin. Made-up data only.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardHeader } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";
import { Dot, H, MUTED, TINT, Title } from "./KitSivaPage.jsx";
import facebook from "../assets/brands/facebook.svg";
import gmail from "../assets/brands/gmail.svg";
import googleAds from "../assets/brands/google-ads.svg";
import googleBusiness from "../assets/brands/google-business-profile.svg";
import googleCalendar from "../assets/brands/google-calendar.svg";
import hubspot from "../assets/brands/hubspot.svg";
import instagram from "../assets/brands/instagram.svg";
import outlook from "../assets/brands/outlook.svg";
import whatsapp from "../assets/brands/whatsapp.svg";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const TABS = ["Business profile", "Hours", "Services", "Communication", "Leads", "Integrations", "Notifications", "Security"];
const NOTE = cn("tw:m-0 tw:text-xs", MUTED), BIG = "tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight tw:tabular-nums", HEAD = cn("tw:h-11 tw:text-xs", MUTED);
const FILL = { info: "var(--zella-info)", success: "var(--zella-success)", warning: "var(--zella-warning)", coral: "var(--zella-live)", danger: "var(--zella-danger)", plain: "var(--zella-border-strong)" };
// the kit's status pill: an outline with a colored dot
const Pill = ({ t = "plain", children }) => <Badge variant="outline" className="tw:gap-1.5 tw:bg-card tw:font-normal tw:whitespace-nowrap"><span aria-hidden="true" className="tw:size-1.5 tw:rounded-full" style={{ background: FILL[t] }} />{children}</Badge>;
const Line = ({ v, t }) => <span aria-hidden="true" className="tw:block tw:h-2 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-border)]"><span className="tw:block tw:h-full tw:rounded-full" style={{ width: `${v}%`, background: FILL[t] }} /></span>;
const Tile = ({ icon, tint, label, value, unit, note, children }) => <Card className="tw:gap-3 tw:py-4"><CardContent className="tw:flex tw:h-full tw:flex-col tw:gap-2 tw:px-4"><span className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon={icon} tint={tint} /><span className="tw:flex-1">{label}</span></span><p className={BIG}>{value}{unit && <span className={cn("tw:ps-2 tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>{unit}</span>}</p>{children}<p className={cn(NOTE, "tw:mt-auto")}>{note}</p></CardContent></Card>;

// [icon, tint, kind, name, what it does, state, note under it]. state: on, bad, off, ask (set up by the Zella Voice team), soon (not built yet)
const APPS = [
  ["calendar_month", "info", "Calendar", "Google Calendar", "Two way appointment sync", "on", "Synced 2 min ago"],
  ["event", "info", "Calendar", "Outlook Calendar", "Two way appointment sync", "bad", "Sign in again to keep syncing"],
  ["mail", "coral", "Email", "Gmail", "Email from your own address", "on", "hello@examplesalon.test"],
  ["forward_to_inbox", "info", "Email", "Outlook", "Email from your own address", "off", null],
  ["alternate_email", "success", "Email", "Your own domain", "Email from your own domain", "off", null],
  ["ads_click", "warning", "Leads", "Google Ads", "Leads from your lead forms", "on", "9 leads in 30 days"],
  ["language", "success", "Leads", "Website form", "Leads from the form on your website", "on", "14 leads in 30 days"],
  ["chat_bubble", "info", "Leads", "Website chat", "Leads from the chat box on your website", "on", "5 leads in 30 days"],
  ["campaign", "coral", "Leads", "Facebook and Instagram", "Lead ads and messages", "ask", "Set up by Zella Voice"],
  ["chat", "success", "Messages", "WhatsApp", "Customer messages in your inbox", "ask", "Set up by Zella Voice"],
  ["star", "warning", "Reviews", "Google Business Profile", "Reviews and your replies", "on", "12 new reviews in 30 days"],
  ["download", "info", "Your data", "Export records", "Download your records as files", "open", "Clients, calls, appointments"],
  ["upload_file", "success", "Your data", "Import clients", "Your client list from a file", "soon", null],
  ["hub", "coral", "Other CRM", "HubSpot", "Calls, leads and bookings", "soon", null],
];
// each service's own logo, unchanged, on a white tile (owner, 25 Dec 2026: "with their official logo"; web/src/assets/brands/README.md). Zella Voice's own features keep the app's icons.
const LOGO = { "Google Calendar": [googleCalendar], "Outlook Calendar": [outlook], Gmail: [gmail], Outlook: [outlook], "Google Ads": [googleAds], "Facebook and Instagram": [facebook, instagram], WhatsApp: [whatsapp], "Google Business Profile": [googleBusiness], HubSpot: [hubspot] };
const Mark = ({ name, icon, tint, size = "tw:size-10" }) => { const l = LOGO[name];
  return l ? <span aria-hidden="true" className={cn("tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-lg tw:border tw:border-border tw:bg-[var(--zella-paper)]", size)}>{l.length === 1 ? <img src={l[0]} alt="" className="tw:size-6 tw:object-contain" /> : <span className="tw:flex tw:gap-0.5">{l.map((src) => <img key={src} src={src} alt="" className="tw:size-4 tw:object-contain" />)}</span>}</span>
    : <span aria-hidden="true" className={cn("tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-lg", size, TINT[tint])}><Icon name={icon} size="sm" /></span>; };
const SHOW = { on: ["success", "Connected", "Manage"], bad: ["warning", "Action required", "Reconnect"], off: ["plain", "Not connected", "Connect"], ask: ["plain", "Not connected", "Request"], open: ["success", "Ready", "Open"], soon: ["plain", "Not available yet", null] };
const KINDS = ["All", "Calendar", "Email", "Leads", "Messages", "Reviews", "Your data"];

// one short row in a card (owner, 25 Dec 2026: "make smaller cards", then "integration card should be smaller"): as the kit's connections list, the icon carries the
// status as a dot (green connected, amber action required), then the name with one line, then its one button. Three across on a wide screen.
const App = ({ a }) => { const [icon, tint, , name, what, state, note] = a, [t, said, verb] = SHOW[state], quiet = state === "on" || state === "open", lit = state === "on" || state === "bad" || state === "open";
  return <Card className={cn("tw:min-w-0 tw:gap-0 tw:py-3.5", state === "soon" && "tw:bg-[var(--zella-alt)]")}><CardContent className="tw:flex tw:items-center tw:gap-3 tw:px-3.5">
    <span className="tw:relative tw:shrink-0"><Mark name={name} icon={icon} tint={tint} />{lit && <span aria-hidden="true" className="tw:absolute tw:-end-1 tw:-bottom-1 tw:size-3.5 tw:rounded-full tw:border-2 tw:border-card" style={{ background: FILL[t] }} />}</span>
    <div className="tw:min-w-0 tw:flex-1"><h2 className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">{name}<span className="tw:sr-only">, {said}</span></h2><p className={cn("tw:m-0 tw:truncate tw:text-xs", state === "bad" ? "tw:text-[var(--zella-warning)]" : MUTED)}>{lit && note ? note : what}</p></div>
    {verb ? <Button variant={quiet ? "ghost" : state === "bad" ? "default" : "outline"} className={cn(H, "tw:px-3", quiet && "tw:-me-2")}>{verb}</Button> : <Pill>Not available yet</Pill>}
  </CardContent></Card>; };

const ACTIVITY = [["calendar_month", "info", "Google Calendar synced", "3 appointments added to your calendar", "2 min ago"], ["language", "success", "New lead from your website form", "Mia Example, highlights", "38 min ago"], ["event", "warning", "Outlook Calendar stopped syncing", "The sign in ended. Reconnect to continue.", "Today, 9:12 AM"], ["ads_click", "warning", "New lead from Google Ads", "Leo Example, bridal party", "Yesterday, 4:40 PM"], ["star", "warning", "New Google review", "5 stars from Ana Example", "Yesterday, 1:05 PM"]];

const Frame = ({ children }) => (
  <Shell current="settings" biz={BIZ}>
    <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Settings</h1>
    <Tabs value="Integrations" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-7 tw:border-0! tw:p-0">{TABS.map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}</TabsTrigger>)}</TabsList></Tabs>
    {children}
  </Shell>
);

const Page = ({ over }) => <Frame>
  <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
    <div role="group" aria-label="Kind" className="tw:flex tw:max-w-full tw:gap-1 tw:overflow-x-auto tw:rounded-xl tw:border tw:border-border tw:bg-card tw:p-1">{KINDS.map((k, i) => <Button key={k} variant="ghost" aria-pressed={i === 0} className={cn("tw:h-9 tw:flex-none tw:px-3 tw:font-normal", i === 0 ? "tw:bg-[var(--zella-primary-soft)] tw:font-semibold" : MUTED)}>{k}</Button>)}</div>
    <InputGroup className="tw:h-11 tw:w-full tw:flex-1 tw:bg-card tw:sm:max-w-64"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput aria-label="Search integrations" placeholder="Search integrations" /></InputGroup>
    <Button className={cn(H, "tw:ms-auto tw:max-sm:w-full")}><Icon name="add" size="sm" />Add integration</Button>
  </div>
  <div role="alert" className={cn("tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-xl tw:p-4 tw:text-sm", TINT.warning, "tw:text-foreground")}><Icon name="sync_problem" /><p className="tw:m-0 tw:min-w-0 tw:flex-1"><strong className="tw:font-semibold">Outlook Calendar needs you to sign in again.</strong> New appointments aren't being added to it since 9:12 AM.</p><Button className={H}>Reconnect</Button></div>
  <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
    <Tile icon="link" tint="success" label="Connected" value="6" unit="of 11" note="4 more you can connect"><Line v={55} t="success" /></Tile>
    <Tile icon="sync_problem" tint="warning" label="Needs attention" value="1" note="Outlook Calendar" />
    <Tile icon="person_add" tint="info" label="Leads received" value="28" unit="in 30 days" note="Website form 14, Google Ads 9, chat 5" />
    <Tile icon="schedule" tint="coral" label="Last sync" value="2 min" unit="ago" note="Google Calendar" />
  </div>
  <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2 tw:xl:grid-cols-3">
    {APPS.map((a) => <App key={a[3]} a={a} />)}
    <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-xl tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-3.5"><Dot icon="add_link" tint="coral" /><div className="tw:min-w-0 tw:flex-1"><p className="tw:m-0 tw:truncate tw:text-sm tw:font-semibold">Don't see yours?</p><p className={cn("tw:m-0 tw:truncate tw:text-xs", MUTED)}>Tell us what you need</p></div><Button variant="outline" className={cn(H, "tw:px-3")}>Request</Button></div>
  </div>
  <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
    <Card className="tw:min-w-0 tw:gap-4"><CardHeader><Title>Recent activity</Title><p className={cn(NOTE, "tw:pt-1.5")}>What your connections did, newest first</p></CardHeader>
      <CardContent><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{ACTIVITY.map(([i, t, title, sub, when]) => <li key={title} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:text-sm tw:first:pt-0 tw:last:pb-0"><Dot icon={i} tint={t} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{title}</span><span className={cn("tw:block tw:truncate", MUTED)}>{sub}</span></span><span className={cn(NOTE, "tw:whitespace-nowrap")}>{when}</span></li>)}</ul></CardContent></Card>
    <Card className="tw:min-w-0 tw:gap-4"><CardHeader><Title>Using another CRM?</Title><p className={cn(NOTE, "tw:pt-1.5")}>Tell us which one. We build the ones businesses ask for most.</p></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4"><div className="tw:flex tw:flex-col tw:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><Label htmlFor="crm">CRM you use today</Label><NativeSelect id="crm" className="tw:h-11 tw:w-full" defaultValue="Vagaro"><NativeSelectOption>None</NativeSelectOption><NativeSelectOption>HubSpot</NativeSelectOption><NativeSelectOption>Square Appointments</NativeSelectOption><NativeSelectOption>Vagaro</NativeSelectOption><NativeSelectOption>Another one</NativeSelectOption></NativeSelect></div><Button variant="outline" className={H}>Save</Button><p className={NOTE}>Until it is built, bring your client list in from a file.</p></CardContent></Card>
  </div>
  {over}
</Frame>;

// One connection, on the same page: what it does, the account, when it last worked, and how to stop it
const Fact = ({ l, children }) => <div className="tw:flex tw:justify-between tw:gap-4 tw:text-sm"><dt className={MUTED}>{l}</dt><dd className="tw:m-0 tw:text-end tw:font-medium">{children}</dd></div>;
const Panel = () => <Sheet open><SheetContent className="zv tw:gap-0 tw:sm:max-w-md" onOpenAutoFocus={(e) => e.preventDefault()}>
  <SheetHeader className="tw:pe-14"><div className="tw:flex tw:items-center tw:gap-3"><Mark name="Google Calendar" size="tw:size-12" /><div><SheetTitle className="tw:text-lg">Google Calendar</SheetTitle><SheetDescription>Two way appointment sync</SheetDescription></div></div></SheetHeader>
  <div className="tw:flex tw:flex-1 tw:flex-col tw:gap-6 tw:overflow-y-auto tw:px-4 tw:pb-4">
    <div className={cn("tw:flex tw:items-center tw:gap-3 tw:rounded-xl tw:p-3 tw:text-sm", TINT.success, "tw:text-foreground")}><Icon name="check_circle" size="sm" /><span className="tw:flex-1">Connected and working. Synced 2 min ago.</span><Button variant="outline" className="tw:h-9 tw:bg-card">Sync now</Button></div>
    <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3"><Fact l="Account">olive@examplesalon.test</Fact><Fact l="Calendar">Salon bookings</Fact><Fact l="Connected by">Olive Example</Fact><Fact l="Connected on">Dec 2, 2026</Fact><Fact l="Appointments synced">214 in 30 days</Fact></dl>
    <div><p className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">What it does</p><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0 tw:text-sm">{[["check", "success", "Reads when you are busy, so Siva never books over it"], ["check", "success", "Adds appointments booked in Zella Voice to your calendar"], ["block", "plain", "Never changes or deletes your own events"]].map(([i, t, s]) => <li key={s} className="tw:flex tw:gap-3"><span aria-hidden="true" style={{ color: FILL[t] }}><Icon name={i} size="sm" /></span><span>{s}</span></li>)}</ul></div>
    <div><p className="tw:m-0 tw:pb-3 tw:text-sm tw:font-semibold">Recent activity</p><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:text-sm">{[["3 appointments added", "2 min ago"], ["Busy times updated", "17 min ago"], ["1 appointment moved", "Today, 8:40 AM"]].map(([a, w]) => <li key={a} className="tw:flex tw:justify-between tw:gap-3 tw:py-2.5"><span>{a}</span><span className={NOTE}>{w}</span></li>)}</ul></div>
    <p className={NOTE}>Disconnecting stops the sync. Appointments already in your calendar stay there.</p>
  </div>
  <SheetFooter className="tw:flex-row tw:border-t tw:border-border tw:[&>*]:flex-1"><Button variant="outline" className={cn(H, "tw:text-[var(--zella-danger)]")}>Disconnect</Button><Button className={H}>Done</Button></SheetFooter>
</SheetContent></Sheet>;

// Add integration: everything in one list, with what each needs
const Add = () => <Dialog open><DialogContent className="zv tw:gap-4 tw:sm:max-w-xl">
  <DialogHeader><DialogTitle>Add integration</DialogTitle><DialogDescription>Connect a service to Zella Voice. You can disconnect it any time.</DialogDescription></DialogHeader>
  <InputGroup className="tw:h-11"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput aria-label="Search" placeholder="Search" /></InputGroup>
  <ul className="tw:m-0 tw:max-h-96 tw:list-none tw:divide-y tw:divide-border tw:overflow-y-auto tw:p-0">{APPS.filter((a) => !["on", "open"].includes(a[5])).map(([i, t, , name, what, state]) => <li key={name} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:text-sm"><Mark name={name} icon={i} tint={t} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{name}</span><span className={cn("tw:block tw:truncate", MUTED)}>{what}</span></span>{SHOW[state][2] ? <Button variant={state === "bad" ? "default" : "outline"} className={H}>{SHOW[state][2]}</Button> : <Pill>Not available yet</Pill>}</li>)}</ul>
  <div className="tw:flex tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:pt-4"><Label htmlFor="ask">Need something else?</Label><Textarea id="ask" rows={2} placeholder="Tell us which service and what you want it to do" /><Button variant="outline" className={cn(H, "tw:self-start")}>Send request</Button></div>
</DialogContent></Dialog>;

// The admin dashboard, Operations, Integrations: the two additions (marked New), above the table that is there today
const New = () => <Badge className="tw:border-0 tw:bg-[var(--zella-primary-soft)] tw:text-foreground">New</Badge>;
const ASKED = [["HubSpot", 4], ["Square Appointments", 3], ["Vagaro", 2], ["Jobber", 2], ["Housecall Pro", 1]];
const REQUESTS = [["Example Glow Salon", "Vagaro: send new bookings to it", "Today, 10:02 AM"], ["Example Pipe Pros", "Jobber: create a job from a booked call", "Yesterday, 3:15 PM"], ["Example Smile Dental", "Send text reminders from our own number", "Dec 22, 2026"]];
const BUSINESSES = [["Example Glow Salon", "Connected", "Connected", "Website form, Google Ads", "success"], ["Example Pipe Pros", "Connected", "Action required", "Website form", "warning"], ["Example Cool Air", "Not connected", "Not connected", "None", "plain"], ["Example Smile Dental", "Connected", "Not connected", "Website form, chat", "success"]];
export function KitOpsIntegrationsNew() {
  const TAP = "tw:min-h-[var(--zella-tap-min)]", OPS = [["health", "Health"], ["golive", "Go live"], ["automations", "Automations"], ["integrations", "Integrations"]];
  return <div className="tw:flex tw:flex-col tw:gap-4">
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3"><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Operations</h1><p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Whether everything behind the scenes is working, and what is ready for go live. Updated 2:14 PM.</p></div><Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button></div>
    <nav aria-label="Operations" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">{OPS.map(([k, t]) => <a key={k} href={`/dev/mockups/ops-${k}`} aria-current={k === "integrations" ? "page" : undefined} className={cn("tw:inline-flex tw:items-center tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline", TAP, k === "integrations" ? "tw:border-[var(--zella-live)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground")}>{t}</a>)}</nav>
    <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-2">
      <Card className="tw:min-w-0 tw:gap-4"><CardHeader><div className="tw:flex tw:items-center tw:gap-2"><Title>Other CRMs businesses use</Title><New /></div><p className={cn(NOTE, "tw:pt-1.5")}>What businesses told us on their Integrations page. Build the ones asked for most.</p></CardHeader>
        <CardContent><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:p-0 tw:text-sm">{ASKED.map(([n, c]) => <li key={n} className="tw:flex tw:flex-col tw:gap-2"><span className="tw:flex tw:justify-between tw:gap-3"><span className="tw:font-medium">{n}</span><span className={MUTED}>{c} {c === 1 ? "business" : "businesses"}</span></span><Line v={(c / 4) * 100} t="info" /></li>)}</ul></CardContent></Card>
      <Card className="tw:min-w-0 tw:gap-4"><CardHeader><div className="tw:flex tw:items-center tw:gap-2"><Title>Integration requests</Title><New /></div><p className={cn(NOTE, "tw:pt-1.5")}>Notes businesses sent. Each one is a ticket in Support.</p></CardHeader>
        <CardContent><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0 tw:text-sm">{REQUESTS.map(([b, what, when]) => <li key={b} className="tw:flex tw:items-center tw:gap-3 tw:py-3 tw:first:pt-0 tw:last:pb-0"><Dot icon="add_link" tint="coral" /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{b}</span><span className={cn("tw:block tw:truncate", MUTED)}>{what}</span></span><span className={cn(NOTE, "tw:whitespace-nowrap tw:max-sm:hidden")}>{when}</span><Button variant="outline" className={TAP}>Open</Button></li>)}</ul></CardContent></Card>
    </div>
    <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">For each business, what is connected. This table is there today.</p>
    <Card className="tw:py-0"><CardContent className="tw:px-0"><Table><TableHeader><TableRow><TableHead className={HEAD}>Business</TableHead><TableHead className={HEAD}>Calendar</TableHead><TableHead className={HEAD}>Email</TableHead><TableHead className={HEAD}>Leads</TableHead><TableHead className={HEAD}>Status</TableHead></TableRow></TableHeader>
      <TableBody>{BUSINESSES.map(([b, cal, mail, leads, t]) => <TableRow key={b}><TableCell className="tw:font-medium">{b}</TableCell><TableCell className={MUTED}>{cal}</TableCell><TableCell className={mail === "Action required" ? "tw:text-[var(--zella-warning)]" : MUTED}>{mail}</TableCell><TableCell className={MUTED}>{leads}</TableCell><TableCell><Pill t={t}>{t === "warning" ? "Needs attention" : t === "success" ? "Working" : "Nothing connected"}</Pill></TableCell></TableRow>)}</TableBody></Table></CardContent></Card>
  </div>;
}

export const INTEGRATIONS_PAGE = { "integrations-page": () => <Page />, "integrations-panel": () => <Page over={<Panel />} />, "integrations-add": () => <Page over={<Add />} /> };
