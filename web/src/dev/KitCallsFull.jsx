// Mock-up only (23 Dec 2026): Calls with everything that should be there, in the shadcn UI Kit, on the approved Calls page
// (D-353, ARCHITECTURE 18.4b). It adds what the page still lacks: how a call was passed on (REQ-VOX-06), spam (REQ-MC-13), outgoing calls
// and their tries (REQ-CRM-03), the caller's earlier calls, why a call failed (§12.1) and voicemail (REQ-VOX-11).
// /dev/mockups/calls-*. Made-up data only (names "Example", 555 numbers); nothing reads or writes the server.
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { DropdownMenu, DropdownMenuCheckboxItem, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatPhoneUs } from "@/lib/format.js";
import { PageHead, Shell } from "./KitCrmCommonBase.jsx";

const MUTED = "tw:text-sm tw:text-muted-foreground";
const CARD = "tw:gap-4 tw:py-5";
const initials = (name) => name.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase();
const TABS = [["all", "All"], ["missed", "Missed", 2], ["attention", "Needs attention", 2], ["callbacks", "Callbacks", 1], ["voicemail", "Voicemail", 1], ["transcripts", "Transcripts"], ["spam", "Spam", 1]];

// who, direction, what happened, the line under it, when, length, result, tone
const ROWS = [
  ["Ana Example", "in", "Booked a cut and color for Thursday", "Booked, Transcript", "Today, 1:42 PM", "2 min 14 s", "Answered by Siva", "success"],
  ["Ben Example", "in", "Wants to talk about a refund", "Front desk didn't pick up, Siva took a message", "Today, 12:28 PM", "1 min 30 s", "Needs a person", "danger"],
  ["Cara Example", "out", "Calling back a missed call", "Try 1 of 2, next try today at 2:25 PM", "Today, 11:55 AM", "–", "No answer", "warning"],
  ["Cara Example", "in", "Hung up before Siva answered", "Missed call text sent", "Today, 11:51 AM", "–", "Missed", "warning"],
  ["Mia Example", "in", "Asked for Maya about bridal hair", "Passed to Maya Example, who picked up", "Today, 11:20 AM", "6 min 5 s", "Answered by your team", "success"],
  ["Unknown caller", "in", "Asked for opening hours", "Transcript", "Today, 10:05 AM", "48 s", "Answered by Siva", "success"],
  ["Leo Example", "in", "Left a voicemail about gift cards", "Voicemail, 32 s", "Yesterday, 7:57 PM", "32 s", "Voicemail", "info"],
  ["Dan Example", "out", "Returned the call about Friday", "Called by Theo Example", "Yesterday, 5:20 PM", "3 min 2 s", "Reached", "success"],
];

function Person({ name, children }) {
  return (
    <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3">
      <Avatar className="tw:size-9" aria-hidden="true"><AvatarFallback>{initials(name)}</AvatarFallback></Avatar>
      <span className="tw:min-w-0"><a href="#" className="tw:block tw:font-medium tw:text-foreground tw:no-underline">{name}</a>{children}</span>
    </div>
  );
}

const Way = ({ out }) => <span className="tw:inline-flex tw:items-center tw:gap-1"><Icon name={out ? "call_made" : "call_received"} size="sm" className="tw:text-muted-foreground" /><span className="tw:sr-only">{out ? "Outgoing" : "Incoming"}</span></span>;

function Filters({ open }) {
  const groups = [["Direction", [["Incoming", true], ["Outgoing", true]]],
    ["Result", [["Answered by Siva"], ["Answered by your team"], ["Needs a person"], ["No answer"]]],
    ["Has", [["Recording"], ["Transcript"], ["Follow up"]]]];
  return (
    <DropdownMenu defaultOpen={open} modal={false}>
      <DropdownMenuTrigger asChild><Button variant="outline" className="tw:h-11 tw:shrink-0"><Icon name="filter_list" size="sm" /><span className="tw:max-sm:sr-only">Filters</span></Button></DropdownMenuTrigger>
      <DropdownMenuContent align="start" className="tw:max-h-none! tw:w-64">
        {groups.map(([title, items], n) => (
          <div key={title}>{n > 0 && <DropdownMenuSeparator />}<DropdownMenuLabel>{title}</DropdownMenuLabel>
            {items.map(([l, on]) => <DropdownMenuCheckboxItem key={l} checked={Boolean(on)} className="tw:min-h-11">{l}</DropdownMenuCheckboxItem>)}</div>
        ))}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

function Hub({ tab, filters, note, children }) {
  return (
    <>
      <PageHead title="Calls" sub="Every call Siva and your team handled">
        <Button variant="outline" className="tw:min-h-11"><Icon name="calendar_today" size="sm" />All dates</Button>
        <Button className="tw:min-h-11"><Icon name="download" size="sm" />Export</Button>
      </PageHead>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:flex tw:flex-col tw:gap-4 tw:p-4">
          <Tabs value={tab} className="tw:w-full tw:overflow-x-auto">
            <TabsList className="tw:h-auto!">{TABS.map(([v, l, n]) => <TabsTrigger key={v} value={v} className="tw:min-h-11 tw:px-3">{l}{n ? <span className="tw:ms-1 tw:rounded-full tw:bg-secondary tw:px-1.5 tw:text-xs tw:tabular-nums">{n}</span> : null}</TabsTrigger>)}</TabsList>
          </Tabs>
          {note}
          <div className="tw:flex tw:gap-2">
            <InputGroup className="tw:h-11 tw:min-w-0 tw:flex-1 tw:sm:max-w-80"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search calls" placeholder="Search calls" /></InputGroup>
            {tab === "all" && <Filters open={filters} />}
          </div>
        </div>
        {children}
      </Card>
    </>
  );
}

function ListPage({ filters }) {
  return (
    <Hub tab="all" filters={filters}>
      <Table>
        <TableHeader><TableRow>
          <TableHead className="tw:ps-4">Caller</TableHead><TableHead className="tw:hidden tw:md:table-cell">What happened</TableHead>
          <TableHead className="tw:hidden tw:lg:table-cell">When</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Length</TableHead><TableHead className="tw:hidden tw:pe-4 tw:text-right tw:md:table-cell">Result</TableHead>
        </TableRow></TableHeader>
        <TableBody>
          {ROWS.map(([who, way, what, more, when, len, result, tone]) => (
            <TableRow key={who + when} className="tw:[&>td]:py-2 tw:[&>td]:whitespace-normal">
              <TableCell className="tw:ps-4"><Person name={who}>
                <span className="tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">{what}</span>
                <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Way out={way === "out"} /><span aria-hidden="true" className="tw:hidden tw:lg:inline">{way === "out" ? "Outgoing" : "Incoming"}</span><span className="tw:lg:hidden">{when}</span></span>
                <span className="tw:mt-1 tw:block tw:md:hidden"><StatusBadge tone={tone}>{result}</StatusBadge></span>
              </Person></TableCell>
              <TableCell className="tw:hidden tw:max-w-md tw:md:table-cell">{what}<span className="tw:block tw:text-xs tw:text-muted-foreground">{more}</span></TableCell>
              <TableCell className="tw:hidden tw:whitespace-nowrap! tw:text-muted-foreground tw:lg:table-cell">{when}</TableCell>
              <TableCell className="tw:hidden tw:whitespace-nowrap! tw:tabular-nums tw:text-muted-foreground tw:lg:table-cell">{len}</TableCell>
              <TableCell className="tw:hidden tw:pe-4 tw:text-right tw:md:table-cell"><StatusBadge tone={tone}>{result}</StatusBadge></TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:px-4 tw:py-2"><p className={MUTED}>Showing 1 to 8 of 62</p><div className="tw:flex tw:gap-2"><Button variant="outline" disabled className="tw:min-h-11">Previous</Button><Button variant="outline" className="tw:min-h-11">Next</Button></div></div>
    </Hub>
  );
}

function VoicemailTab() {
  const rows = [["Leo Example", "Hi, do your gift cards expire? I'd like two for the holidays. Please call me back.", "Yesterday, 7:57 PM", "32 s", "Callback due", "warning"],
    ["Unknown caller", "Hello, I left a scarf at the salon on Saturday. It's green.", "Dec 21, 6:12 PM", "18 s", "Called back", "success"],
    ["Mia Example", "It's Mia. No need to call, I booked online.", "Dec 20, 8:30 PM", "9 s", "Nothing to do", "neutral"]];
  return (
    <Hub tab="voicemail" note={<p className={MUTED}>Callers are told their message is recorded. Voicemails are kept for 30 days.</p>}>
      <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:border-t tw:border-border tw:p-0">
        {rows.map(([who, said, when, len, state, tone]) => (
          <li key={when} className="tw:flex tw:flex-wrap tw:items-start tw:gap-3 tw:p-4 tw:sm:flex-nowrap">
            <Button variant="outline" size="icon" className="tw:size-11 tw:shrink-0" aria-label={`Play the voicemail from ${who}`}><Icon name="play_arrow" size="sm" /></Button>
            <div className="tw:min-w-0 tw:flex-1"><p className="tw:font-medium">{who}</p><p className="tw:text-sm">{said}</p><p className="tw:text-xs tw:text-muted-foreground">{when}, {len}</p></div>
            <div className="tw:flex tw:w-full tw:items-center tw:justify-between tw:gap-3 tw:sm:w-auto"><StatusBadge tone={tone}>{state}</StatusBadge><Button variant={tone === "warning" ? "default" : "outline"} className="tw:min-h-11">{tone === "warning" ? "Call back" : "Open"}</Button></div>
          </li>
        ))}
      </ul>
    </Hub>
  );
}

function SpamTab() {
  const rows = [["Unknown caller", "Siva isn't sure: silent for the whole call, twice today", "Today, 9:14 AM", "Please check", "warning"],
    ["Unknown caller", "Six calls in three minutes, nobody spoke", "Yesterday, 3:02 PM", "Spam", "neutral"],
    ["Unknown caller", "Marked by Theo Example: recorded sales message", "Dec 21, 11:40 AM", "Spam", "neutral"]];
  return (
    <Hub tab="spam" note={<p className={MUTED}>These calls never get a text or a call back. If one is a real person, choose Not spam and it returns to your calls.</p>}>
      <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:border-t tw:border-border tw:p-0">
        {rows.map(([who, why, when, state, tone]) => (
          <li key={when} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:p-4 tw:sm:flex-nowrap">
            <Avatar className="tw:size-9" aria-hidden="true"><AvatarFallback>{initials(who)}</AvatarFallback></Avatar>
            <div className="tw:min-w-0 tw:flex-1"><p className="tw:font-medium">{who}</p><p className="tw:text-sm">{why}</p><p className="tw:text-xs tw:text-muted-foreground">{when}</p></div>
            <div className="tw:flex tw:w-full tw:flex-wrap tw:items-center tw:gap-2 tw:sm:w-auto"><StatusBadge tone={tone}>{state}</StatusBadge>
              <span className="tw:ms-auto tw:flex tw:gap-2"><Button variant="outline" className="tw:min-h-11">Not spam</Button>{tone === "warning" && <Button variant="outline" className="tw:min-h-11">It's spam</Button>}</span></div>
          </li>
        ))}
      </ul>
    </Hub>
  );
}

// One call. Every kind has the same places: what happened and what was said on the left, the person and the work on the right.
function CallPage({ name, sub, main, alert, left, right, menu }) {
  return (
    <>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3">
        <div className="tw:flex tw:min-w-0 tw:items-center tw:gap-3">
          <Button variant="outline" size="icon" className="tw:size-11 tw:shrink-0" aria-label="Back to calls"><Icon name="arrow_back" size="sm" /></Button>
          <div><h1 className="tw:text-2xl tw:font-semibold">{name}</h1><p className={MUTED}>{sub}</p></div>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          {main !== "call" && <Button variant="outline" className="tw:min-h-11"><Icon name="call" size="sm" />Call back</Button>}
          <Button variant="outline" className="tw:min-h-11"><Icon name="add_task" size="sm" />Create task</Button>
          {main === "call" ? <Button className="tw:min-h-11"><Icon name="call" size="sm" />Call now</Button> : <Button className="tw:min-h-11"><Icon name="event" size="sm" />Book</Button>}
          <DropdownMenu defaultOpen={menu} modal={false}>
            <DropdownMenuTrigger asChild><Button variant="outline" size="icon" className="tw:size-11" aria-label="More for this call"><Icon name="more_horiz" size="sm" /></Button></DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="tw:w-56">{[["support_agent", "Needs a person"], ["person_add", "Assign to someone"], ["gpp_maybe", "Mark as spam"]].map(([i, l]) => <DropdownMenuItem key={l} className="tw:min-h-11 tw:gap-2"><Icon name={i} size="sm" />{l}</DropdownMenuItem>)}</DropdownMenuContent>
          </DropdownMenu>
        </div>
      </div>
      {alert}
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-3"><div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4 tw:max-lg:order-2 tw:lg:col-span-2">{left}</div><div className="tw:contents tw:lg:flex tw:lg:min-w-0 tw:lg:flex-col tw:lg:gap-4">{right}</div></div>
    </>
  );
}

// The steps of a call in order, in words: who answered, who it was passed to, and what came of it
function Steps({ title, sub, steps, children }) {
  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>{title}</CardTitle>{sub && <CardDescription>{sub}</CardDescription>}</CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">
          {steps.map(([icon, what, more, when, tone], n) => (
            <li key={what + n} className="tw:relative tw:flex tw:gap-3 tw:pb-4 tw:last:pb-0">
              {n < steps.length - 1 && <span aria-hidden="true" className="tw:absolute tw:top-9 tw:bottom-0 tw:left-[17px] tw:w-px tw:bg-border" />}
              <span aria-hidden="true" className={`tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full ${tone === "danger" ? "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]" : tone === "success" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : "tw:bg-secondary"}`}><Icon name={icon} size="sm" /></span>
              <div className="tw:min-w-0 tw:flex-1 tw:text-sm"><p className="tw:font-medium">{what}</p>{more && <p className="tw:text-muted-foreground">{more}</p>}</div>
              <span className="tw:shrink-0 tw:text-sm tw:tabular-nums tw:text-muted-foreground">{when}</span>
            </li>
          ))}
        </ol>
        {children}
      </CardContent>
    </Card>
  );
}

function Said({ lines }) {
  return (
    <Card className={CARD}><CardHeader><CardTitle>Transcript</CardTitle></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-3">
      {lines.map(([who, t], i) => <div key={i} className={`tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:p-3 ${who === "Siva" ? "tw:self-start tw:bg-secondary" : "tw:self-end tw:bg-primary tw:text-primary-foreground"}`}><p className="tw:text-xs tw:font-semibold">{who === "Siva" ? "Siva (AI)" : "Caller"}</p><p className="tw:text-sm">{t}</p></div>)}
    </CardContent></Card>
  );
}

function Player({ title, sub, length }) {
  return (
    <Card className={CARD}><CardHeader><CardTitle>{title}</CardTitle><CardDescription>{sub}</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:items-center tw:gap-3"><Button size="icon" className="tw:size-11" aria-label={`Play the ${title.toLowerCase()}`}><Icon name="play_arrow" size="sm" /></Button><Progress value={0} aria-label="Not played yet" className="tw:flex-1" /><span className="tw:text-sm tw:tabular-nums tw:text-muted-foreground">0:00 / {length}</span></CardContent></Card>
  );
}

const Summary = ({ children, badge, tone }) => <Card className={`${CARD} tw:max-lg:order-1`}><CardHeader><CardTitle>Siva's summary</CardTitle></CardHeader><CardContent className="tw:flex tw:flex-col tw:items-start tw:gap-2 tw:text-sm"><p>{children}</p>{badge && <StatusBadge tone={tone}>{badge}</StatusBadge>}</CardContent></Card>;

function Caller({ title = "Caller", name, phone, since, earlier, total }) {
  return (
    <Card className={`${CARD} tw:max-lg:order-3`}><CardHeader><CardTitle>{title}</CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        <p className="tw:font-medium">{name}</p><p className="tw:text-muted-foreground">{formatPhoneUs(phone)}</p><p className="tw:text-muted-foreground">{since}</p>
        <Button variant="outline" className="tw:mt-2 tw:min-h-11">Open client</Button>
        <div className="tw:mt-2 tw:border-t tw:border-border tw:pt-4"><p className="tw:font-medium">Earlier calls</p>
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">{earlier.map(([what, when, result]) => <li key={when}><a href="#" className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-3 tw:py-2 tw:text-foreground tw:no-underline"><span className="tw:min-w-0"><span className="tw:block">{what}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{when}, {result}</span></span><Icon name="chevron_right" size="sm" className="tw:shrink-0 tw:text-muted-foreground" /></a></li>)}</ul>
          <Button variant="ghost" className="tw:min-h-11 tw:w-full">See all {total} calls</Button></div>
      </CardContent></Card>
  );
}

function Outcome({ who = "Unassigned", what = "Choose" }) {
  return (
    <Card className={`${CARD} tw:max-lg:order-3`}><CardHeader><CardTitle>Outcome and owner</CardTitle></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4 tw:[&_[data-slot=native-select-wrapper]]:w-full">
      <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="m-who">Assigned to</Label><NativeSelect id="m-who" className="tw:h-11"><NativeSelectOption>{who}</NativeSelectOption></NativeSelect></div>
      <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="m-what">What happened?</Label><NativeSelect id="m-what" className="tw:h-11"><NativeSelectOption>{what}</NativeSelectOption></NativeSelect></div>
      <Button variant="outline" className="tw:min-h-11">Save outcome</Button>
    </CardContent></Card>
  );
}

const CARA = { name: "Cara Example", phone: "+15555550102", since: "Client since June 2026, 3 visits", total: 5, earlier: [["Moved an appointment to Monday", "Dec 12", "Answered by Siva"], ["Asked about highlights", "Nov 30", "Answered by Siva"]] };

function Transferred({ menu, spam }) {
  return (
    <>
      <CallPage name="Call with Ben Example" sub="Today, 12:28 PM · 1 min 30 s · Incoming" main="call" menu={menu}
        alert={<Alert className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]"><Icon name="support_agent" size="sm" /><AlertTitle>Ben is waiting for a person</AlertTitle><AlertDescription><p>They asked for the front desk about a refund, and nobody picked up.</p><Button variant="outline" className="tw:mt-2 tw:min-h-11 tw:text-foreground">Mark handled</Button></AlertDescription></Alert>}
        left={<>
          <Steps title="How the call went" steps={[
            ["record_voice_over", "Siva answered", null, "12:28 PM"],
            ["phone_forwarded", "Passed to the front desk", "The caller asked for a person", "12:28 PM"],
            ["phone_missed", "Nobody picked up", "Siva came back to the caller", "12:29 PM", "danger"],
            ["edit_note", "Siva took a message", "An urgent callback was added for your team", "12:29 PM"],
          ]} />
          <Said lines={[["Siva", "Thank you for calling Example Salon. I'm the AI receptionist. How can I help you today?"], ["Caller", "I want to talk to someone about a refund."], ["Siva", "I'll pass you to the front desk."], ["Siva", "The front desk isn't available right now. Can I take a message and have someone call you back?"], ["Caller", "Yes, today please."]]} />
        </>}
        right={<><Summary badge="Needs a person" tone="danger">Ben wants a refund for Saturday's visit and asked for a call back today.</Summary>
          <Caller name="Ben Example" phone="+15555550101" since="Client since April 2026, 4 visits" total={6} earlier={[["Booked a beard trim", "Dec 18", "Answered by Siva"], ["Asked if you're open Sunday", "Dec 2", "Answered by Siva"]]} />
          <Outcome who="Maya Example" what="Callback needed" /></>} />
      {spam && <AlertDialog defaultOpen><AlertDialogContent><AlertDialogHeader><AlertDialogTitle>Mark this call as spam?</AlertDialogTitle><AlertDialogDescription>It moves to Spam, and its callback is canceled. The caller gets no texts or calls about it. You can undo this from the Spam tab.</AlertDialogDescription></AlertDialogHeader><AlertDialogFooter><AlertDialogCancel className="tw:min-h-11">Keep the call</AlertDialogCancel><AlertDialogAction className="tw:min-h-11">Mark as spam</AlertDialogAction></AlertDialogFooter></AlertDialogContent></AlertDialog>}
    </>
  );
}

function MissedCall() {
  return (
    <CallPage name="Missed call from Cara Example" sub="Today, 11:51 AM · Incoming" main="call"
      left={<Steps title="What happened" sub="The caller hung up before Siva answered." steps={[
        ["phone_missed", "Missed call", "It rang for 4 seconds", "11:51 AM", "danger"],
        ["sms", "Missed call text sent", "\"Hi, this is Example Salon. Sorry we missed your call. We can help you shortly. How can we assist?\"", "11:51 AM"],
        ["phone_callback", "Siva called back, no answer", "Try 1 of 2", "11:55 AM"],
        ["schedule", "Next try", "If nobody answers, a person on your team is asked to call", "2:25 PM"],
      ]}><div className="tw:flex tw:flex-wrap tw:gap-2"><Button variant="outline" className="tw:min-h-11">Pause calls</Button><Button variant="outline" className="tw:min-h-11">I called them</Button></div></Steps>}
      right={<><Caller {...CARA} /><Outcome /></>} />
  );
}

function OutgoingCall() {
  return (
    <CallPage name="Call to Cara Example" sub="Today, 11:55 AM · Outgoing · Made by Siva" main="call"
      left={<Steps title="Tries" sub="Calling back a missed call from 11:51 AM today." steps={[
        ["phone_missed", "Try 1: no answer", "No message was left", "11:55 AM", "danger"],
        ["schedule", "Try 2", "Planned for today", "2:25 PM"],
        ["support_agent", "Then a person", "If try 2 isn't answered, your team gets a task", ""],
      ]}><div className="tw:flex tw:flex-wrap tw:gap-2"><Button variant="outline" className="tw:min-h-11">Ask Siva to call now</Button><Button variant="outline" className="tw:min-h-11">Pause calls</Button><Button variant="outline" className="tw:min-h-11">Stop calling</Button></div></Steps>}
      right={<><Caller title="Customer" {...CARA} /><Outcome /></>} />
  );
}

function VoicemailCall() {
  return (
    <CallPage name="Voicemail from Leo Example" sub="Yesterday, 7:57 PM · 32 s · Incoming" main="call"
      left={<><Player title="Voicemail" sub="Kept until January 21, 2027" length="0:32" />
        <Card className={CARD}><CardHeader><CardTitle>What they said</CardTitle><CardDescription>Written down automatically. Play it if a word looks wrong.</CardDescription></CardHeader><CardContent className="tw:text-sm">Hi, do your gift cards expire? I'd like two for the holidays. Please call me back.</CardContent></Card></>}
      right={<><Card className={`${CARD} tw:max-lg:order-1`}><CardHeader><CardTitle>Follow up</CardTitle></CardHeader><CardContent className="tw:flex tw:flex-col tw:items-start tw:gap-2 tw:text-sm"><p>Callback, due today at 9:30 AM</p><StatusBadge tone="danger">Overdue</StatusBadge><Button variant="outline" className="tw:min-h-11">Mark done</Button></CardContent></Card>
        <Caller name="Leo Example" phone="+15555550104" since="Client since May 2026, 2 visits" total={3} earlier={[["Asked about gift cards", "Dec 21", "Answered by your team"], ["Booked a cut", "Nov 14", "Answered by Siva"]]} /></>} />
  );
}

const screen = (el) => () => <Shell current="calls">{el}</Shell>;
export const CALLS_FULL = {
  "calls-list": screen(<ListPage />),
  "calls-filters": screen(<ListPage filters />),
  "calls-transfer": screen(<Transferred />),
  "calls-transfer-menu": screen(<Transferred menu />),
  "calls-mark-spam": screen(<Transferred spam />),
  "calls-missed": screen(<MissedCall />),
  "calls-outgoing": screen(<OutgoingCall />),
  "calls-voicemail": screen(<VoicemailTab />),
  "calls-voicemail-open": screen(<VoicemailCall />),
  "calls-spam": screen(<SpamTab />),
};
