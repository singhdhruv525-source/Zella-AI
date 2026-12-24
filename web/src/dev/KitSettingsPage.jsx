// Mock-up only (24 Dec 2026): Settings on the UI Kit's own Settings page (owner: "there is a setting page in shadcn"): a plain menu with icons on the left, and beside it one column
// of cards whose rows have a label and a note on the left and the control on the right, with Reset and Save changes in the card's footer. The first drawing had eight tabs across the top.
// /dev/mockups/settings-business, -hours, -services, -phone, -customers, -integrations, -notifications and -security. Made-up data only; nothing reads or writes the server.
import { cn } from "@/lib/utils";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";
import { Act, Dot, H, MUTED, TINT, Title } from "./KitSivaPage.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const MENU = [["storefront", "Business"], ["schedule", "Hours"], ["event_available", "Services and booking"], ["call", "Phone and messages"], ["group", "Customers"], ["extension", "Integrations"], ["notifications", "Notifications"], ["shield", "Security"]];
const NOTE = cn("tw:m-0 tw:text-xs", MUTED), WIDE = "tw:h-11 tw:w-full", GAP = "tw:flex tw:min-w-0 tw:flex-col tw:gap-6";
const Status = ({ tint, children }) => <Badge className={cn("tw:border-0", TINT[tint] ?? "tw:bg-[var(--zella-alt)] tw:text-foreground")}>{children}</Badge>;

const Frame = ({ tab, children }) => (
  <Shell current="settings" biz={BIZ}>
    <div className="tw:mx-auto tw:flex tw:w-full tw:max-w-[1080px] tw:flex-col tw:gap-6">
      <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Settings</h1><p className={cn("tw:m-0 tw:pt-1 tw:text-sm", MUTED)}>Manage your business, bookings, messages and security.</p></div>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[210px_minmax(0,1fr)]">
        <nav aria-label="Settings" className="tw:flex tw:min-w-0 tw:gap-1 tw:overflow-x-auto tw:lg:flex-col">{MENU.map(([icon, t]) => <Button key={t} variant="ghost" aria-current={t === tab ? "page" : undefined} className={cn("tw:h-11 tw:shrink-0 tw:justify-start tw:gap-3 tw:px-3 tw:font-normal", t === tab ? "tw:bg-[var(--zella-primary-soft)] tw:font-medium" : MUTED)}><Icon name={icon} size="sm" />{t}</Button>)}</nav>
        <div className={GAP}>{children}</div>
      </div>
    </div>
  </Shell>
);
const Box = ({ title, sub, act, actLabel, save, children }) => (
  <Card className={cn("tw:gap-4", save && "tw:pb-0")}><CardHeader><Title>{title}</Title>{sub && <CardDescription>{sub}</CardDescription>}{act && <Act label={actLabel}>{act}</Act>}</CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4">{children}</CardContent>
    {save && <div className="tw:flex tw:justify-end tw:gap-2 tw:rounded-b-xl tw:border-t tw:border-border tw:bg-muted tw:px-6 tw:py-4"><Button variant="ghost" className={H}>Reset</Button><Button className={H}>Save changes</Button></div>}</Card>
);
// the kit's settings row: what it is on the left, the control on the right
const Row = ({ label, note, id, children }) => <div className="tw:grid tw:items-center tw:gap-2 tw:border-b tw:border-border tw:pb-4 tw:last:border-0 tw:last:pb-2 tw:md:grid-cols-[220px_minmax(0,1fr)] tw:md:gap-6 tw:[&_[data-slot=native-select-wrapper]]:w-full"><div><Label htmlFor={id}>{label}</Label>{note && <p className={cn(NOTE, "tw:pt-1")}>{note}</p>}</div>{children}</div>;
const Rows = ({ children }) => <ul className="tw:m-0 tw:-my-2 tw:list-none tw:divide-y tw:divide-border tw:p-0">{children}</ul>;
const Item = ({ icon, tint, title, note, stack, children }) => <li className={cn("tw:flex tw:min-h-14 tw:items-center tw:gap-3 tw:py-3 tw:text-sm", stack && "tw:max-sm:flex-wrap")}>{icon && <Dot icon={icon} tint={tint} />}<span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{title}</span>{note && <span className={cn(NOTE, "tw:block tw:pt-0.5")}>{note}</span>}</span>{stack ? <span className="tw:flex tw:items-center tw:gap-3 tw:max-sm:w-full tw:max-sm:justify-between tw:max-sm:ps-12">{children}</span> : children}</li>;
const Text = ({ children }) => <p className="tw:m-0 tw:text-sm">{children}</p>;
const Flip = ({ label, note, on, off }) => <Label className="tw:flex tw:cursor-pointer tw:items-center tw:justify-between tw:gap-6 tw:border-b tw:border-border tw:pb-4 tw:font-normal tw:last:border-0 tw:last:pb-2"><span><span className="tw:font-medium">{label}</span>{note && <span className={cn(NOTE, "tw:block tw:pt-1")}>{note}</span>}</span><Switch defaultChecked={on} disabled={off} /></Label>;
const Pick = ({ id, options }) => <NativeSelect id={id} className={WIDE}>{options.map((o) => <NativeSelectOption key={o}>{o}</NativeSelectOption>)}</NativeSelect>;
const Do = ({ label, note, icon, children }) => <Row label={label} note={note}><Button variant="outline" className={cn(H, "tw:justify-self-start")}>{icon && <Icon name={icon} size="sm" />}{children}</Button></Row>;

const Business = () => <Frame tab="Business">
  <Box title="Business details" sub="Siva and your messages use these" save>
    <Row label="Logo" note="PNG, JPEG or WebP, up to 2 MB"><div className="tw:flex tw:items-center tw:gap-4"><span aria-hidden="true" className="tw:flex tw:size-14 tw:items-center tw:justify-center tw:rounded-full tw:bg-primary tw:font-semibold tw:text-primary-foreground">ES</span><Button variant="outline" className={H}>Upload</Button></div></Row>
    <Row label="Business name" id="s-n"><Input id="s-n" className={WIDE} defaultValue="Example Salon" /></Row>
    <Row label="Legal name" note="Shown on invoices" id="s-l"><Input id="s-l" className={WIDE} defaultValue="Example Salon LLC" /></Row>
    <Row label="Phone" id="s-p"><Input id="s-p" className={WIDE} defaultValue="(212) 555-0120" /></Row>
    <Row label="Email" id="s-e"><Input id="s-e" className={WIDE} defaultValue="hello@examplesalon.test" /></Row>
    <Row label="Website" id="s-w"><Input id="s-w" className={WIDE} defaultValue="examplesalon.test" /></Row>
    <Row label="Description" note="Siva tells callers this" id="s-d"><Textarea id="s-d" rows={3} defaultValue="Hair salon for cuts, color and bridal styling." /></Row>
    <Row label="Industry" note="To change it, contact support"><Text>Salon and beauty</Text></Row></Box>
  <Box title="Location" save>
    <Row label="Street address" id="s-a"><Input id="s-a" className={WIDE} defaultValue="120 Example Street" /></Row>
    <Row label="City, state and ZIP"><div className="tw:grid tw:grid-cols-[minmax(0,1fr)_80px_110px] tw:gap-3"><Input className={H} aria-label="City" defaultValue="New York" /><Input className={H} aria-label="State" defaultValue="NY" /><Input className={H} aria-label="ZIP code" defaultValue="10001" /></div></Row>
    <Row label="Time zone" note="For appointments, reminders and reports" id="s-z"><Pick id="s-z" options={["Eastern Time"]} /></Row></Box>
  <Box title="Your words" sub="What your workspace calls things" save>
    <Row label="Customer" id="s-c"><Input id="s-c" className={WIDE} defaultValue="Client" /></Row><Row label="Staff member" id="s-s"><Input id="s-s" className={WIDE} defaultValue="Stylist" /></Row><Row label="Appointment" id="s-ap"><Input id="s-ap" className={WIDE} defaultValue="Appointment" /></Row></Box></Frame>;

const WEEK = [["Monday", 0], ["Tuesday", ["09:00", "18:00"]], ["Wednesday", ["09:00", "18:00"]], ["Thursday", ["09:00", "20:00"]], ["Friday", ["09:00", "20:00"]], ["Saturday", ["10:00", "17:00"]], ["Sunday", 0]];
const DAYS = [["Dec", "25", "Christmas Day", "Closed", "coral"], ["Dec", "31", "New Year's Eve", "Open 9 AM to 2 PM", "warning"], ["Jan", "1", "New Year's Day", "Closed", "coral"]];
const Hours = () => <Frame tab="Hours">
  <Box title="Opening hours" sub="Siva books only in these hours" save><div className="tw:divide-y tw:divide-border">{WEEK.map(([d, t]) => <div key={d} className="tw:flex tw:min-h-16 tw:flex-wrap tw:items-center tw:gap-x-6 tw:gap-y-2 tw:py-2.5 tw:text-sm"><Label className="tw:flex tw:w-40 tw:cursor-pointer tw:items-center tw:gap-4 tw:font-medium"><Switch defaultChecked={Boolean(t)} />{d}</Label>{t ? <div className="tw:flex tw:flex-1 tw:items-center tw:gap-3"><Input type="time" className="tw:h-11 tw:max-w-40" defaultValue={t[0]} aria-label={`${d}, opens`} /><span className={MUTED}>to</span><Input type="time" className="tw:h-11 tw:max-w-40" defaultValue={t[1]} aria-label={`${d}, closes`} /><Button variant="ghost" size="icon" className="tw:ms-auto tw:size-11 tw:max-sm:hidden" aria-label={`Add hours, ${d}`}><Icon name="add" size="sm" /></Button></div> : <span className={MUTED}>Closed</span>}</div>)}</div></Box>
  <Box title="Holidays and special days" act={<><Icon name="add" size="sm" />Add</>} actLabel="Add a special day"><Rows>{DAYS.map(([m, n, t, w, c]) => <li key={t} className="tw:flex tw:items-center tw:gap-4 tw:py-3 tw:text-sm"><span className={cn("tw:flex tw:size-12 tw:shrink-0 tw:flex-col tw:items-center tw:justify-center tw:rounded-lg tw:leading-tight", TINT[c])}><span className="tw:text-xs">{m}</span><span className="tw:text-base tw:font-semibold">{n}</span></span><span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")}>{w}</span></span><Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Remove ${t}`}><Icon name="close" size="sm" /></Button></li>)}</Rows></Box></Frame>;

const SERVICES = [["Haircut", "45 min", "$65"], ["Color and cut", "2 hr", "$185"], ["Highlights", "2 hr 30 min", "$220"], ["Blowout", "45 min", "$55"], ["Keratin treatment", "2 hr", "$220"], ["Bridal styling", "1 hr 30 min", "From $180"]];
const Services = () => <Frame tab="Services and booking">
  <Box title="Services" sub="Siva tells callers these prices and books these times" act={<><Icon name="add" size="sm" />Add service</>}><Table><TableHeader><TableRow className="tw:hover:bg-transparent">{["Service", "Time", "Price"].map((h, i) => <TableHead key={h} className={cn("tw:h-11 tw:text-xs", MUTED, !i && "tw:ps-0")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader><TableBody>{SERVICES.map(([n, t, p]) => <TableRow key={n}><TableCell className="tw:py-2 tw:ps-0 tw:font-medium">{n}</TableCell><TableCell>{t}</TableCell><TableCell className="tw:tabular-nums">{p}</TableCell><TableCell className="tw:w-0 tw:pe-0"><Button variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Actions for ${n}`}><Icon name="more_horiz" size="sm" /></Button></TableCell></TableRow>)}</TableBody></Table></Box>
  <Box title="Booking rules" sub="Used for every time offered to a client" save>
    <Row label="Standard appointment" note="In minutes" id="b-1"><Input id="b-1" type="number" className={WIDE} defaultValue="45" /></Row><Row label="Gap between appointments" note="In minutes" id="b-2"><Input id="b-2" type="number" className={WIDE} defaultValue="10" /></Row>
    <Row label="Shortest notice" note="In hours" id="b-3"><Input id="b-3" type="number" className={WIDE} defaultValue="2" /></Row><Row label="Book ahead" note="In days" id="b-4"><Input id="b-4" type="number" className={WIDE} defaultValue="60" /></Row><Row label="Times offered" id="b-5"><Pick id="b-5" options={["An exact time"]} /></Row></Box>
  <Box title="Languages" sub="Siva answers in these" save><Flip label="English" on /><Flip label="Spanish" on /></Box></Frame>;

const TEMPLATES = [["event_available", "success", "Appointment confirmed", "Text"], ["alarm", "info", "Reminder", "Text and email"], ["phone_missed", "warning", "Missed call", "Text"], ["star", "coral", "Review request", "Text"]];
const Phone = () => <Frame tab="Phone and messages">
  <Box title="Your channels"><Rows>
    <Item stack icon="call" tint="info" title="(555) 555-0142" note="Siva's phone number. Last call 12 minutes ago"><Status tint="success">Working</Status><Button variant="outline" className={H}>Test</Button></Item>
    <Item stack icon="sms" tint="warning" title="Texting" note="Carriers are checking your business. Usually 3 to 10 days"><Status tint="warning">In review</Status><Button variant="outline" className={H}>View</Button></Item>
    <Item stack icon="mail" tint="success" title="hello@examplesalon.test" note="Customer emails come from this address"><Status tint="success">Connected</Status><Button variant="outline" className={H}>Change</Button></Item></Rows></Box>
  <Box title="Message templates" sub="Opt outs are always followed, and no texts go out late at night"><Rows>{TEMPLATES.map(([i, t, n, c]) => <Item key={n} icon={i} tint={t} title={n} note={c}><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label={`View ${n}`}>View</Button></Item>)}</Rows></Box>
  <Box title="Call recording"><Flip label="Staff can listen" note="Owners, admins and managers always can" /><Row label="Recordings kept"><Text>30 days</Text></Row><Row label="Transcripts kept"><Text>90 days</Text></Row></Box>
  <Box title="Reviews" save><Row label="Review link" note="Sent after a visit" id="s-r"><Input id="s-r" className={WIDE} defaultValue="g.page/example-salon/review" /></Row></Box></Frame>;

const Customers = () => <Frame tab="Customers">
  <Box title="New leads" sub="Who gets a lead when it comes in" act={<><Icon name="add" size="sm" />Add rule</>}><Rows>
    <Item icon="priority_high" tint="coral" title="Says it is urgent" note="Goes to Maya, marked as high priority"><Switch defaultChecked aria-label="Says it is urgent" /></Item>
    <Item icon="language" tint="info" title="Comes from the website" note="Goes to Theo"><Switch defaultChecked aria-label="Comes from the website" /></Item>
    <Item icon="group" tint="success" title="Everyone else" note="Shared in turn between stylists"><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")}>Change</Button></Item></Rows></Box>
  <Box title="Questions for new leads" sub="Siva asks these. A wrong answer marks the lead as not a fit" act={<><Icon name="add" size="sm" />Add question</>}><Rows>
    <Item title="Have you visited us before?" note="Optional"><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label="Edit: Have you visited us before?">Edit</Button></Item>
    <Item title="Which service do you want?" note="Required"><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label="Edit: Which service do you want?">Edit</Button></Item></Rows></Box>
  <Box title="Extra fields" sub="Kept on each client" act={<><Icon name="add" size="sm" />Add field</>}><Rows>{[["Hair type", "Choice from a list"], ["Color formula", "Text"], ["Allergies", "Text"]].map(([t, n]) => <Item key={t} title={t} note={n}><Button variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label={`Edit ${t}`}>Edit</Button></Item>)}</Rows></Box>
  <Box title="Website form and export"><Flip label="Contact form on your website" note="14 leads this month" on /><Do label="Form code" note="Paste it into your website" icon="content_copy">Copy code</Do><Do label="Export" note="Clients, calls and bookings as files" icon="download">Export data</Do></Box></Frame>;

const APPS = [["calendar_month", "info", "Google Calendar", "Appointments in both calendars", "Maya, Theo"], ["event", "info", "Outlook Calendar", "Appointments in both calendars", null], ["mail", "coral", "Gmail", "Sends your customer emails", "hello@examplesalon.test"], ["forward_to_inbox", "info", "Outlook email", "Sends your customer emails", null], ["campaign", "warning", "Google Ads leads", "New leads from your ads", null], ["thumb_up", "success", "Facebook and Instagram", "New leads and messages", null]];
const Integrations = () => <Frame tab="Integrations">{[["Calendars", 0, 2], ["Email", 2, 4], ["Leads", 4, 6]].map(([title, a, b]) => <Box key={title} title={title}><Rows>{APPS.slice(a, b).map(([i, t, n, w, who]) => <Item stack key={n} icon={i} tint={t} title={n} note={who ? `${w}. ${who}` : w}><Status tint={who ? "success" : "plain"}>{who ? "Connected" : "Not connected"}</Status><Button variant="outline" className={H} aria-label={`${who ? "Manage" : "Connect"} ${n}`}>{who ? "Manage" : "Connect"}</Button></Item>)}</Rows></Box>)}</Frame>;

const TOLD = [["A caller needs a person", "Owner and admins, in the app and by text"], ["A new booking", "The stylist booked, in the app"], ["A callback to make", "Who it is assigned to, in the app"], ["A message wasn't sent", "Owner and admins, in the app"], ["Time off requested", "Owner, admins and managers, in the app"]];
const Notifications = () => <Frame tab="Notifications">
  <Box title="Who is told">{TOLD.map(([w, who]) => <Row key={w} label={w}><Text>{who}</Text></Row>)}</Box>
  <Box title="Daily report" sub="Calls, bookings and leads of the day" save><Flip label="Send every day" on /><Row label="Time" id="s-t"><Input id="s-t" type="time" className={WIDE} defaultValue="18:00" /></Row><Row label="Send to" id="s-to"><Pick id="s-to" options={["Owner and admins"]} /></Row></Box>
  <Box title="Usage alerts" sub="Minutes, texts and emails. Always sent to the owner"><Flip label="80% used" on off /><Flip label="100% used" on off /></Box></Frame>;

const LOG = [["person_add", "success", "Nora joined the team", "Olive Example", "Today, 9:12 AM"], ["schedule", "info", "Opening hours changed", "Maya Example", "Yesterday, 4:40 PM"], ["download", "warning", "Clients exported", "Olive Example", "Dec 21, 11:05 AM"], ["key", "coral", "Theo's role changed to Manager", "Olive Example", "Dec 19, 2:30 PM"]];
const Security = () => <Frame tab="Security">
  <Box title="Approvals" sub="Needs a yes from a second person"><Rows><Item stack icon="person_remove" tint="warning" title="Erase a client's data" note="Asked by Maya, 2 hours ago"><Button variant="ghost" className={H}>Decline</Button><Button className={H}>Approve</Button></Item></Rows></Box>
  <Box title="Security log" act="View all" actLabel="View the whole security log"><ol className="tw:m-0 tw:list-none tw:p-0">{LOG.map(([i, t, w, who, at], n) => <li key={w} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)_auto] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><Dot icon={i} tint={t} />{n < LOG.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div><p className={cn("tw:m-0 tw:text-sm", n < LOG.length - 1 && "tw:pb-6")}><span className="tw:font-medium">{w}</span><span className={cn("tw:block tw:pt-0.5", MUTED)}>{who}</span></p><span className={cn(NOTE, "tw:leading-5")}>{at}</span></li>)}</ol></Box>
  <Box title="Privacy and access">
    <Row label="Support access" note="Opens for 2 hours when you ask for help"><Text>No access now</Text></Row><Row label="Recordings kept"><Text>30 days</Text></Row><Row label="Transcripts kept"><Text>90 days</Text></Row><Do label="Customer data requests" note="None open">View requests</Do></Box>
  <Box title="Policies">{["Terms of service", "Privacy policy"].map((t) => <Do key={t} label={t} note="Accepted Sep 9, 2026">Read</Do>)}</Box>
  <Box title="Delete this business"><Row label="Delete everything" note="30 days after we confirm"><Button variant="outline" className={cn(H, "tw:justify-self-start tw:text-destructive")}>Delete business</Button></Row></Box></Frame>;

export const SETTINGS_PAGE = { "settings-business": Business, "settings-hours": Hours, "settings-services": Services, "settings-phone": Phone, "settings-customers": Customers, "settings-integrations": Integrations, "settings-notifications": Notifications, "settings-security": Security };
