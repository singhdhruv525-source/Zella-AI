// Mock-up only (24 Dec 2026): Settings in eight tabs across the top (owner approved the list: "Draw Settings"), without the second sidebar it has today. From the UI Kit's Settings
// pages: a card with a label and a note on the left and the control on the right, and its Save at the bottom. Sections are cards, like the receptionist's page ("Boxes like Siva").
// /dev/mockups/settings-business, -hours, -services, -phone, -customers, -integrations, -notifications and -security. Made-up data only; nothing reads or writes the server.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";
import { Act, Dot, H, MUTED, TINT, Title } from "./KitSivaPage.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const TABS = ["Business", "Hours", "Services and booking", "Phone and messages", "Customers", "Integrations", "Notifications", "Security"];
const NOTE = cn("tw:m-0 tw:text-xs", MUTED), WIDE = "tw:h-11 tw:w-full", GAP = "tw:flex tw:min-w-0 tw:flex-col tw:gap-6";
const Status = ({ tint, children }) => <Badge className={cn("tw:border-0", TINT[tint] ?? "tw:bg-[var(--zella-alt)] tw:text-foreground")}>{children}</Badge>;

const Frame = ({ tab, children }) => (
  <Shell current="settings" biz={BIZ}>
    <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Settings</h1>
    <Tabs value={tab} className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{TABS.map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}</TabsTrigger>)}</TabsList></Tabs>
    {children}
  </Shell>
);
const Two = ({ left, right }) => <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><div className={GAP}>{left}</div><div className={GAP}>{right}</div></div>;
const Box = ({ title, sub, act, actLabel, save, children }) => (
  <Card className={cn("tw:gap-4", save && "tw:pb-0")}><CardHeader><Title>{title}</Title>{sub && <CardDescription>{sub}</CardDescription>}{act && <Act label={actLabel}>{act}</Act>}</CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4">{children}</CardContent>
    {save && <div className="tw:flex tw:justify-end tw:gap-2 tw:rounded-b-xl tw:border-t tw:border-border tw:bg-muted tw:px-6 tw:py-4"><Button variant="ghost" className={H}>Discard</Button><Button className={H}>Save</Button></div>}</Card>
);
// the kit's settings row: what it is on the left, the control on the right
const Row = ({ label, note, id, children }) => <div className="tw:grid tw:items-center tw:gap-2 tw:border-b tw:border-border tw:pb-4 tw:last:border-0 tw:last:pb-2 tw:md:grid-cols-[220px_minmax(0,1fr)] tw:md:gap-6 tw:[&_[data-slot=native-select-wrapper]]:w-full"><div><Label htmlFor={id}>{label}</Label>{note && <p className={cn(NOTE, "tw:pt-1")}>{note}</p>}</div>{children}</div>;
const Rows = ({ children }) => <ul className="tw:m-0 tw:-my-2 tw:list-none tw:divide-y tw:divide-border tw:p-0">{children}</ul>;
const Item = ({ icon, tint, title, note, stack, children }) => <li className={cn("tw:flex tw:min-h-14 tw:items-center tw:gap-3 tw:py-3 tw:text-sm", stack && "tw:max-sm:flex-wrap")}>{icon && <Dot icon={icon} tint={tint} />}<span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{title}</span>{note && <span className={cn(NOTE, "tw:block tw:pt-0.5")}>{note}</span>}</span>{stack ? <span className="tw:flex tw:items-center tw:gap-3 tw:max-sm:w-full tw:max-sm:justify-between tw:max-sm:ps-12">{children}</span> : children}</li>;
const Facts = ({ rows }) => <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:text-sm">{rows.map(([l, v]) => <div key={l} className="tw:flex tw:justify-between tw:gap-4"><dt className={MUTED}>{l}</dt><dd className="tw:m-0 tw:text-end">{v}</dd></div>)}</dl>;
const Toggle = ({ label, note, on }) => <Label className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:justify-between tw:gap-4 tw:font-normal"><span>{label}{note && <span className={cn(NOTE, "tw:block tw:pt-1")}>{note}</span>}</span><Switch defaultChecked={on} /></Label>;

const Business = () => <Frame tab="Business"><Two left={
  <Box title="Business details" sub="Siva and your messages use these" save>
    <Row label="Logo" note="PNG, JPEG or WebP, up to 2 MB"><div className="tw:flex tw:items-center tw:gap-4"><span aria-hidden="true" className="tw:flex tw:size-16 tw:items-center tw:justify-center tw:rounded-full tw:bg-primary tw:text-lg tw:font-semibold tw:text-primary-foreground">ES</span><Button variant="outline" className={H}>Upload</Button></div></Row>
    <Row label="Business name" id="s-n"><Input id="s-n" className={WIDE} defaultValue="Example Salon" /></Row>
    <Row label="Legal name" note="Shown on invoices" id="s-l"><Input id="s-l" className={WIDE} defaultValue="Example Salon LLC" /></Row>
    <Row label="Phone" id="s-p"><Input id="s-p" className={WIDE} defaultValue="(212) 555-0120" /></Row>
    <Row label="Email" id="s-e"><Input id="s-e" className={WIDE} defaultValue="hello@examplesalon.test" /></Row>
    <Row label="Website" id="s-w"><Input id="s-w" className={WIDE} defaultValue="examplesalon.test" /></Row>
    <Row label="Description" note="Siva tells callers this" id="s-d"><Textarea id="s-d" rows={3} defaultValue="Hair salon for cuts, color and bridal styling." /></Row>
  </Box>} right={<>
  <Box title="Address" act="Edit" actLabel="Edit address"><p className="tw:m-0 tw:text-sm tw:leading-relaxed">120 Example Street<br />New York, NY 10001</p></Box>
  <Box title="Time zone" act="Edit" actLabel="Edit time zone"><div className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="schedule" tint="info" /><span>Eastern Time<span className={cn(NOTE, "tw:block tw:pt-0.5")}>Used for appointments, reminders and reports</span></span></div></Box>
  <Box title="Your words" sub="What your workspace calls things" act="Edit" actLabel="Edit your words"><Facts rows={[["Customer", "Client"], ["Staff member", "Stylist"], ["Appointment", "Appointment"]]} /></Box>
  <Box title="Industry"><div className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="content_cut" tint="coral" /><span>Salon and beauty<span className={cn(NOTE, "tw:block tw:pt-0.5")}>To change it, contact support</span></span></div></Box></>} /></Frame>;

const WEEK = [["Monday", 0], ["Tuesday", ["09:00", "18:00"]], ["Wednesday", ["09:00", "18:00"]], ["Thursday", ["09:00", "20:00"]], ["Friday", ["09:00", "20:00"]], ["Saturday", ["10:00", "17:00"]], ["Sunday", 0]];
const DAYS = [["Dec", "25", "Christmas Day", "Closed", "coral"], ["Dec", "31", "New Year's Eve", "Open 9 AM to 2 PM", "warning"], ["Jan", "1", "New Year's Day", "Closed", "coral"]];
const Hours = () => <Frame tab="Hours"><Two left={
  <Box title="Opening hours" sub="Siva books only in these hours" save><div className="tw:divide-y tw:divide-border">{WEEK.map(([d, t]) => <div key={d} className="tw:flex tw:min-h-16 tw:flex-wrap tw:items-center tw:gap-x-6 tw:gap-y-2 tw:py-2.5 tw:text-sm"><Label className="tw:flex tw:w-40 tw:cursor-pointer tw:items-center tw:gap-4 tw:font-medium"><Switch defaultChecked={Boolean(t)} />{d}</Label>{t ? <div className="tw:flex tw:flex-1 tw:items-center tw:gap-3"><Input type="time" className="tw:h-11 tw:max-w-40" defaultValue={t[0]} aria-label={`${d}, opens`} /><span className={MUTED}>to</span><Input type="time" className="tw:h-11 tw:max-w-40" defaultValue={t[1]} aria-label={`${d}, closes`} /><Button variant="ghost" size="icon" className="tw:ms-auto tw:size-11 tw:max-sm:hidden" aria-label={`Add hours, ${d}`}><Icon name="add" size="sm" /></Button></div> : <span className={MUTED}>Closed</span>}</div>)}</div></Box>} right={
  <Box title="Holidays and special days" act={<><Icon name="add" size="sm" />Add</>} actLabel="Add a special day"><Rows>{DAYS.map(([m, n, t, w, c]) => <li key={t} className="tw:flex tw:items-center tw:gap-4 tw:py-3 tw:text-sm"><span className={cn("tw:flex tw:size-12 tw:shrink-0 tw:flex-col tw:items-center tw:justify-center tw:rounded-lg tw:leading-tight", TINT[c])}><span className="tw:text-xs">{m}</span><span className="tw:text-base tw:font-semibold">{n}</span></span><span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")}>{w}</span></span><Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Remove ${t}`}><Icon name="close" size="sm" /></Button></li>)}</Rows></Box>} /></Frame>;

const SERVICES = [["Haircut", "45 min", "$65"], ["Color and cut", "2 hr", "$185"], ["Highlights", "2 hr 30 min", "$220"], ["Blowout", "45 min", "$55"], ["Keratin treatment", "2 hr", "$220"], ["Bridal styling", "1 hr 30 min", "From $180"]];
const Services = () => <Frame tab="Services and booking"><Two left={
  <Box title="Services" sub="Siva tells callers these prices and books these times" act={<><Icon name="add" size="sm" />Add service</>}><Table><TableHeader><TableRow className="tw:hover:bg-transparent">{["Service", "Time", "Price"].map((h, i) => <TableHead key={h} className={cn("tw:h-11 tw:text-xs", MUTED, !i && "tw:ps-0")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader><TableBody>{SERVICES.map(([n, t, p]) => <TableRow key={n}><TableCell className="tw:py-2 tw:ps-0 tw:font-medium">{n}</TableCell><TableCell>{t}</TableCell><TableCell className="tw:tabular-nums">{p}</TableCell><TableCell className="tw:w-0 tw:pe-0"><Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Actions for ${n}`}><Icon name="more_horiz" size="sm" /></Button></TableCell></TableRow>)}</TableBody></Table></Box>} right={<>
  <Box title="Booking rules" act="Edit" actLabel="Edit booking rules"><Facts rows={[["Standard appointment", "45 min"], ["Gap between", "10 min"], ["Shortest notice", "2 hours"], ["Book ahead", "Up to 60 days"], ["Times offered", "Exact time"]]} /></Box>
  <Box title="Languages" sub="Siva answers in these" act="Edit" actLabel="Edit languages"><div className="tw:flex tw:gap-2"><Status tint="info">English</Status><Status tint="success">Spanish</Status></div></Box></>} /></Frame>;

const TEMPLATES = [["event_available", "success", "Appointment confirmed", "Text"], ["alarm", "info", "Reminder", "Text and email"], ["phone_missed", "warning", "Missed call", "Text"], ["star", "coral", "Review request", "Text"]];
const Phone = () => <Frame tab="Phone and messages"><Two left={<>
  <Box title="Your channels"><Rows>
    <Item stack icon="call" tint="info" title="(555) 555-0142" note="Siva's phone number. Last call 12 minutes ago"><Status tint="success">Working</Status><Button variant="outline" className={H}>Test</Button></Item>
    <Item stack icon="sms" tint="warning" title="Texting" note="Carriers are checking your business. Usually 3 to 10 days"><Status tint="warning">In review</Status><Button variant="outline" className={H}>View</Button></Item>
    <Item stack icon="mail" tint="success" title="hello@examplesalon.test" note="Customer emails come from this address"><Status tint="success">Connected</Status><Button variant="outline" className={H}>Change</Button></Item></Rows></Box>
  <Box title="Message templates" sub="What Zella Voice sends for you"><Rows>{TEMPLATES.map(([i, t, n, c]) => <Item key={n} icon={i} tint={t} title={n} note={c}><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label={`View ${n}`}>View</Button></Item>)}</Rows></Box></>} right={<>
  <Box title="Call recording"><Toggle label="Staff can listen" note="Owners, admins and managers always can" /><Facts rows={[["Recordings kept", "30 days"], ["Transcripts kept", "90 days"]]} /></Box>
  <Box title="Review link" sub="Sent after a visit"><Input className={WIDE} aria-label="Review link" defaultValue="g.page/example-salon/review" /><Button variant="outline" className={cn(H, "tw:self-start")}>Save</Button></Box>
  <Box title="Rules for every message"><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0 tw:text-sm">{["Opt outs are always followed", "No texts late at night", "Never the same message twice"].map((t) => <li key={t} className="tw:flex tw:items-center tw:gap-3"><Icon name="check_circle" size="sm" className="tw:text-[var(--zella-success)]" />{t}</li>)}</ul></Box></>} /></Frame>;

const Customers = () => <Frame tab="Customers"><Two left={<>
  <Box title="New leads" sub="Who gets a lead when it comes in" act={<><Icon name="add" size="sm" />Add rule</>}><Rows>
    <Item icon="priority_high" tint="coral" title="Says it is urgent" note="Goes to Maya, marked as high priority"><Switch defaultChecked aria-label="Says it is urgent" /></Item>
    <Item icon="language" tint="info" title="Comes from the website" note="Goes to Theo"><Switch defaultChecked aria-label="Comes from the website" /></Item>
    <Item icon="group" tint="success" title="Everyone else" note="Shared in turn between stylists"><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")}>Change</Button></Item></Rows></Box>
  <Box title="Questions for new leads" sub="Siva asks these. A wrong answer marks the lead as not a fit" act={<><Icon name="add" size="sm" />Add question</>}><Rows>
    <Item title="Have you visited us before?" note="Optional"><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label="Edit: Have you visited us before?">Edit</Button></Item>
    <Item title="Which service do you want?" note="Required"><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label="Edit: Which service do you want?">Edit</Button></Item></Rows></Box></>} right={<>
  <Box title="Extra fields" sub="Kept on each client" act={<><Icon name="add" size="sm" />Add</>} actLabel="Add an extra field"><Facts rows={[["Hair type", "Choice"], ["Color formula", "Text"], ["Allergies", "Text"]]} /></Box>
  <Box title="Website form"><div className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="web" tint="info" /><span className="tw:flex-1">Contact form<span className={cn(NOTE, "tw:block tw:pt-0.5")}>14 leads this month</span></span><Status tint="success">On</Status></div><Button variant="outline" className={H}><Icon name="code" size="sm" />Copy code</Button></Box>
  <Box title="Export" sub="Your clients, calls and bookings as files"><Button variant="outline" className={H}><Icon name="download" size="sm" />Export data</Button></Box></>} /></Frame>;

const APPS = [["calendar_month", "info", "Google Calendar", "Appointments in both calendars", "Maya, Theo"], ["event", "info", "Outlook Calendar", "Appointments in both calendars", null], ["mail", "coral", "Gmail", "Sends your customer emails", "hello@examplesalon.test"], ["forward_to_inbox", "info", "Outlook email", "Sends your customer emails", null], ["campaign", "warning", "Google Ads leads", "New leads from your ads", null], ["thumb_up", "success", "Facebook and Instagram", "New leads and messages", null]];
const Integrations = () => <Frame tab="Integrations"><div className="tw:grid tw:gap-6 tw:md:grid-cols-2 tw:xl:grid-cols-3">{APPS.map(([i, t, n, w, who]) => <Card key={n} className="tw:gap-4"><CardHeader className="tw:flex tw:items-start tw:justify-between tw:gap-3"><Dot icon={i} tint={t} />{who && <Status tint="success">Connected</Status>}</CardHeader><CardContent className="tw:flex tw:flex-1 tw:flex-col tw:gap-4"><div><h2 className="tw:m-0 tw:text-base tw:font-semibold">{n}</h2><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>{w}</p></div><p className={NOTE}>{who ?? "Not connected"}</p><Button variant="outline" className={cn(H, "tw:mt-auto tw:self-start")}>{who ? "Manage" : "Connect"}</Button></CardContent></Card>)}</div></Frame>;

const TOLD = [["support_agent", "coral", "A caller needs a person", "Owner and admins", "App and text"], ["event_available", "success", "A new booking", "The stylist booked", "App"], ["phone_callback", "info", "A callback to make", "Who it is assigned to", "App"], ["sms_failed", "warning", "A message wasn't sent", "Owner and admins", "App"], ["event_busy", "info", "Time off requested", "Owner, admins and managers", "App"]];
const Notifications = () => <Frame tab="Notifications"><Two left={
  <Box title="Who is told"><Table><TableHeader><TableRow className="tw:hover:bg-transparent">{["When", "Who", "How"].map((h, i) => <TableHead key={h} className={cn("tw:h-11 tw:text-xs", MUTED, !i && "tw:ps-0")}>{h}</TableHead>)}</TableRow></TableHeader><TableBody>{TOLD.map(([i, t, w, who, how]) => <TableRow key={w}><TableCell className="tw:py-3 tw:ps-0"><span className="tw:flex tw:items-center tw:gap-3 tw:font-medium"><Dot icon={i} tint={t} />{w}</span></TableCell><TableCell>{who}</TableCell><TableCell className={MUTED}>{how}</TableCell></TableRow>)}</TableBody></Table></Box>} right={<>
  <Box title="Daily report" save><Toggle label="Send every day" on /><div className="tw:grid tw:gap-4 tw:[&_[data-slot=native-select-wrapper]]:w-full"><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="s-t">Time</Label><Input id="s-t" type="time" className={WIDE} defaultValue="18:00" /></div><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="s-to">Send to</Label><NativeSelect id="s-to" className={WIDE}><NativeSelectOption>Owner and admins</NativeSelectOption></NativeSelect></div></div></Box>
  <Box title="Usage alerts" sub="Minutes, texts and emails"><div className="tw:flex tw:gap-6">{["80% used", "100% used"].map((t) => <Label key={t} className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:font-normal"><Checkbox defaultChecked disabled />{t}</Label>)}</div><p className={NOTE}>Always sent to the owner</p></Box></>} /></Frame>;

const LOG = [["person_add", "success", "Nora joined the team", "Olive Example", "Today, 9:12 AM"], ["schedule", "info", "Opening hours changed", "Maya Example", "Yesterday, 4:40 PM"], ["download", "warning", "Clients exported", "Olive Example", "Dec 21, 11:05 AM"], ["key", "coral", "Theo's role changed to Manager", "Olive Example", "Dec 19, 2:30 PM"]];
const Security = () => <Frame tab="Security"><Two left={<>
  <Box title="Approvals" sub="Needs a yes from a second person"><Rows><Item stack icon="person_remove" tint="warning" title="Erase a client's data" note="Asked by Maya, 2 hours ago"><Button variant="ghost" className={H}>Decline</Button><Button className={H}>Approve</Button></Item></Rows></Box>
  <Box title="Security log" act="View all" actLabel="View the whole security log"><ol className="tw:m-0 tw:list-none tw:p-0">{LOG.map(([i, t, w, who, at], n) => <li key={w} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)_auto] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><Dot icon={i} tint={t} />{n < LOG.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div><p className={cn("tw:m-0 tw:text-sm", n < LOG.length - 1 && "tw:pb-6")}><span className="tw:font-medium">{w}</span><span className={cn("tw:block tw:pt-0.5", MUTED)}>{who}</span></p><span className={cn(NOTE, "tw:leading-5")}>{at}</span></li>)}</ol></Box></>} right={<>
  <Box title="Support access"><div className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="lock" tint="success" /><span>No access now<span className={cn(NOTE, "tw:block tw:pt-0.5")}>Opens for 2 hours when you ask for help</span></span></div></Box>
  <Box title="Privacy" act="Requests" actLabel="Customer data requests"><Facts rows={[["Recordings", "30 days"], ["Transcripts", "90 days"], ["Data requests", "None open"]]} /></Box>
  <Box title="Policies"><Rows>{["Terms of service", "Privacy policy"].map((t) => <Item key={t} title={t} note="Accepted Sep 9, 2026"><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label={`Read: ${t}`}>Read</Button></Item>)}</Rows></Box>
  <Box title="Delete this business"><p className={cn("tw:m-0 tw:text-sm", MUTED)}>Everything is deleted 30 days after we confirm.</p><Button variant="outline" className={cn(H, "tw:self-start tw:text-destructive")}>Delete business</Button></Box></>} /></Frame>;

export const SETTINGS_PAGE = { "settings-business": Business, "settings-hours": Hours, "settings-services": Services, "settings-phone": Phone, "settings-customers": Customers, "settings-integrations": Integrations, "settings-notifications": Notifications, "settings-security": Security };
