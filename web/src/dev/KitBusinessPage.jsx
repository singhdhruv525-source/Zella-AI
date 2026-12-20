// Development only: the mock-up of the admin's page for ONE business, in the owner's shadcn UI Kit (20 Dec 2026).
// Owner decisions of 20 Dec 2026: the Businesses list opens one business; the business header sits on top (name, its
// industry drawn in the Zella Voice palette with its picture and icon (D-283: told apart by icon, not colour), honest status, facts, Edit setup and the more menu); under it
// one row of tabs across the top in the order of the three groups (Run it, Set up, Money and support), each warning
// beside its tab; on a phone the row scrolls sideways and the open tab is brought into view. Support tickets join
// Activity as one "Activity and support" tab, so 10 tabs.
//
// Example values are production's real ones for one test business (read only, 20 Dec 2026): Beauty & Salon, setting up
// (testing), New York time, two active owners and one suspended, one with two step sign in, no phone number, 5 inbound
// calls (Nov 3 and Nov 8, no length recorded), 16 automations (12 on, 4 paused), one location, no plan, no tickets, 35
// activity entries. The business's name is a placeholder. Emails are masked as the admin page masks them; callers'
// numbers are never shown. Every action keeps the current page's permission and confirm (business/*Tab.jsx).
//   /dev/mockups/biz-<tab>              each tab
//   /dev/mockups/biz-people-readonly    People for an admin who can only look (no businesses.manage)
import { useEffect, useRef } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import IndustryArt from "@/admin/spaces/IndustryArt.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const NAME = "Example Salon";
const IDENTITY = { art: "salon", ink: "#5C2B1F", deep: "#D0998B", tint: "#F7E7E3" };

// one row, in the groups' order: Run it, Set up, Money and support
const TABS = [
  ["overview", "Overview"], ["calls", "Calls"], ["automations", "Automations"], ["activity", "Activity and support"],
  ["locations", "Locations"], ["receptionist", "AI receptionist"], ["phone", "Phone and integrations", "No number"],
  ["people", "People"], ["configuration", "Configuration"], ["billing", "Billing", "No plan"],
];
const GROUP_START = { overview: "Run it", locations: "Set up", billing: "Money and support" };

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const Muted = ({ children, className }) => <p className={cn("tw:m-0 tw:text-sm tw:text-muted-foreground", className)}>{children}</p>;

function Box({ title, summary, action, children, className }) {
  return (
    <Card className={className}>
      <CardHeader>
        <H2>{title}</H2>
        {summary && <CardDescription>{summary}</CardDescription>}
        {action && <CardAction>{action}</CardAction>}
      </CardHeader>
      <CardContent>{children}</CardContent>
    </Card>
  );
}

// label and words on the left, the value or control on the right (the kit's settings rows)
function Rows({ rows }) {
  return (
    <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
      {rows.map(([label, value, note]) => (
        <li key={label} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-4 tw:gap-y-1 tw:py-2">
          <span className="tw:min-w-0"><span className="tw:block tw:font-medium">{label}</span>{note && <span className="tw:text-sm tw:text-muted-foreground">{note}</span>}</span>
          <span className="tw:text-sm tw:text-right">{value}</span>
        </li>
      ))}
    </ul>
  );
}

function Empty({ icon = "inbox", title, children, action }) {
  return (
    <div className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:px-4 tw:py-8 tw:text-center">
      <Icon name={icon} className="tw:text-muted-foreground" />
      <strong>{title}</strong>
      {children && <Muted className="tw:max-w-[52ch]">{children}</Muted>}
      {action}
    </div>
  );
}

function Header({ tab }) {
  const row = useRef(null);
  // the open tab is brought into view in the sideways row (phones), without moving the page
  useEffect(() => {
    const on = row.current?.querySelector('[aria-selected="true"]');
    if (on && row.current) row.current.scrollLeft = on.offsetLeft - row.current.clientWidth / 2 + on.clientWidth / 2;
  }, [tab]);
  return (
    <>
      <div><Button variant="ghost" size="sm" className="tw:-ms-2 tw:text-muted-foreground"><Icon name="arrow_back" size="sm" />Businesses</Button></div>
      <Card className="tw:gap-0 tw:overflow-clip tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
        <div className="tw:flex tw:h-24 tw:justify-end tw:bg-[var(--zella-subtle)] tw:md:h-32"><IndustryArt identity={IDENTITY} className="tw:block tw:h-full tw:w-[180px] tw:md:w-[240px]" /></div>
        <div className="tw:relative tw:px-5 tw:pb-4 tw:md:px-6">
          <div className="tw:-mt-12 tw:flex tw:size-24 tw:items-center tw:justify-center tw:rounded-full tw:border-4 tw:border-card tw:bg-[var(--zella-subtle)] tw:text-foreground" aria-hidden="true">
            <Icon name="content_cut" className="tw:text-[40px]!" />
          </div>
          <div className="tw:mt-3 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
            <div className="tw:min-w-0 tw:flex-[1_1_280px]">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">{NAME}</h1>
                <StatusBadge tone="warning">Setting up</StatusBadge>
                              </div>
              <Muted className="tw:mt-1 tw:text-base">Beauty & Salon · Workspace active · AI receptionist not answering yet</Muted>
              <ul className="tw:m-0 tw:mt-2 tw:flex tw:list-none tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:p-0 tw:text-sm tw:text-muted-foreground">
                <li className="tw:inline-flex tw:items-center tw:gap-1.5"><Icon name="schedule" size="sm" />Eastern Time, New York</li>
                <li className="tw:inline-flex tw:items-center tw:gap-1.5"><Icon name="calendar_today" size="sm" />Added Oct 23, 2026</li>
                <li className="tw:inline-flex tw:items-center tw:gap-1.5"><Icon name="credit_card" size="sm" />No plan yet</li>
              </ul>
            </div>
            <div className="tw:flex tw:shrink-0 tw:gap-2">
              <Button className={TAP}><Icon name="edit" size="sm" />Continue setup</Button>
              <Button variant="outline" size="icon" className={cn(TAP, "tw:min-w-[var(--zella-tap-min)]")} aria-label="More actions: Refresh, Suspend now, Cancel at end of month"><Icon name="more_horiz" size="sm" /></Button>
            </div>
          </div>
        </div>
        <div ref={row} className="tw:overflow-x-auto tw:border-t tw:border-border tw:px-3 tw:md:px-4">
          <div role="tablist" aria-label="Business sections" className="tw:flex tw:w-max tw:items-stretch tw:gap-1">
            {TABS.map(([slug, label, hint]) => {
              const on = slug === tab;
              return (
                <span key={slug} className="tw:flex tw:items-stretch">
                  {GROUP_START[slug] && slug !== "overview" && <span className="tw:mx-1 tw:my-3 tw:w-px tw:bg-border" aria-hidden="true" />}
                  <a href={`/dev/mockups/biz-${slug}`} role="tab" aria-selected={on} aria-label={hint ? `${label}, ${hint}` : label} title={GROUP_START[slug]}
                    className={cn("tw:-mb-px tw:inline-flex tw:h-12 tw:items-center tw:gap-1.5 tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap tw:no-underline",
                      on ? "tw:border-[var(--zella-live)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground tw:hover:text-foreground")}>
                    {label}
                    {hint && <span className="tw:rounded-full tw:bg-[var(--zella-warning-bg)] tw:px-1.5 tw:text-xs tw:font-medium tw:text-[var(--zella-warning)]">{hint}</span>}
                  </a>
                </span>
              );
            })}
          </div>
        </div>
      </Card>
    </>
  );
}

function Page({ tab, children }) {
  return <div className="tw:flex tw:flex-col tw:gap-4 tw:pb-10"><Header tab={tab} />{children}</div>;
}

/* ---------------- Run it ---------------- */

const CHECKS = [["Setup steps saved", true], ["An active owner", true], ["Opening hours", true], ["AI receptionist set up", true], ["Automations chosen", true],
  ["A phone number", false], ["Calls reach the AI receptionist", false], ["A passed test call", false], ["Verification documents", false]];

export function KitBizOverview() {
  return (
    <Page tab="overview">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
        <Box title="Ready to go live" summary="The server works out every check; these are the ones that matter most for this business.">
          <ul className="tw:m-0 tw:mt-3 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
            {CHECKS.map(([c, done]) => (
              <li key={c} className="tw:flex tw:items-center tw:gap-2">
                <Icon name={done ? "check_circle" : "radio_button_unchecked"} size="sm" className={done ? "tw:text-[var(--zella-success)]" : "tw:text-muted-foreground"} />
                <span className={done ? "tw:text-muted-foreground" : ""}>{c}</span>
              </li>
            ))}
          </ul>
        </Box>
        <div className="tw:grid tw:gap-4">
          <div className="tw:grid tw:grid-cols-2 tw:gap-4">
            {[["Calls", "5", "All time"], ["Open alerts", "0", "Nothing needs attention"], ["Open tickets", "0", "None"], ["Plan", "None", "Set it on Billing"]].map(([k, v, s]) => (
              <Card key={k} className="tw:gap-1 tw:px-5 tw:py-4"><Muted>{k}</Muted><span className="tw:text-2xl tw:font-semibold tw:tabular-nums">{v}</span><Muted>{s}</Muted></Card>
            ))}
          </div>
          <Box title="Latest activity" action={<Button variant="ghost" size="sm" className={TAP}>Activity and support</Button>}>
            <Rows rows={[["Opened for support", "Dec 12, 2:20 PM"], ["Business record changed", "Nov 15, 3:55 PM"], ["Invitation canceled", "Oct 28, 10:19 AM"]]} />
          </Box>
        </div>
      </div>
      <Muted>The Overview tab is already in the UI Kit on the live page; shown here so the row reads end to end. Which checks are done is an example; the real page shows the server's list.</Muted>
    </Page>
  );
}

const CALLS = [["Nov 8, 2026, 5:38 AM"], ["Nov 3, 2026, 1:52 PM"], ["Nov 3, 2026, 1:31 PM"], ["Nov 3, 2026, 1:23 PM"], ["Nov 3, 2026, 1:05 PM"]];
export function KitBizCalls() {
  return (
    <Page tab="calls">
      <Box title="Calls" summary="The last year, in the business's own time (Eastern Time). 5 in all. Callers' numbers are never shown."
        action={<Button variant="outline" className={TAP}>See all in AI and phone</Button>}>
        <Table>
          <TableHeader><TableRow><TableHead>When</TableHead><TableHead>Direction</TableHead><TableHead>Caller</TableHead><TableHead>Status</TableHead><TableHead>Length</TableHead><TableHead>Outcome</TableHead><TableHead /></TableRow></TableHeader>
          <TableBody>{CALLS.map(([at]) => (
            <TableRow key={at}>
              <TableCell>{at}</TableCell><TableCell>Incoming</TableCell><TableCell>A caller</TableCell>
              <TableCell><StatusBadge tone="success">Answered</StatusBadge></TableCell>
              <TableCell className="tw:text-muted-foreground">Not recorded</TableCell><TableCell className="tw:text-muted-foreground">Not set</TableCell>
              <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Open</Button></TableCell>
            </TableRow>))}</TableBody>
        </Table>
        <Muted className="tw:mt-3">Open shows the call's explainer in AI and phone. No search here: searching by digits would confirm a caller's number.</Muted>
      </Box>
    </Page>
  );
}

const AUTOS = [["Appointment reminders", true], ["Appointment confirmation", true], ["Rebooking reminder", true], ["Aftercare check in", true],
  ["Visit feedback request", true], ["Review request", true], ["Membership welcome", true], ["Membership renewal reminder", true],
  ["Membership ended", true], ["Paused membership check in", true], ["Six month check in", true], ["Long gap check in", true],
  ["New lead callback", false], ["Missed call recovery", false], ["No show follow up", false], ["After appointment follow up", false]];
export function KitBizAutomations() {
  return (
    <Page tab="automations">
      <Box title="Automations" summary="What this business sends automatically: 12 on, 4 paused. Paused ones can be resumed once the business is live. Messages go out only while texting and email are switched on for Zella Voice."
        action={<Button variant="outline" className={TAP}>Manage in Automations</Button>}>
        <ul className="tw:m-0 tw:grid tw:list-none tw:gap-x-6 tw:p-0 tw:md:grid-cols-2">
          {AUTOS.map(([n, on]) => (
            <li key={n} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-3 tw:border-b tw:border-border tw:py-2">
              <span className="tw:font-medium">{n}</span>
              <span className="tw:flex tw:items-center tw:gap-2">
                <StatusBadge tone={on ? "success" : "neutral"}>{on ? "On" : "Paused"}</StatusBadge>
                {on ? <Button variant="ghost" size="sm" className={TAP}>Pause</Button> : <span className="tw:w-[60px] tw:text-xs tw:text-muted-foreground">Resume when live</span>}
              </span>
            </li>
          ))}
        </ul>
        <Muted className="tw:mt-3">Pause and Resume ask for a reason (3 to 300 characters), need the integrations permission and are in the audit log.</Muted>
      </Box>
    </Page>
  );
}

const ACTIVITY = [
  ["Opened for support", "A Zella Voice admin, Dec 12, 2026, 2:20 PM", null, "support"],
  ["Opened for support", "A Zella Voice admin, Nov 24, 2026, 10:51 AM", null, "support"],
  ["Business record changed", "A Zella Voice admin, Nov 15, 2026, 3:55 PM", ["7 changes at once; each shows its before and after"]],
  ["Invitation canceled", "A Zella Voice admin, Oct 28, 2026, 10:19 AM", ["Owner invitation: Waiting to Canceled"]],
  ["Business record added", "Zella Voice system, Oct 25, 2026, 8:17 AM", null],
];
export function KitBizActivity() {
  return (
    <Page tab="activity">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
        <Box title="Activity" summary="Admin and system changes, each with what it was before and after. The newest 12 of 35.">
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
            {ACTIVITY.filter((a) => a[3] !== "support").map(([t, who, lines]) => (
              <li key={t + who} className="tw:py-3">
                <span className="tw:block tw:font-medium">{t}</span><Muted>{who}</Muted>
                {lines && <ul className="tw:m-0 tw:mt-1 tw:list-none tw:p-0 tw:text-sm">{lines.map((l) => <li key={l} className="tw:flex tw:items-center tw:gap-1.5"><Icon name="arrow_right_alt" size="sm" className="tw:text-muted-foreground" />{l}</li>)}</ul>}
              </li>))}
          </ul>
          <Button variant="outline" className={cn(TAP, "tw:mt-2")}>Show older</Button>
        </Box>
        <div className="tw:grid tw:content-start tw:gap-4">
          <Box title="Support tickets" summary="Requests this business sent to Zella Voice. Answering happens on Support."
            action={<Button variant="outline" className={TAP}>Open Support</Button>}>
            <Empty icon="support_agent" title="No tickets from this business" />
          </Box>
          <Box title="Support access" summary="Who opened this business, or showed its contact details, and why.">
            <Rows rows={ACTIVITY.filter((a) => a[3] === "support").map(([t, who]) => [t, "", who])} />
          </Box>
        </div>
      </div>
      <Muted>Shown only to admins who may read the audit log; the server checks again.</Muted>
    </Page>
  );
}

/* ---------------- Set up ---------------- */

export function KitBizLocations() {
  return (
    <Page tab="locations">
      <Box title="Locations" summary="Where this business works. Each location has its own phone number, hours, team and AI receptionist settings."
        action={<Button className={TAP}><Icon name="add" size="sm" />Add location</Button>}>
        <Table>
          <TableHeader><TableRow><TableHead>Location</TableHead><TableHead>Status</TableHead><TableHead>Phone number</TableHead><TableHead>Team</TableHead><TableHead /></TableRow></TableHeader>
          <TableBody>
            <TableRow>
              <TableCell><span className="tw:font-medium">Main location</span> <StatusBadge>Main</StatusBadge></TableCell>
              <TableCell><StatusBadge tone="warning">Not live yet</StatusBadge></TableCell>
              <TableCell className="tw:text-muted-foreground">No number yet</TableCell>
              <TableCell>3 people</TableCell>
              <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Manage</Button></TableCell>
            </TableRow>
          </TableBody>
        </Table>
        <Muted className="tw:mt-3">Manage opens: rename, how it gets its number, who works here, request a test call, put it live, pause, resume, make main, close (with what happens to its number).</Muted>
      </Box>
      <Muted>This tab shows only when the plan allows more than one location. This business has one, so on the real page it is hidden.</Muted>
    </Page>
  );
}

export function KitBizReceptionist() {
  return (
    <Page tab="receptionist">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Box title="Identity and voice" action={<Button variant="outline" size="sm" className={TAP}>Edit</Button>}>
          <Rows rows={[["Name it uses", "Set in setup"], ["Voice", "Chosen in setup"], ["Languages", "English"], ["Greeting", "Set in setup"]]} />
        </Box>
        <Box title="About and hours" action={<Button variant="outline" size="sm" className={TAP}>Edit</Button>}>
          <Rows rows={[["Opening hours", "Set"], ["Holidays and closed days", "None"], ["Services it can book", "Set in setup"]]} />
        </Box>
        <Box title="Answers it gives" summary="Questions and answers the AI receptionist uses." action={<Button variant="outline" size="sm" className={TAP}>Edit</Button>}>
          <Rows rows={[["Questions and answers", "From the Beauty & Salon preset"], ["Policies", "From the Beauty & Salon preset"]]} />
        </Box>
        <Box title="Rules" summary="When it transfers a call, takes a message or books." action={<Button variant="outline" size="sm" className={TAP}>Edit</Button>}>
          <Rows rows={[["Transfers to a person", "Not set"], ["Emergencies", "Takes a message and alerts the owner"], ["Booking", "Staff appointments"]]} />
        </Box>
      </div>
      <Muted>Edit opens that part in the live business edit panel; on a live business it asks first. Every save is in the audit log and reaches the next call.</Muted>
    </Page>
  );
}

export function KitBizPhone() {
  return (
    <Page tab="phone">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Box title="Zella Voice number" summary="The number callers dial." action={<Button className={TAP}>Assign a number</Button>}>
          <Empty icon="call" title="No number yet">Assign one from Telnyx, the phone carrier, or move the business's own number in. Calls can't reach the AI receptionist until then.</Empty>
        </Box>
        <Box title="Answering calls">
          <Rows rows={[["Business switched on", <StatusBadge key="a" tone="success">On</StatusBadge>], ["Calls reach the AI receptionist", <StatusBadge key="b" tone="warning">Not yet</StatusBadge>, "Needs a number"],
            ["Vapi, the voice provider", <StatusBadge key="c" tone="neutral">Not connected yet</StatusBadge>], ["Last served call", "Nov 8, 2026, 5:38 AM"]]} />
        </Box>
        <Box title="Connections" summary="What this business has connected.">
          <Rows rows={[["Calendar", "Not connected"], ["Lead sources", "None"], ["Business email", "Not tracked yet"]]} />
        </Box>
        <Box title="Texting registration" summary="Carrier registration needed before texts go out.">
          <Rows rows={[["Status", <StatusBadge key="t">Not started</StatusBadge>], ["Texts for Zella Voice", "Switched off for every business"]]} />
        </Box>
      </div>
    </Page>
  );
}

const MEMBERS = [
  ["•••@gmail.com", "Owner", "Active", "Two step on", "Nov 24, 2026", true],
  ["•••@gmail.com", "Owner", "Active", "Two step off", "Never signed in", false],
  ["•••@gmail.com", "Owner", "Suspended", "Two step off", "Never signed in", false],
];
function PeopleBody({ readOnly }) {
  return (
    <>
      {readOnly && (
        <Card className="tw:flex-row tw:items-center tw:gap-3 tw:px-5 tw:py-4">
          <Icon name="visibility" className="tw:text-muted-foreground" />
          <Muted>You can see this business's people. Changing roles, resetting two step sign in and showing contact details need the permission to manage businesses.</Muted>
        </Card>
      )}
      <Box title="Members" summary="People with access to this business's workspace. Emails are partly hidden."
        action={!readOnly && <Button variant="outline" className={TAP}><Icon name="visibility" size="sm" />Show contact details</Button>}>
        <Table>
          <TableHeader><TableRow><TableHead>Person</TableHead><TableHead>Role</TableHead><TableHead>Status</TableHead><TableHead>Two step sign in</TableHead><TableHead>Last sign in</TableHead><TableHead /></TableRow></TableHeader>
          <TableBody>{MEMBERS.map(([email, role, status, mfa, last, hasMfa], i) => (
            <TableRow key={i}>
              <TableCell className="tw:font-medium">{email}</TableCell><TableCell>{role}</TableCell>
              <TableCell><StatusBadge tone={status === "Active" ? "success" : "danger"}>{status}</StatusBadge></TableCell>
              <TableCell>{mfa}</TableCell><TableCell className="tw:text-muted-foreground">{last}</TableCell>
              <TableCell className="tw:text-right">{!readOnly && (hasMfa ? <Button variant="ghost" size="sm" className={TAP}>Reset two step sign in</Button>
                : <span className="tw:text-xs tw:text-muted-foreground">Owner: changed only by an ownership transfer</span>)}</TableCell>
            </TableRow>))}</TableBody>
        </Table>
        {!readOnly && <Muted className="tw:mt-3">Show contact details and Reset two step sign in ask for a reason (10 to 300 characters) first. The reset also asks you to confirm who is asking: their own email on file, and a call back to the business number on record.</Muted>}
      </Box>
      <Box title="Invitations" summary="Sent from setup or by the owner.">
        <Empty icon="mail" title="No invitations waiting">The last one was canceled on Oct 28, 2026.</Empty>
      </Box>
    </>
  );
}
export function KitBizPeople() { return <Page tab="people"><PeopleBody /></Page>; }
export function KitBizPeopleReadOnly() { return <Page tab="people"><PeopleBody readOnly /></Page>; }

const TERMS = [["Customer", "Client / Clients"], ["Appointment", "Appointment / Appointments"], ["Staff member", "Stylist / Stylists"], ["Service", "Service / Services"]];
const MODULES = [["Bookings", true], ["Memberships", true], ["Reviews", true], ["Gift cards", false], ["Inventory", false]];
export function KitBizConfiguration() {
  return (
    <Page tab="configuration">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Box title="Words its CRM uses" summary="From Beauty & Salon unless the business changed them." action={<Button variant="outline" size="sm" className={TAP}>Edit</Button>}>
          <Rows rows={TERMS.map(([k, v]) => [k, v])} />
        </Box>
        <Box title="Modules" summary="Only modules its industry offers. Switching one off hides it; records are kept.">
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
            {MODULES.map(([m, on]) => (
              <li key={m} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:py-2">
                <label htmlFor={`mod-${m}`} className="tw:font-medium">{m}</label><Switch id={`mod-${m}`} defaultChecked={on} />
              </li>))}
          </ul>
        </Box>
        <Box title="Industry records" summary="Record types from its industry. Switching one off hides it; records are kept." className="tw:lg:col-span-2">
          <Rows rows={[["Service menu", <Switch key="s" defaultChecked aria-label="Service menu" />], ["Client notes", <Switch key="c" defaultChecked aria-label="Client notes" />]]} />
        </Box>
      </div>
      <Muted>Module and record names here are examples; the real tab lists what production has for this business.</Muted>
    </Page>
  );
}

/* ---------------- Money and support ---------------- */

export function KitBizBilling() {
  return (
    <Page tab="billing">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Box title="Plan" summary="Prices only for admins who may see billing." action={<Button variant="outline" className={TAP}>Plan and offers</Button>}>
          <Empty icon="credit_card" title="No plan yet">The plan comes from the price list (Core, Nova, Apex or Custom), chosen in setup or by the owner. Nothing is charged until the owner pays.</Empty>
        </Box>
        <Box title="Usage this period">
          <Empty icon="monitoring" title="No billing period yet">Usage starts counting once a plan is active.</Empty>
        </Box>
        <Box title="Invoices and payments" action={<Button variant="outline" className={TAP}>All payments</Button>}>
          <Empty icon="receipt_long" title="No invoices yet" />
        </Box>
        <Box title="Billing timeline" summary="Plan changes, payments, reminders and disputes, newest first.">
          <Empty icon="history" title="Nothing yet" />
        </Box>
        <Box title="Extra locations and numbers"><Rows rows={[["Extra locations", "None"], ["Extra numbers", "None"]]} /></Box>
        <Box title="Cost and margin" summary="Zella Voice owners only."><Rows rows={[["This period", "No plan, nothing to show"]]} /></Box>
      </div>
      <Muted>Changing a plan, queuing a card reminder and handling a dispute keep their confirms and reasons, as today.</Muted>
    </Page>
  );
}
