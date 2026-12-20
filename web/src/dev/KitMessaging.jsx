// Mock up only (owner, 20 Dec 2026: Messaging stays its own page, "go with your recommendatin"). The owner's answers of
// 20 Dec 2026: five tabs (Overview, Delivery with texts and emails in one list, Templates, Emails to businesses,
// Consent); sender settings move to the Providers page; a customer's email address is masked by the database, like text
// numbers; changing a sender number or address needs a reason, recorded with before and after. Real data from production
// (read only, 20 Dec 2026): texts and emails are off; 1 text (a test run, not sent), no emails; 56 templates (21 email
// and 26 text messages, appointment reminders with 4 industry versions each, the waitlist offer with 1); no texting
// registrations, consents or pauses yet. Business names are examples.
//   /dev/mockups/messaging-overview  /messaging-delivery  /messaging-templates  /messaging-business-emails
//   /messaging-consent  /messaging-sender (the sender change, on the Providers page)
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const TABS = [["overview", "Overview"], ["delivery", "Delivery"], ["templates", "Templates"], ["business-emails", "Emails to businesses"], ["consent", "Consent"]];

function Frame({ tab, children, failed = 0 }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Messaging</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">The texts and emails Zella Voice sends for every business. Updated 2:14 PM.</p>
        </div>
        <Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button>
      </div>
      <nav aria-label="Messaging" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, t]) => (
          <a key={k} href={`/dev/mockups/messaging-${k}`} aria-current={tab === k ? "page" : undefined}
            className={`tw:inline-flex ${TAP} tw:items-center tw:gap-1.5 tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline ${tab === k ? "tw:border-[var(--zella-coral)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {t}{k === "delivery" && failed > 0 && <StatusBadge tone="danger">{String(failed)}</StatusBadge>}
          </a>
        ))}
      </nav>
      {children}
    </div>
  );
}

const Stat = ({ label, value, note }) => (
  <Card className="tw:gap-1 tw:py-4"><CardContent className="tw:px-4">
    <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
    <div className="tw:text-2xl tw:font-semibold">{value}</div>
    {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
  </CardContent></Card>
);

function Toggle({ view, setView }) {
  return (
    <div role="group" aria-label="Mock up" className="tw:flex tw:gap-2">
      {[["today", "Today (as production)"], ["filled", "Filled (examples)"]].map(([k, t]) => (
        <Button key={k} variant={view === k ? "secondary" : "ghost"} size="sm" aria-pressed={view === k} onClick={() => setView(k)}>{t}</Button>))}
    </div>
  );
}

const Empty = ({ icon, title, text }) => (
  <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
    <Icon name={icon} /><div className="tw:font-semibold">{title}</div>
    <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">{text}</p>
  </CardContent></Card>
);

// ---------------------------------------------------------------- Overview
export function KitMsgOverview() {
  const [view, setView] = useState("today");
  const f = view === "filled";
  return (
    <Frame tab="overview" failed={f ? 3 : 0}>
      <div className="tw:flex tw:justify-end"><Toggle view={view} setView={setView} /></div>
      <Alert><Icon name="science" size="sm" /><AlertTitle>Texts and emails are in test mode</AlertTitle>
        <AlertDescription>Nothing reaches a customer. Each message is checked and recorded as a test run. Turning them on is on AI and phone, Switches, by two Zella Voice owners.</AlertDescription></Alert>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Texts, last 7 days" value={f ? "1,284" : "0"} note={f ? "1,279 sent, 2 failed" : "1 test run, not sent"} />
        <Stat label="Emails, last 7 days" value={f ? "642" : "0"} note={f ? "641 sent, 1 failed" : "None"} />
        <Stat label="Waiting to send" value={f ? "4" : "0"} note={f ? "Outside the business's contact hours" : ""} />
        <Stat label="Opted out, last 7 days" value={f ? "6" : "0"} note={f ? "Replied STOP or unsubscribed" : ""} />
      </div>
      <Card>
        <CardHeader><H2>Needs attention</H2><CardDescription>Failures and anything stuck, across every business.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
          {!f ? <p className="tw:m-0 tw:text-muted-foreground">Nothing needs attention.</p> : [
            ["3 messages failed today", "Example Glow Salon: 2 texts to a number that can't take texts. Example Pipe Pros: 1 email bounced.", "See failed"],
            ["Texting not registered", "Example Cool Air can't send texts until its texting registration is approved.", "Open business"],
          ].map(([t, d, a]) => (
            <div key={t} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3">
              <div><div className="tw:font-medium">{t}</div><div className="tw:text-muted-foreground">{d}</div></div>
              <Button variant="outline" size="sm" className={TAP}>{a}</Button>
            </div>))}
        </CardContent>
      </Card>
      <Card>
        <CardHeader><H2>Senders</H2><CardDescription>Telnyx, the phone carrier, sends texts. Resend, the email service, sends emails. Their health and the sender number and address are on the Providers page.</CardDescription>
          <CardAction><Button variant="outline" size="sm" className={TAP}>Open Providers</Button></CardAction></CardHeader>
      </Card>
    </Frame>
  );
}

// ---------------------------------------------------------------- Delivery
const ROWS = [
  ["Dec 20, 1:52 PM", "Text", "Example Pipe Pros", "To a customer ending 0187", "Appointment reminder", "Sent", "success"],
  ["Dec 20, 1:40 PM", "Email", "Example Glow Salon", "From j***@gmail.com", "Reply from a customer", "Received", "info"],
  ["Dec 20, 1:21 PM", "Text", "Example Glow Salon", "To a customer ending 4410", "Booking confirmation", "Failed", "danger"],
  ["Dec 20, 12:58 PM", "Email", "Example Pipe Pros", "To m***@outlook.com", "Quote follow up", "Bounced", "danger"],
];
export function KitMsgDelivery() {
  const [view, setView] = useState("today");
  return (
    <Frame tab="delivery" failed={view === "filled" ? 3 : 0}>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          {["All", "Texts", "Emails"].map((t, i) => <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t}</Button>)}
          <span className="tw:mx-1 tw:w-px tw:bg-border" aria-hidden="true" />
          {["Failed", "Waiting", "Sent", "Received"].map((t) => <Button key={t} variant="ghost" size="sm" className={TAP}>{t}</Button>)}
        </div>
        <Toggle view={view} setView={setView} />
      </div>
      <div className="tw:flex tw:flex-wrap tw:gap-2">
        <InputGroup className="tw:w-64"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput aria-label="Search" placeholder="Business or last 4 digits" /></InputGroup>
        <NativeSelect aria-label="Period" defaultValue="7"><NativeSelectOption value="1">Last 24 hours</NativeSelectOption><NativeSelectOption value="7">Last 7 days</NativeSelectOption><NativeSelectOption value="30">Last 30 days</NativeSelectOption></NativeSelect>
      </div>
      {view === "today" ? <Empty icon="forum" title="No messages in the last 7 days" text="One text was a test run while texts are off, so it wasn't sent. Each text and email shows here with its business and what happened. Customers show only as the last 4 digits or a masked address." /> : (
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>When</TableHead><TableHead>Business</TableHead><TableHead>Message</TableHead><TableHead>Status</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
            <TableBody>{ROWS.map(([w, k, b, who, what, s, t]) => (
              <TableRow key={w + b}>
                <TableCell className="tw:whitespace-nowrap">{w}</TableCell>
                <TableCell className="tw:whitespace-normal"><div>{b}</div><div className="tw:text-xs tw:text-muted-foreground">{k}. {who}</div></TableCell>
                <TableCell className="tw:whitespace-normal">{what}</TableCell>
                <TableCell><StatusBadge tone={t}>{s}</StatusBadge></TableCell>
                <TableCell className="tw:text-right">{t === "danger" ? <Button variant="outline" size="sm" className={TAP}>Send again</Button> : <Button variant="ghost" size="sm" className={TAP}>Open</Button>}</TableCell>
              </TableRow>))}</TableBody>
          </Table>
        </CardContent></Card>
      )}
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Send again asks for a reason. Showing a message's words asks for one too, and both are recorded.</p>
    </Frame>
  );
}

// ---------------------------------------------------------------- Templates
const TPL = [
  ["Appointment reminder", "Text and email", "Platform, 4 industry versions", "Transactional"],
  ["Appointment confirmation", "Text and email", "Platform", "Transactional"],
  ["Missed call follow up", "Text and email", "Platform", "Transactional"],
  ["Waitlist offer", "Text", "Platform, 1 industry version", "Transactional"],
  ["Lead reactivation", "Text and email", "Platform", "Marketing"],
  ["Cross sell", "Text and email", "Platform", "Marketing"],
];
export function KitMsgTemplates() {
  return (
    <Frame tab="templates">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
        <InputGroup className="tw:w-64"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput aria-label="Search templates" placeholder="Search templates" /></InputGroup>
        {["All 47", "Texts 26", "Emails 21", "Marketing 4"].map((t, i) => <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t}</Button>)}
      </div>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-[1fr_1.1fr]">
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Template</TableHead><TableHead>Versions</TableHead></TableRow></TableHeader>
            <TableBody>{TPL.map(([n, ch, v, p], i) => (
              <TableRow key={n} className={i === 0 ? "tw:bg-[var(--zella-nav-active)]" : ""}>
                <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{n}</div><div className="tw:text-xs tw:text-muted-foreground">{ch}{p === "Marketing" ? ". Marketing: only to customers who agreed" : ""}</div></TableCell>
                <TableCell className="tw:whitespace-normal tw:text-sm">{v}</TableCell>
              </TableRow>))}</TableBody>
          </Table>
          <div className="tw:border-t tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">6 of 47 shown.</div>
        </CardContent></Card>
        <Card>
          <CardHeader><H2>Appointment reminder, text</H2><CardDescription>Platform version 1. Used by every business whose industry has no version of its own.</CardDescription>
            <CardAction><StatusBadge tone="success">In use</StatusBadge></CardAction></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            <div className="tw:grid tw:gap-2"><Label htmlFor="t-body">Message</Label>
              <Textarea id="t-body" rows={4} defaultValue="Hi {{first_name}}, a reminder of your {{appointment}} with {{business}} on {{date}} at {{time}}.{{reschedule_line}} Reply STOP to opt out." /></div>
            <div className="tw:flex tw:flex-wrap tw:gap-2">{["First name", "Appointment", "Business", "Date", "Time", "Reschedule line"].map((v) => <Button key={v} variant="outline" size="sm" className={TAP}>+ {v}</Button>)}</div>
            <div className="tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3 tw:text-sm"><div className="tw:text-xs tw:text-muted-foreground">Preview</div>Hi Maria, a reminder of your haircut with Example Glow Salon on Tue, Dec 22 at 2:30 PM. Reply R to reschedule. Reply STOP to opt out.</div>
            <div className="tw:text-sm"><span className="tw:text-muted-foreground">Industry versions: </span>Healthcare, Dental, Beauty & Salon, Fitness</div>
            <div className="tw:flex tw:flex-wrap tw:gap-2"><Button className={TAP}>Save as new version</Button><Button variant="outline" className={TAP}>Add industry or Spanish version</Button></div>
            <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Each change asks for a reason and is recorded.</p>
          </CardContent>
        </Card>
      </div>
    </Frame>
  );
}

// ---------------------------------------------------------------- Emails to businesses
export function KitMsgBusinessEmails() {
  return (
    <Frame tab="business-emails">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Emails Zella Voice sends to business owners: welcome, invitations, invoices, usage warnings.</p>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>What each email says</H2><CardDescription>A preview of each one, on a computer, a phone or as plain text.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-1 tw:text-sm">
            {["Welcome to Zella Voice", "You're invited to a business", "Your invoice", "You've used 80% of your minutes", "Your payment didn't go through"].map((n, i) => (
              <div key={n} className={`tw:flex tw:items-center tw:justify-between tw:rounded-[var(--zella-radius-control)] tw:px-2 ${TAP} ${i === 0 ? "tw:bg-[var(--zella-nav-active)]" : ""}`}><span>{n}</span><Icon name="chevron_right" size="sm" /></div>))}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Sent and held</H2><CardDescription>While emails are off, they are held here. A held email can be released or discarded with a reason.</CardDescription></CardHeader>
          <CardContent><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No emails to businesses yet.</p></CardContent>
        </Card>
      </div>
    </Frame>
  );
}

// ---------------------------------------------------------------- Consent
export function KitMsgConsent() {
  return (
    <Frame tab="consent">
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Opted out, all time" value="0" /><Stat label="Do not contact" value="0" />
        <Stat label="Businesses with texting paused" value="0" /><Stat label="Texting registrations approved" value="0" note="0 waiting" />
      </div>
      <Card className="tw:max-w-[720px]">
        <CardHeader><H2>Why isn't a customer getting messages?</H2><CardDescription>Look up one number or address of one business. The answer shows only the last 4 digits or a masked address, and your reason is recorded.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          <div className="tw:grid tw:gap-2"><Label htmlFor="c-biz">Business</Label><NativeSelect id="c-biz"><NativeSelectOption>Choose a business</NativeSelectOption></NativeSelect></div>
          <div className="tw:grid tw:gap-2"><Label htmlFor="c-who">Number or email</Label><Input id="c-who" className={TAP} placeholder="At least 4 digits, or the full email" /></div>
          <div className="tw:grid tw:gap-2"><Label htmlFor="c-why">Reason</Label><Input id="c-why" className={TAP} placeholder="The support case it is for" /></div>
          <div><Button className={TAP}>Look up</Button></div>
          <div className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3 tw:text-sm">
            <div className="tw:text-xs tw:text-muted-foreground">Example answer</div>
            <div className="tw:font-medium">Customer ending 4410 at Example Glow Salon</div>
            <ul className="tw:m-0 tw:mt-1 tw:pl-5"><li>Replied STOP on Dec 12, 2026, 6:05 PM. Texts stopped at once.</li><li>Emails: agreed, not unsubscribed.</li><li>Last blocked text: Dec 18, booking confirmation.</li></ul>
          </div>
        </CardContent>
      </Card>
    </Frame>
  );
}

// ---------------------------------------------------------------- the sender change, on the Providers page
export function KitMsgSender() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Providers</h1><p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Moved here from Messaging: the platform's sender number and address.</p></div>
      <Card className="tw:max-w-[720px]">
        <CardHeader><H2>Change the sender address</H2><CardDescription>Used for emails Zella Voice sends when a business has no address of its own. Only a Zella Voice owner changes it.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          <div className="tw:text-sm"><span className="tw:text-muted-foreground">Now: </span>hello@example.com</div>
          <div className="tw:grid tw:gap-2"><Label htmlFor="s-new">New address</Label><Input id="s-new" className={TAP} defaultValue="support@example.com" /></div>
          <div className="tw:grid tw:gap-2"><Label htmlFor="s-why">Reason</Label><Input id="s-why" className={TAP} placeholder="At least 10 characters" /></div>
          <div className="tw:flex tw:gap-2"><Button className={TAP}>Save change</Button><Button variant="ghost" className={TAP}>Cancel</Button></div>
          <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Saved in the activity log with who, when, the old and new address and the reason.</p>
        </CardContent>
      </Card>
    </div>
  );
}
