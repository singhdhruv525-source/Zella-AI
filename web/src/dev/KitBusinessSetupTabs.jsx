// Mock-ups only: every section of the business page BEFORE the business goes live (setting up), beside the live
// versions in KitBusinessTabs.jsx and KitBusinessTabs2.jsx. Same layouts; what is missing says so and points to the
// step that fixes it. Static example data from the same reads as the live versions.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { KitBusinessProfile } from "./KitBusinessProfile.jsx";
import { Configuration, Facts, H2, SettingsLayout } from "./KitBusinessTabs2.jsx";

function Empty({ icon, title, text, action }) {
  return (
    <div className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:px-6 tw:py-10 tw:text-center">
      <span className="tw:flex tw:size-12 tw:items-center tw:justify-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
      <strong className="tw:text-base tw:font-semibold">{title}</strong>
      <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">{text}</p>
      {action}
    </div>
  );
}
// a strip at the top of a section that isn't ready: what is missing and the one step that fixes it
function ToDo({ text, action }) {
  return (
    <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-3 tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:px-6 tw:py-4">
      <Icon name="pending_actions" className="tw:text-[var(--zella-warning)]" />
      <div className="tw:min-w-0 tw:flex-1 tw:text-sm">{text}</div>
      {action}
    </Card>
  );
}

function Calls() {
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4"><H2>Calls</H2><CardDescription>No calls yet. Callers' numbers are never shown here.</CardDescription></CardHeader>
      <div className="tw:border-t">
        <Empty icon="call" title="No calls yet" text="Calls appear here once the phone number and the AI receptionist are connected and the business goes live."
          action={<Button variant="outline" className="tw:mt-2">Go to Phone & integrations</Button>} />
      </div>
    </Card>
  );
}

const AUTOS = [
  ["event_upcoming", "Appointment reminders", "Texts a reminder 24 hours and 2 hours before each appointment", "Starts at go live", "neutral", "Edit"],
  ["phone_missed", "Missed call text", "Texts the caller right away when a call is missed", "Starts at go live", "neutral", "Edit"],
  ["star", "Review request", "Asks for a review the day after a visit", "Not set up", "neutral", "Set up"],
  ["person_add", "New lead call", "Calls a new website lead about a minute after it arrives", "Not set up", "neutral", "Set up"],
];
function Automations() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <ToDo text={<><b>Nothing is sent before go live.</b> Automations that are set up start when this business goes live.</>} />
      <Card>
        <CardHeader><H2>Automations</H2><CardDescription>2 set up, 2 not set up yet.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:divide-y">
          {AUTOS.map(([icon, name, what, status, tone, action]) => (
            <div key={name} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-4 tw:first:pt-0 tw:last:pb-0">
              <span className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
              <div className="tw:min-w-0 tw:flex-[1_1_220px]">
                <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span className="tw:font-medium">{name}</span><StatusBadge tone={tone}>{status}</StatusBadge></div>
                <div className="tw:text-sm tw:text-muted-foreground">{what}</div>
              </div>
              <Button variant="outline" size="sm">{action}</Button>
            </div>
          ))}
        </CardContent>
      </Card>
    </div>
  );
}

function Activity() {
  return (
    <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
      <Card>
        <CardHeader><H2>Activity</H2><CardDescription>Admin and system changes to this business.</CardDescription></CardHeader>
        <CardContent>
          <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-5 tw:border-s tw:ps-5 tw:p-0">
            {[["Saved the setup steps", "Zella Voice owner, today at 4:51 PM", "Business and owner details"], ["Chose the industry", "Zella Voice owner, today at 4:40 PM", "Plumbing"],
              ["Created the business", "Zella Voice owner, today at 4:38 PM", "Example Pipe Pros, America/New_York"]].map(([what, who, line]) => (
              <li key={what} className="tw:relative">
                <span className="tw:absolute tw:-start-[25px] tw:top-1.5 tw:size-2.5 tw:rounded-full tw:border-2 tw:border-card tw:bg-[var(--zella-border-strong)]" aria-hidden="true" />
                <div className="tw:font-medium">{what}</div><div className="tw:text-sm tw:text-muted-foreground">{who}</div>
                <div className="tw:mt-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-subtle)] tw:px-3 tw:py-2 tw:text-sm">{line}</div>
              </li>
            ))}
          </ol>
        </CardContent>
      </Card>
      <Card className="tw:self-start">
        <CardHeader><H2>Support access</H2><CardDescription>Who opened this business, or showed its contact details, and why.</CardDescription></CardHeader>
        <CardContent className="tw:text-sm tw:text-muted-foreground">No support access recorded yet.</CardContent>
      </Card>
    </div>
  );
}

function Receptionist() {
  const cont = <CardAction><Button variant="outline" size="sm">Set up</Button></CardAction>;
  const missing = <StatusBadge tone="warning">Not set</StatusBadge>;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <ToDo text={<><b>The AI receptionist isn't set up yet.</b> 2 of 5 parts done. It answers calls only after this business goes live.</>}
        action={<Button size="sm">Continue setup</Button>} />
      <SettingsLayout sections={[["record_voice_over", "Identity and voice"], ["schedule", "About and hours"], ["quiz", "FAQs"], ["policy", "Policies"], ["rule", "Rules"]]}>
        <Card><CardHeader><H2>Identity and voice</H2><CardDescription>How the AI receptionist introduces itself.</CardDescription>{cont}</CardHeader>
          <CardContent><Facts rows={[["Status", <StatusBadge key="s" tone="neutral">Off</StatusBadge>], ["Name", "Riley"], ["Language", "English"], ["Greeting", missing]]} /></CardContent></Card>
        <Card><CardHeader><H2>About and hours</H2><CardDescription>What the receptionist may say about the business.</CardDescription>{cont}</CardHeader>
          <CardContent><Facts rows={[["Description", "Family plumbing company: repairs, water heaters and drain cleaning."], ["Service area", missing], ["Hours", missing]]} /></CardContent></Card>
        <Card><CardHeader><H2>FAQs</H2><CardDescription>No approved answers yet</CardDescription>{cont}</CardHeader>
          <CardContent className="tw:text-sm tw:text-muted-foreground">Until FAQs are added, the receptionist takes a message for every question it can't answer.</CardContent></Card>
      </SettingsLayout>
    </div>
  );
}

const CONNS = [
  ["call", "Phone number", "Choose a new Zella Voice number or forward the business's own number", "Not set up", "warning", "Set up", false],
  ["settings_voice", "Voice connection", "Connects once the phone number is set up", "Waiting", "neutral", "Set up", true],
  ["calendar_month", "Calendar", "Connect Google or Outlook so bookings land on the owner's calendar", "Not connected", "neutral", "Connect", false],
  ["web", "Website form", "Optional: new leads from the contact form", "Not connected", "neutral", "Connect", false],
];
function Phone() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <ToDo text={<><b>2 connections are needed before go live:</b> a phone number and the voice connection.</>} action={<Button size="sm">Continue setup</Button>} />
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-2 tw:xl:grid-cols-3">
        {CONNS.map(([icon, name, what, status, tone, action, off]) => (
          <Card key={name} className="tw:gap-3 tw:px-6">
            <div className="tw:flex tw:items-start tw:justify-between tw:gap-2">
              <span className="tw:flex tw:size-10 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
              <StatusBadge tone={tone}>{status}</StatusBadge>
            </div>
            <div><div className="tw:font-medium">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{what}</div></div>
            <Button variant="outline" size="sm" className="tw:self-start" disabled={off}>{action}</Button>
          </Card>
        ))}
      </div>
    </div>
  );
}

function People() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:py-4"><H2>Members</H2><CardDescription>No one has joined yet.</CardDescription></CardHeader>
        <div className="tw:border-t">
          <Empty icon="person_add" title="No owner yet" text="Every business needs an owner before it goes live. The owner gets an email to join and can then invite their team."
            action={<Button className="tw:mt-2"><Icon name="person_add" size="sm" /> Invite the owner</Button>} />
        </div>
      </Card>
      <Card><CardHeader><H2>Invitations</H2><CardDescription>No invitations sent yet.</CardDescription></CardHeader></Card>
    </div>
  );
}

function Locations() {
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4"><H2>Locations</H2><CardDescription>1 of 3 allowed on the plan.</CardDescription></CardHeader>
      <Table>
        <TableHeader><TableRow><TableHead className="tw:ps-6">Location</TableHead><TableHead>Status</TableHead><TableHead className="tw:hidden tw:md:table-cell">Number</TableHead>
          <TableHead className="tw:hidden tw:lg:table-cell">Hours</TableHead><TableHead className="tw:w-14"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
        <TableBody>
          <TableRow className="tw:cursor-pointer">
            <TableCell className="tw:py-3 tw:ps-6"><div className="tw:font-medium">Main location</div><div className="tw:text-sm tw:text-muted-foreground">Brooklyn, NY</div></TableCell>
            <TableCell><StatusBadge tone="warning">Setting up</StatusBadge></TableCell>
            <TableCell className="tw:hidden tw:md:table-cell tw:text-muted-foreground">None yet</TableCell>
            <TableCell className="tw:hidden tw:lg:table-cell tw:text-muted-foreground">Not set</TableCell>
            <TableCell><Icon name="chevron_right" size="sm" /></TableCell>
          </TableRow>
        </TableBody>
      </Table>
      <p className="tw:m-0 tw:border-t tw:px-6 tw:py-3 tw:text-sm tw:text-muted-foreground">More locations can be added after go live.</p>
    </Card>
  );
}

const setup = (tab, Body) => () => <KitBusinessProfile tab={tab} body={<Body />} />;
export const SetupCalls = setup("Calls", Calls);
export const SetupAutomations = setup("Automations", Automations);
export const SetupActivity = setup("Activity", Activity);
export const SetupReceptionist = setup("AI receptionist", Receptionist);
export const SetupPhone = setup("Phone & integrations", Phone);
export const SetupPeople = setup("People", People);
export const SetupConfiguration = setup("Configuration", Configuration);
export const SetupLocations = setup("Locations", Locations);
