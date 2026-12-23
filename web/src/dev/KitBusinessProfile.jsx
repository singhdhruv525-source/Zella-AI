// Mock-up only: one business's page laid out like the kit's User Profile page, in its two lives.
//   /dev/mockups/business-profile        before it goes live: the setup checklist leads
//   /dev/mockups/business-profile-live   after it goes live: how it is running leads
// Static example data; the real page keeps its reads and actions. Every live fact shown here is one the page already
// reads (business_detail: calls, usage, numbers, alerts, assistant delivery status, routing, plan, tickets, integrations,
// activity; zella_admin_calls for recent calls). Caller numbers are never shown here.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Progress } from "@/components/ui/progress";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const SETUP = {
  badges: [["warning", "Setting up"], ["neutral", "12 of 14 checks open"]],
  line: "Plumbing · Workspace active · AI receptionist off",
  tabs: [["Overview"], ["Calls", "0"], ["Automations"], ["Activity"], ["AI receptionist", "!", "Not set up"], ["Phone and integrations", "!", "No number"],
    ["People", "!", "No owner"], ["Configuration"], ["Locations"], ["Billing"], ["Support"]],
  stats: [["Owner", "No owner yet", "Invite one from People"], ["Plan", "No plan", "Set it on Billing"],
    ["Phone number", "None yet", "Assign on Phone and integrations"], ["Calls", "0", "No calls yet"]],
  activity: [["Saved the setup steps", "Business and owner details", "49 minutes ago"], ["Chose the industry", "Plumbing", "1 hour ago"],
    ["Created the business", "Plumbing, America/New_York", "1 hour ago"]],
};
const LIVE = {
  badges: [["success", "Live"]],
  line: "Plumbing · Workspace active · AI receptionist answering",
  tabs: [["Overview"], ["Calls", "128"], ["Automations"], ["Activity"], ["AI receptionist"], ["Phone and integrations"],
    ["People", "3"], ["Configuration"], ["Locations"], ["Billing"], ["Support", "1"]],
  // the four cards the real page draws (business/vitals.js liveTiles): there is no 30 day or answered by the AI count
  stats: [["Calls, last 30 days", "128", "1,284 all time"], ["Answered by the AI", "119", "93% of calls"],
    ["Open support tickets", "1", "Open or in progress"], ["Open alerts", "0", "Nothing needs attention"]],
  activity: [["Owner changed opening hours", "Saturday now 9 AM to 1 PM", "2 hours ago"], ["Plan renewed", "Nova plan, monthly", "Dec 1, 2026"],
    ["Staff member added", "Second technician", "Nov 28, 2026"]],
};
const CHECKS = [
  ["Setup steps saved", true], ["Invite the owner", false], ["Add opening hours", false], ["Assign a phone number", false],
  ["Set up the AI receptionist", false], ["Pass a test call", false],
];
const HEALTH = [
  ["AI receptionist", "Answering calls"], ["Phone line", "Connected, last call 14 minutes ago"],
  ["Calls the AI couldn't take", "None in the last 7 days"], ["Transfers to a person", "Owner, weekdays 8 AM to 6 PM"],
  ["Google Calendar", "Connected"], ["Last test call", "Passed on Dec 2, 2026"],
];
const CALLS = [["Today, 10:42 AM", "Booked an appointment", "3 min"], ["Today, 9:15 AM", "Took a message", "2 min"],
  ["Yesterday, 4:58 PM", "Transferred to the owner", "1 min"], ["Yesterday, 11:20 AM", "Answered a question", "2 min"]];
const INFO = [
  ["Legal name", "Not set"], ["Industry", "Plumbing"], ["Time zone", "America/New_York"], ["Business email", "Not set"],
  ["Business phone", "Not set"], ["Website", "Not set"], ["Address", "US"],
];

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
function Meta({ icon, children }) {
  return <span className="tw:inline-flex tw:items-center tw:gap-1.5"><Icon name={icon} size="sm" />{children}</span>;
}

function GoLive() {
  return (
    <Card>
      <CardHeader>
        <H2>Ready to go live</H2>
        <CardDescription>2 of 14 checks done</CardDescription>
        <CardAction className="tw:font-semibold tw:tabular-nums">14%</CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-3">
        <Progress value={14} aria-label="Ready to go live" />
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
          {CHECKS.map(([c, done]) => (
            <li key={c} className="tw:flex tw:items-center tw:gap-2">
              <Icon name={done ? "check_circle" : "radio_button_unchecked"} size="sm" className={done ? "tw:text-[var(--zella-success)]" : "tw:text-muted-foreground"} />
              <span className={done ? "tw:text-muted-foreground tw:line-through" : ""}>{c}</span>
            </li>
          ))}
        </ul>
        <Button variant="outline" className="tw:self-start">See all 14 checks</Button>
      </CardContent>
    </Card>
  );
}

function Health() {
  return (
    <Card>
      <CardHeader>
        <H2>How it's running</H2>
        <CardDescription>Checked 2 minutes ago</CardDescription>
      </CardHeader>
      <CardContent>
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
          {HEALTH.map(([k, val]) => (
            <li key={k} className="tw:flex tw:items-start tw:gap-2">
              <Icon name="check_circle" size="sm" className="tw:mt-0.5 tw:text-[var(--zella-success)]" />
              <span><span className="tw:block tw:font-medium">{k}</span><span className="tw:text-sm tw:text-muted-foreground">{val}</span></span>
            </li>
          ))}
        </ul>
      </CardContent>
    </Card>
  );
}

function PlanUsage() {
  return (
    <Card>
      <CardHeader>
        <H2>Plan and usage</H2>
        <CardDescription>Nova plan, monthly. This period Dec 1 to Dec 31.</CardDescription>
        <CardAction><Button variant="ghost" size="sm">Billing</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        <div className="tw:flex tw:justify-between"><span>AI minutes</span><span className="tw:tabular-nums">312 of 1,000</span></div>
        <Progress value={31} aria-label="AI minutes used" />
        <div className="tw:mt-2 tw:flex tw:justify-between"><span>Texts</span><span className="tw:tabular-nums">86 of 500</span></div>
        <Progress value={17} aria-label="Texts used" />
      </CardContent>
    </Card>
  );
}

function Verification({ live }) {
  const docs = live ? [["Business registration", "success", "Verified"], ["Owner's photo ID", "success", "Verified"]]
    : [["Business registration", "danger", "Not uploaded"], ["Owner's photo ID", "danger", "Not uploaded"]];
  return (
    <Card>
      <CardHeader>
        <H2>Verification</H2>
        <CardDescription>Registration and the owner's photo ID</CardDescription>
        {!live && <CardAction><Button variant="outline" size="sm">Upload</Button></CardAction>}
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        {docs.map(([d, tone, label]) => (
          <div key={d} className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span>{d}</span><StatusBadge tone={tone}>{label}</StatusBadge></div>
        ))}
      </CardContent>
    </Card>
  );
}

function RecentCalls() {
  return (
    <Card className="tw:gap-0 tw:pb-0">
      <CardHeader className="tw:pb-4">
        <H2>Recent calls</H2>
        <CardAction><Button variant="outline" size="sm">All calls</Button></CardAction>
      </CardHeader>
      <Table>
        <TableHeader>
          <TableRow><TableHead className="tw:ps-6">When</TableHead><TableHead>What happened</TableHead><TableHead className="tw:pe-6 tw:text-end">Length</TableHead></TableRow>
        </TableHeader>
        <TableBody>
          {CALLS.map(([w, o, l]) => (
            <TableRow key={w}><TableCell className="tw:ps-6 tw:text-muted-foreground">{w}</TableCell><TableCell>{o}</TableCell><TableCell className="tw:pe-6 tw:text-end tw:tabular-nums">{l}</TableCell></TableRow>
          ))}
        </TableBody>
      </Table>
    </Card>
  );
}

function Activity({ rows }) {
  return (
    <Card>
      <CardHeader>
        <H2>Latest activity</H2>
        <CardAction><Button variant="outline" size="sm">All activity</Button></CardAction>
      </CardHeader>
      <CardContent>
        <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:border-s tw:ps-5 tw:p-0">
          {rows.map(([what, detail, when]) => (
            <li key={what} className="tw:relative">
              <span className="tw:absolute tw:-start-[25px] tw:top-1.5 tw:size-2.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-border-strong)]" aria-hidden="true" />
              <div className="tw:font-medium">{what}</div>
              <div className="tw:text-sm tw:text-muted-foreground">{detail}</div>
              <div className="tw:mt-1 tw:inline-flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="schedule" size="sm" />{when}</div>
            </li>
          ))}
        </ol>
      </CardContent>
    </Card>
  );
}

// tab, onTab, body, headerAction and infoCard let other mock-ups (KitLiveEdit) reuse this page; left out, it is the page as approved
export function KitBusinessProfile({ live = false, tab = 0, onTab, body, headerAction, infoCard }) {
  const v = live ? LIVE : SETUP;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Card className="tw:gap-0 tw:overflow-clip tw:py-0">
        <div className="tw:h-28 tw:bg-[var(--zella-subtle)] tw:md:h-36" aria-hidden="true" />
        <div className="tw:relative tw:px-5 tw:pb-4 tw:md:px-6">
          <div className="tw:-mt-12 tw:flex tw:size-24 tw:items-center tw:justify-center tw:rounded-full tw:border-4 tw:border-card tw:bg-[var(--zella-subtle)] tw:text-foreground">
            <Icon name="plumbing" className="tw:text-[40px]!" />
          </div>
          <div className="tw:mt-3 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
            <div className="tw:min-w-0">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Example Pipe Pros</h1>
                {v.badges.map(([tone, label]) => <StatusBadge key={label} tone={tone}>{label}</StatusBadge>)}
              </div>
              <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">{v.line}</p>
              <div className="tw:mt-2 tw:flex tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:text-sm tw:text-muted-foreground">
                {live && <Meta icon="call">+1 555 555 0100</Meta>}
                <Meta icon="location_on">US</Meta>
                <Meta icon="schedule">America/New_York</Meta>
                <Meta icon="calendar_today">Added Dec 2, 2026</Meta>
              </div>
            </div>
            <div className="tw:flex tw:gap-2">
              {/* before live, finishing setup is the one main action; once live nothing is urgent, so it steps back */}
              {headerAction !== undefined ? headerAction : <Button variant={live ? "outline" : "default"}><Icon name="edit" size="sm" /> Edit setup</Button>}
              <Button variant="outline" size="icon" aria-label="More actions"><Icon name="more_horiz" size="sm" /></Button>
            </div>
          </div>
        </div>
        <nav aria-label="Business sections" className="tw:overflow-x-auto tw:border-t tw:px-3 tw:md:px-4">
          <div className="tw:flex tw:w-max tw:gap-1">
            {v.tabs.map(([t, n, hint], i) => (
              <button key={t} type="button" aria-current={i === tab ? "page" : undefined} aria-label={n === "!" ? `${t}, ${hint}` : undefined} onClick={onTab ? () => onTab(i) : undefined}
                className={`tw:inline-flex tw:h-12 tw:items-center tw:gap-1.5 tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap ${i === tab ? "tw:border-foreground tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
                {t}
                {n === "!" ? <span className="tw:size-1.5 tw:rounded-full tw:bg-[var(--zella-warning)]" aria-hidden="true" /> : n ? <span className="tw:text-xs">{n}</span> : null}
              </button>
            ))}
          </div>
        </nav>
      </Card>

      {body ?? <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          {live ? <><Health /><PlanUsage /></> : <GoLive />}
          {infoCard ?? <Card>
            <CardHeader>
              <H2>Business information</H2>
              <CardAction><Button variant="ghost" size="sm">Edit</Button></CardAction>
            </CardHeader>
            <CardContent>
              <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
                {INFO.map(([k, val]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{val}</dd></div>)}
              </dl>
            </CardContent>
          </Card>}
          <Verification live={live} />
        </div>

        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:md:grid-cols-4">
            {v.stats.map(([k, val, n]) => (
              <Card key={k} className="tw:gap-1 tw:px-4 tw:py-3">
                <span className="tw:text-sm tw:text-muted-foreground">{k}</span>
                <strong className="tw:text-lg tw:font-semibold tw:tabular-nums">{val}</strong>
                <span className="tw:text-xs tw:text-muted-foreground">{n}</span>
              </Card>
            ))}
          </div>
          {live && <RecentCalls />}
          <Activity rows={v.activity} />
          <div className="tw:grid tw:gap-4 tw:md:grid-cols-2">
            <Card>
              <CardHeader>
                <H2>Open alerts</H2>
                <CardDescription>Nothing needs attention.</CardDescription>
              </CardHeader>
            </Card>
            <Card>
              <CardHeader>
                <H2>Staff notes</H2>
                <CardDescription>Private to the Zella Voice team.</CardDescription>
              </CardHeader>
              <CardContent className="tw:flex tw:flex-col tw:gap-2">
                <Textarea aria-label="New note" placeholder="For example: the owner prefers email to calls" />
                <Button variant="outline" size="sm" className="tw:self-end">Add note</Button>
              </CardContent>
            </Card>
          </div>
        </div>
      </div>}
    </div>
  );
}
