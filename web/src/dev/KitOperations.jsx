// Mock up only (owner, 20 Dec 2026: "ohk go ahead start operations"). The owner's answers of 20 Dec 2026: one page,
// Operations, with four tabs (Health, Go live, Automations, Integrations); incidents are opened, updated, published to
// every business and resolved by admins with the support permission, checked in the database; go live items in plain
// words, with the technical name only in a folded "For the engineer" detail, never a secret's value. Real data from
// production (read only, 20 Dec 2026): 24 scheduled jobs, 11 running; 73 automations (53 on, 17 paused, 3 off), no
// runs and nothing failed; no integrations connected; no incidents. Business names are examples.
//   /dev/mockups/ops-health  /ops-golive  /ops-automations  /ops-integrations
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const TABS = [["health", "Health"], ["golive", "Go live"], ["automations", "Automations"], ["integrations", "Integrations"]];

function Frame({ tab, children, action }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Operations</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Whether everything behind the scenes is working, and what is ready for go live. Updated 2:14 PM.</p>
        </div>
        <div className="tw:flex tw:gap-2"><Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button>{action}</div>
      </div>
      <nav aria-label="Operations" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, t]) => (
          <a key={k} href={`/dev/mockups/ops-${k}`} aria-current={tab === k ? "page" : undefined}
            className={`tw:inline-flex ${TAP} tw:items-center tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline ${tab === k ? "tw:border-[var(--zella-coral)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>{t}</a>
        ))}
      </nav>
      {children}
    </div>
  );
}
const Stat = ({ label, value, note }) => (
  <Card className="tw:gap-1 tw:py-4"><CardContent className="tw:px-4">
    <div className="tw:text-sm tw:text-muted-foreground">{label}</div><div className="tw:text-2xl tw:font-semibold">{value}</div>
    {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
  </CardContent></Card>
);

// production's 24 jobs, in words: [what it does, how often, running, intended]
const JOBS = [
  ["Billing: process payments", "Every minute", true, "On"], ["Billing: check with Stripe, the payment service", "Every 15 minutes", true, "On"],
  ["Emails to businesses", "Every minute", true, "On"], ["Usage warnings", "Hourly", true, "On"],
  ["Ownership transfers due", "Every 15 minutes", true, "On"], ["Extra call lines that end", "Hourly", true, "On"],
  ["Locations: resume and email", "Hourly", true, "On"], ["Email privacy deadlines", "Hourly", true, "On"], ["Clean up old job records", "Daily", true, "On"],
  ["Hand work to the background workers", "Every minute", false, "Off until go live"], ["Reminders and follow ups", "Every 5 minutes", false, "Off until go live"],
  ["Hourly and daily automations", "Hourly, daily, weekly", false, "Off until go live"], ["Emergency call follow up", "Every 5 minutes", false, "Off until go live"],
  ["Cancellations due", "Every 15 minutes", false, "Off until go live"], ["Spam review", "Hourly", false, "Off until go live"],
];
export function KitOpsHealth() {
  const [view, setView] = useState("today");
  const f = view === "filled";
  return (
    <Frame tab="health" action={<Button variant="outline" className={TAP}><Icon name="campaign" size="sm" /> Open incident</Button>}>
      <div className="tw:flex tw:justify-end"><div role="group" aria-label="Mock up" className="tw:flex tw:gap-2">
        {[["today", "Today (as production)"], ["filled", "Filled (examples)"]].map(([k, t]) => <Button key={k} variant={view === k ? "secondary" : "ghost"} size="sm" aria-pressed={view === k} onClick={() => setView(k)}>{t}</Button>)}
      </div></div>
      {f ? (
        <Alert variant="destructive"><Icon name="error" size="sm" /><AlertTitle>2 things need attention</AlertTitle><AlertDescription>A reminder job failed twice, and Telnyx, the phone carrier, is answering slowly.</AlertDescription></Alert>
      ) : (
        <Alert><Icon name="check_circle" size="sm" /><AlertTitle>Nothing is failing</AlertTitle><AlertDescription>Calls, texts and emails are still switched off, so most jobs are deliberately off until go live.</AlertDescription></Alert>
      )}
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Scheduled jobs running" value="11 of 24" note="13 off until go live, as intended" />
        <Stat label="Failed work, last 24 hours" value={f ? "3" : "0"} note={f ? "2 can be sent again" : ""} />
        <Stat label="Background workers" value="Off" note="Switched off until go live" />
        <Stat label="Open incidents" value={f ? "1" : "0"} note={f ? "Shown to businesses" : "None"} />
      </div>
      <Card>
        <CardHeader><H2>Incidents</H2><CardDescription>An outage businesses should know about. Opening, updating, showing it to every business and resolving it need the support permission, and showing it asks first.</CardDescription></CardHeader>
        <CardContent className="tw:text-sm">{!f ? <p className="tw:m-0 tw:text-muted-foreground">No incidents.</p> : (
          <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3">
            <div><div className="tw:font-medium">Slow call answering in the Eastern region</div><div className="tw:text-muted-foreground">Opened Dec 20, 1:05 PM by support@example.com. Last update 1:30 PM.</div></div>
            <div className="tw:flex tw:items-center tw:gap-2"><StatusBadge tone="warning">Shown to businesses</StatusBadge><Button variant="outline" size="sm" className={TAP}>Post update</Button><Button size="sm" className={TAP}>Resolve</Button></div>
          </div>)}</CardContent>
      </Card>
      {f && (
        <Card className="tw:py-0"><CardHeader className="tw:pt-4"><H2>Failed work</H2></CardHeader><CardContent className="tw:px-0">
          <Table><TableBody>
            {[["Appointment reminder for Example Glow Salon", "The text service didn't answer", true], ["Calendar sync for Example Pipe Pros", "The calendar connection expired", false]].map(([w, why, can]) => (
              <TableRow key={w}><TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{w}</div><div className="tw:text-xs tw:text-muted-foreground">{why}. Dec 20, 12:40 PM</div></TableCell>
                <TableCell className="tw:text-right">{can ? <Button variant="outline" size="sm" className={TAP}>Send again</Button> : <span className="tw:text-xs tw:text-muted-foreground">Reached the customer, so it isn't sent again</span>}</TableCell></TableRow>))}
          </TableBody></Table></CardContent></Card>
      )}
      <Card className="tw:py-0">
        <CardHeader className="tw:pt-4"><H2>Scheduled jobs</H2><CardDescription>Each job's real state next to what it should be. Recording what it should be asks for a reason and never switches the job.</CardDescription></CardHeader>
        <CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Job</TableHead><TableHead>How often</TableHead><TableHead>Now</TableHead><TableHead>Should be</TableHead></TableRow></TableHeader>
            <TableBody>{JOBS.map(([n, how, on, want]) => (
              <TableRow key={n}><TableCell className="tw:whitespace-normal tw:font-medium">{n}</TableCell><TableCell className="tw:text-sm">{how}</TableCell>
                <TableCell><StatusBadge tone={on ? "success" : "neutral"}>{on ? "Running" : "Off"}</StatusBadge></TableCell>
                <TableCell className="tw:text-sm tw:text-muted-foreground">{want}</TableCell></TableRow>))}</TableBody>
          </Table>
          <div className="tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">15 of 24 shown.</div>
        </CardContent>
      </Card>
    </Frame>
  );
}

// [plain words, ready, technical name]: settings and switches as production holds them (20 Dec 2026, read only); server
// secrets are only known to the server, so the mock up shows them as not checked
const GOLIVE = [
  ["Server secrets", [["The voice provider key, Vapi", null, "VAPI secret"], ["The phone carrier key, Telnyx", null, "TELNYX secret"], ["The email service key, Resend", null, "RESEND_API_KEY"], ["Calendar app keys, Google and Microsoft", null, "Google and Microsoft client secrets"]]],
  ["Settings", [["App address for links sent to customers", false, "app_base_url"], ["Automation workers' address, n8n", true, "n8n_base_url"], ["Email sender function address", true, "platform_emails_url"], ["Email sender address", true, "email_from_address"], ["Text sender number", false, "sms_from_number"]]],
  ["Scheduled jobs", [["Hand work to the background workers", false, "zella_dispatch"], ["Reminders and follow ups", false, "zella_jobs_every5"], ["Hourly, daily and weekly automations", false, "zella_jobs_hourly, zella_jobs_daily, zella_jobs_weekly"]]],
  ["Live switches", [["Background workers", false, "n8n_dispatch_enabled"], ["Emails", false, "email_live"], ["Texts", false, "sms_live"], ["Outbound AI calls", false, "calls_live"], ["Provider checks", false, "provider_checks_live"], ["Calendar sync", false, "calendar_sync_live"]]],
];
export function KitOpsGoLive() {
  return (
    <Frame tab="golive">
      <Alert><Icon name="info" size="sm" /><AlertTitle>3 of 18 ready, 4 not checked here</AlertTitle><AlertDescription>This list switches nothing on. Jobs and switches are turned on by the Zella Voice owners at go live. It shows what must be in place first. A key shows only as set or not set, never its value.</AlertDescription></Alert>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-2">
        {GOLIVE.map(([g, rows]) => (
          <Card key={g} className="tw:py-0"><CardHeader className="tw:pt-4"><H2>{g}</H2></CardHeader>
            <CardContent className="tw:px-0"><Table><TableBody>{rows.map(([n, ok, tech]) => (
              <TableRow key={n}><TableCell className="tw:whitespace-normal"><div>{n}</div>
                <details className="tw:text-xs tw:text-muted-foreground"><summary className="tw:cursor-pointer">For the engineer</summary><code>{tech}</code></details></TableCell>
                <TableCell className="tw:text-right"><StatusBadge tone={ok ? "success" : ok === null ? "info" : "neutral"}>{ok ? "Ready" : ok === null ? "Checked on the server" : "Not yet"}</StatusBadge></TableCell></TableRow>))}</TableBody></Table></CardContent></Card>
        ))}
      </div>
    </Frame>
  );
}

const AUTOS = [
  ["Appointment reminder", "Example Glow Salon", "On", "success", "Not run yet"], ["Missed call text back", "Example Pipe Pros", "On", "success", "Not run yet"],
  ["Win back quiet customers", "Example Pipe Pros", "Paused", "warning", "Paused by the plan"], ["Review request", "Example Cool Air", "Off", "neutral", "Never run"],
];
export function KitOpsAutomations() {
  return (
    <Frame tab="automations">
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Automations on" value="53" note="Across every business" /><Stat label="Paused" value="17" />
        <Stat label="Runs, last 7 days" value="0" note="Background workers are off" /><Stat label="Failed runs" value="0" />
      </div>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
        {["All 73", "On 53", "Paused 17", "Off 3", "Failed runs 0"].map((t, i) => <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t}</Button>)}
        <InputGroup className="tw:w-60"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput aria-label="Search" placeholder="Automation or business" /></InputGroup>
        <NativeSelect aria-label="Business"><NativeSelectOption>Every business</NativeSelectOption></NativeSelect>
      </div>
      <Card className="tw:py-0"><CardContent className="tw:px-0">
        <Table>
          <TableHeader><TableRow><TableHead>Automation</TableHead><TableHead>Status</TableHead><TableHead>Last run</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
          <TableBody>{AUTOS.map(([n, b, s, t, last]) => (
            <TableRow key={n + b}><TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{n}</div><div className="tw:text-xs tw:text-muted-foreground">{b}</div></TableCell>
              <TableCell><StatusBadge tone={t}>{s}</StatusBadge></TableCell><TableCell className="tw:text-sm tw:text-muted-foreground">{last}</TableCell>
              <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Open</Button></TableCell></TableRow>))}</TableBody>
        </Table>
        <div className="tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">4 of 73 shown. Example names.</div>
      </CardContent></Card>
      <Card>
        <CardHeader><H2>One business</H2><CardDescription>Choose a business to pause or resume all of its automations at once, with a reason. Resume brings back exactly what was paused.</CardDescription>
          <CardAction><div className="tw:flex tw:gap-2"><Button variant="outline" size="sm" className={TAP} disabled>Pause all</Button><Button variant="outline" size="sm" className={TAP} disabled>Resume all</Button></div></CardAction></CardHeader>
      </Card>
    </Frame>
  );
}

export function KitOpsIntegrations() {
  return (
    <Frame tab="integrations">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">For each business, what it asked for in setup next to what is connected.</p>
      <Card className="tw:py-0"><CardContent className="tw:px-0">
        <Table>
          <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Phone number</TableHead><TableHead>Voice</TableHead><TableHead>Calendar</TableHead><TableHead>Leads</TableHead></TableRow></TableHeader>
          <TableBody>{["Example Pipe Pros", "Example Glow Salon", "Example Cool Air", "Example Fit Studio", "Example Smile Dental"].map((b) => (
            <TableRow key={b}><TableCell className="tw:font-medium">{b}</TableCell>
              {["No number yet", "Not linked to Vapi, the voice provider", "Not connected", "None asked for"].map((v) => <TableCell key={v} className="tw:whitespace-normal tw:text-sm tw:text-muted-foreground">{v}</TableCell>)}</TableRow>))}</TableBody>
        </Table>
      </CardContent></Card>
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">No integrations are connected yet. Each one stays off until it is approved.</p>
    </Frame>
  );
}
