// Mock up only (owner, 20 Dec 2026: "Start Support"). The owner's answers of 20 Dec 2026: support access from a ticket
// (read only, 2 hours, a reason, every view recorded, the business told); a fixed list of categories, checked in the
// database; a reply to the business waits 10 seconds with Undo before it goes. Real data from production (read only, 20
// Dec 2026): no tickets, messages, notes or access grants yet; the reply and support access functions are applied
// (sql/zella_support_replies.sql, sql/zella_support_access.sql: transcripts and customer contact details, 2 hours, the
// business's owners emailed). Business names and ticket words are examples.
//   /dev/mockups/support-list  /support-ticket  /support-access  /support-new
import { useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const CATEGORIES = ["Calls", "Texts and email", "Calendar and bookings", "Billing", "Setup", "Account and access", "Other"];

function Head({ action }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
      <div>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Support</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Tickets from businesses. First reply within 4 business hours, Monday to Friday 9 AM to 5 PM Eastern.</p>
      </div>
      <div className="tw:flex tw:gap-2"><Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button>{action}</div>
    </div>
  );
}
const NewBtn = <Button className={TAP}><Icon name="add" size="sm" /> New ticket</Button>;

const TICKETS = [
  ["Calls go to voicemail after 5 PM", "Example Pipe Pros", "Calls", "Urgent", "danger", "Open", "warning", "No reply for 5 business hours", true, "Not assigned"],
  ["Reminder texts not arriving", "Example Glow Salon", "Texts and email", "High", "warning", "In progress", "info", "Replied in 40 min", false, "you"],
  ["Change my plan to Nova", "Example Cool Air", "Billing", "Normal", "neutral", "Open", "warning", "Asked 1 hour ago", false, "Not assigned"],
  ["Calendar shows wrong times", "Example Fit Studio", "Calendar and bookings", "Normal", "neutral", "Resolved", "success", "Resolved Dec 19", false, "admin@example.com"],
];
export function KitSupportList() {
  const [view, setView] = useState("today");
  const f = view === "filled";
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head action={NewBtn} />
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
          {[["Open and in progress", f ? 3 : 0], ["Waiting too long", f ? 1 : 0], ["Resolved", f ? 1 : 0], ["All", f ? 4 : 0]].map(([t, n], i) => (
            <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t} <span className={`tw:text-xs ${i === 1 && n ? "tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>{n}</span></Button>))}
          <NativeSelect aria-label="Category" defaultValue=""><NativeSelectOption value="">Every category</NativeSelectOption>{CATEGORIES.map((c) => <NativeSelectOption key={c}>{c}</NativeSelectOption>)}</NativeSelect>
        </div>
        <div role="group" aria-label="Mock up" className="tw:flex tw:gap-2">
          {[["today", "Today (as production)"], ["filled", "Filled (examples)"]].map(([k, t]) => <Button key={k} variant={view === k ? "secondary" : "ghost"} size="sm" aria-pressed={view === k} onClick={() => setView(k)}>{t}</Button>)}
        </div>
      </div>
      {!f ? (
        <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
          <Icon name="support_agent" /><div className="tw:font-semibold">No tickets yet</div>
          <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">A ticket shows here when a business asks for help from its dashboard, or when staff open one for a business.</p>
        </CardContent></Card>
      ) : (
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Ticket</TableHead><TableHead>Priority</TableHead><TableHead>Status</TableHead><TableHead>Assigned</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>{TICKETS.map(([s, b, c, p, pt, st, stt, age, late, who]) => (
              <TableRow key={s}>
                <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{s}</div><div className="tw:text-xs tw:text-muted-foreground">{b}. {c}. <span className={late ? "tw:text-[var(--zella-danger)]" : ""}>{age}</span></div></TableCell>
                <TableCell><StatusBadge tone={pt}>{p}</StatusBadge></TableCell>
                <TableCell><StatusBadge tone={stt}>{st}</StatusBadge></TableCell>
                <TableCell className="tw:text-sm">{who}</TableCell>
                <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Open</Button></TableCell>
              </TableRow>))}</TableBody>
          </Table>
        </CardContent></Card>
      )}
    </div>
  );
}

export function KitSupportTicket() {
  const [sent, setSent] = useState(false);
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head />
      <Button variant="ghost" className={`${TAP} tw:self-start`}><Icon name="arrow_back" size="sm" /> All tickets</Button>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-[1.4fr_1fr]">
        <div className="tw:flex tw:flex-col tw:gap-3">
          <Card>
            <CardHeader><H2>Calls go to voicemail after 5 PM</H2><CardDescription>Example Pipe Pros. Calls. Opened by the owner, Dec 20, 9:12 AM.</CardDescription>
              <CardAction><StatusBadge tone="danger">No reply for 5 business hours</StatusBadge></CardAction></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
              <div className="tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-3"><div className="tw:text-xs tw:text-muted-foreground">The business, Dec 20, 9:12 AM</div>Since yesterday, calls after 5 PM go to voicemail instead of the AI receptionist. Our hours say we close at 8 PM.</div>
              {sent && (
                <div className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-3">
                  <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><span className="tw:text-xs">Sending to the business in 8 seconds</span><Button size="sm" variant="outline" className={TAP} onClick={() => setSent(false)}>Undo</Button></div>
                  Thanks for telling us. We're checking your hours now and will update you within the hour.
                </div>
              )}
              <div className="tw:grid tw:gap-2"><Label htmlFor="t-reply">Reply to the business</Label>
                <Textarea id="t-reply" rows={3} placeholder="The business will see this" />
                <span className="tw:text-xs tw:text-muted-foreground">The business sees this in its dashboard. You have 10 seconds to undo after Send.</span></div>
              <div><Button className={TAP} onClick={() => setSent(true)}>Send reply</Button></div>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><H2>Internal notes</H2><CardDescription>Only Zella Voice staff see these.</CardDescription></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
              <div><span className="tw:text-xs tw:text-muted-foreground">admin@example.com, 10:02 AM: </span>Their after hours setting changed on Dec 19. Checking who changed it.</div>
              <div className="tw:flex tw:gap-2"><Input aria-label="Add a note" className={TAP} placeholder="Add a note" /><Button variant="outline" className={TAP}>Add note</Button></div>
            </CardContent>
          </Card>
        </div>
        <div className="tw:flex tw:flex-col tw:gap-3">
          <Card>
            <CardHeader><H2>Ticket</H2></CardHeader>
            <CardContent className="tw:grid tw:gap-3">
              <div className="tw:grid tw:gap-1"><Label htmlFor="t-st">Status</Label><NativeSelect id="t-st" defaultValue="open"><NativeSelectOption value="open">Open</NativeSelectOption><NativeSelectOption>In progress</NativeSelectOption><NativeSelectOption>Resolved</NativeSelectOption><NativeSelectOption>Closed</NativeSelectOption></NativeSelect></div>
              <div className="tw:grid tw:gap-1"><Label htmlFor="t-pr">Priority</Label><NativeSelect id="t-pr" defaultValue="Urgent"><NativeSelectOption>Low</NativeSelectOption><NativeSelectOption>Normal</NativeSelectOption><NativeSelectOption>High</NativeSelectOption><NativeSelectOption>Urgent</NativeSelectOption></NativeSelect></div>
              <div className="tw:grid tw:gap-1"><Label htmlFor="t-cat">Category</Label><NativeSelect id="t-cat" defaultValue="Calls">{CATEGORIES.map((c) => <NativeSelectOption key={c}>{c}</NativeSelectOption>)}</NativeSelect></div>
              <div className="tw:grid tw:gap-1"><Label htmlFor="t-as">Assigned to</Label><NativeSelect id="t-as"><NativeSelectOption>Not assigned</NativeSelectOption><NativeSelectOption>You</NativeSelectOption></NativeSelect></div>
              <Button variant="outline" className={TAP}>Open Example Pipe Pros</Button>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><H2>Look at this business's account</H2><CardDescription>Read only, for 2 hours, for this ticket. The business's owners are emailed, every view is recorded, and they can end it.</CardDescription></CardHeader>
            <CardContent><Button className={TAP}><Icon name="visibility" size="sm" /> Open support access</Button></CardContent>
          </Card>
        </div>
      </div>
    </div>
  );
}

export function KitSupportAccess() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head />
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>Open support access</H2><CardDescription>Example Pipe Pros, for the ticket "Calls go to voicemail after 5 PM".</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            <div className="tw:grid tw:gap-2"><Label>What you need to see</Label>
              <Label className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}><Checkbox defaultChecked /> Call transcripts</Label>
              <Label className={`${TAP} tw:flex tw:items-center tw:gap-2 tw:font-normal`}><Checkbox /> Customer contact details</Label>
              <span className="tw:text-xs tw:text-muted-foreground">Recordings are never opened this way.</span></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="a-why">Reason</Label><Textarea id="a-why" rows={2} defaultValue="Check what the AI did on the calls after 5 PM on Dec 19" />
              <span className="tw:text-xs tw:text-muted-foreground">10 to 300 characters. The business's owners see it in their email.</span></div>
            <Alert><Icon name="info" size="sm" /><AlertDescription>Needs your two step sign in. Ends at 1:12 PM, or sooner if you or the business close it.</AlertDescription></Alert>
            <div className="tw:flex tw:gap-2"><Button className={TAP}>Open for 2 hours</Button><Button variant="ghost" className={TAP}>Cancel</Button></div>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Call transcripts</H2><CardDescription>Support access open until 1:12 PM. Each page you view is recorded.</CardDescription>
            <CardAction><Button variant="outline" size="sm" className={TAP}>Close access</Button></CardAction></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            {[["Dec 19, 5:42 PM", "Caller asked for a repair; the call went to voicemail."], ["Dec 19, 6:15 PM", "Caller asked about prices; the call went to voicemail."]].map(([w, s]) => (
              <div key={w} className="tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3"><div className="tw:text-xs tw:text-muted-foreground">{w}</div><div>{s}</div><Button variant="link" className="tw:h-auto tw:p-0">Show transcript</Button></div>))}
            <span className="tw:text-xs tw:text-muted-foreground">At most 50 at a time.</span>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

export function KitSupportNew() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Head />
      <Card className="tw:max-w-[720px]">
        <CardHeader><H2>New ticket</H2><CardDescription>For a business that asked for help by phone or email. The business sees it in its dashboard.</CardDescription></CardHeader>
        <CardContent className="tw:grid tw:gap-3">
          <div className="tw:grid tw:gap-1"><Label htmlFor="n-biz">Business</Label><NativeSelect id="n-biz"><NativeSelectOption>Choose a business</NativeSelectOption></NativeSelect></div>
          <div className="tw:grid tw:gap-1"><Label htmlFor="n-sub">Subject</Label><Input id="n-sub" className={TAP} /></div>
          <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <div className="tw:grid tw:gap-1"><Label htmlFor="n-cat">Category</Label><NativeSelect id="n-cat" defaultValue=""><NativeSelectOption value="">Choose</NativeSelectOption>{CATEGORIES.map((c) => <NativeSelectOption key={c}>{c}</NativeSelectOption>)}</NativeSelect></div>
            <div className="tw:grid tw:gap-1"><Label htmlFor="n-pr">Priority</Label><NativeSelect id="n-pr" defaultValue="Normal"><NativeSelectOption>Low</NativeSelectOption><NativeSelectOption>Normal</NativeSelectOption><NativeSelectOption>High</NativeSelectOption><NativeSelectOption>Urgent</NativeSelectOption></NativeSelect></div>
          </div>
          <div className="tw:grid tw:gap-1"><Label htmlFor="n-desc">What's wrong</Label><Textarea id="n-desc" rows={4} /></div>
          <div className="tw:flex tw:gap-2"><Button className={TAP}>Create ticket</Button><Button variant="ghost" className={TAP}>Cancel</Button></div>
        </CardContent>
      </Card>
    </div>
  );
}
