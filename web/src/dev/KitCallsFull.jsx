// Mock-up only (23 Dec 2026): Calls with everything that should be there, in the shadcn UI Kit, on the approved Calls page
// (D-353, ARCHITECTURE 18.4b). It adds what the page still lacks: how a call was passed on (REQ-VOX-06), spam (REQ-MC-13), outgoing calls
// and their tries (REQ-CRM-03), the caller's earlier calls, why a call failed (§12.1) and voicemail (REQ-VOX-11).
// Organized by the owner's note of 23 Dec 2026 ("everything looks good but not organised"): three tabs (To do, All calls, Spam), the list by
// day, and an open call in one order: what happened on the left, what to do and who it is on the right.
// /dev/mockups/calls-*. Made-up data only (names "Example", 555 numbers); nothing reads or writes the server.
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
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
const TABS = [["todo", "To do", 5], ["all", "All calls"], ["spam", "Spam", 1]];

// who, direction, what happened, the line under it, when, length, result, tone
const ROWS = [
  ["Ana Example", "in", "Booked a cut and color for Thursday", "Booked, Transcript", "1:42 PM", "2 min 14 s", "Answered by Siva", "success"],
  ["Ben Example", "in", "Wants to talk about a refund", "Front desk didn't pick up, Siva took a message", "12:28 PM", "1 min 30 s", "Needs a person", "danger"],
  ["Cara Example", "out", "Calling back a missed call", "Try 1 of 2, next try today at 2:25 PM", "11:55 AM", "–", "No answer", "warning"],
  ["Cara Example", "in", "Hung up before Siva answered", "Missed call text sent", "11:51 AM", "–", "Missed", "warning"],
  ["Mia Example", "in", "Asked for Maya about bridal hair", "Passed to Maya Example, who picked up", "11:20 AM", "6 min 5 s", "Answered by your team", "success"],
  ["Unknown caller", "in", "Asked for opening hours", "Transcript", "10:05 AM", "48 s", "Answered by Siva", "success"],
  ["Leo Example", "in", "Left a voicemail about gift cards", "Voicemail, 32 s", "7:57 PM", "32 s", "Voicemail", "info"],
  ["Dan Example", "out", "Returned the call about Friday", "Called by Theo Example", "5:20 PM", "3 min 2 s", "Reached", "success"],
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

const SHOW = ["Everything", "Missed", "Outgoing", "Voicemail", "Passed to a person", "With a transcript"];
function Show({ on = "Everything" }) {
  return <div role="group" aria-label="Show" className="tw:flex tw:gap-1 tw:overflow-x-auto">{SHOW.map((l) => <Button key={l} variant={l === on ? "secondary" : "ghost"} aria-pressed={l === on} className="tw:min-h-11 tw:shrink-0">{l}</Button>)}</div>;
}

function Hub({ tab, note, children }) {
  return (
    <>
      <PageHead title="Calls" sub="Every call Siva and your team handled">
        {tab === "all" && <><Button variant="outline" className="tw:min-h-11"><Icon name="calendar_today" size="sm" />All dates</Button><Button variant="outline" className="tw:min-h-11"><Icon name="download" size="sm" />Export</Button></>}
      </PageHead>
      <Tabs value={tab} className="tw:w-full"><TabsList className="tw:h-auto! tw:max-sm:w-full">{TABS.map(([v, l, n]) => <TabsTrigger key={v} value={v} className="tw:min-h-11 tw:px-4 tw:max-sm:flex-1">{l}{n ? <span className="tw:ms-1 tw:rounded-full tw:bg-secondary tw:px-1.5 tw:text-xs tw:tabular-nums">{n}</span> : null}</TabsTrigger>)}</TabsList></Tabs>
      {note}
      {children}
    </>
  );
}

// To do: everything that waits for someone, the most urgent first. One line says why, one button does the next thing.
const TODO = [
  ["Needs a person", "They asked for someone, or Siva couldn't help", "support_agent", [
    ["Ben Example", "Wants to talk about a refund", "Front desk didn't pick up", "Waiting 1 h 20 min", "danger", "Call now"],
    ["Dan Example", "Not happy with Friday's visit", "Asked for the manager", "Waiting 35 min", "danger", "Call now"]]],
  ["Call back", "Missed calls and callbacks you promised", "phone_callback", [
    ["Mia Example", "Wants a price for bridal hair", "Callback promised on the call", "Due at 3:00 PM", "warning", "Call now"],
    ["Cara Example", "Hung up before Siva answered", "Siva tried once, no answer", "Siva calls again at 2:25 PM", "info", "Open"]]],
  ["Voicemail", "Messages nobody has answered yet", "voicemail", [
    ["Leo Example", "\"Do your gift cards expire? Please call me back.\"", "32 s, yesterday at 7:57 PM", "Not answered", "warning", "Call now"]]],
];

function TodoTab() {
  return (
    <Hub tab="todo">
      {TODO.map(([title, sub, icon, rows]) => (
        <Card key={title} className="tw:gap-0 tw:py-0">
          <div className="tw:flex tw:items-center tw:gap-3 tw:border-b tw:border-border tw:p-4">
            <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-secondary"><Icon name={icon} size="sm" /></span>
            <div className="tw:min-w-0 tw:flex-1"><h2 className="tw:text-base tw:font-semibold">{title}</h2><p className={MUTED}>{sub}</p></div>
            <span className="tw:text-sm tw:font-semibold tw:tabular-nums" aria-label={`${rows.length} waiting`}>{rows.length}</span>
          </div>
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
            {rows.map(([who, why, more, state, tone, act]) => (
              <li key={who} className="tw:grid tw:items-center tw:gap-x-4 tw:gap-y-3 tw:p-4 tw:md:grid-cols-[200px_minmax(0,1fr)_220px_104px]">
                <div className="tw:flex tw:items-center tw:gap-3"><Avatar className="tw:size-9" aria-hidden="true"><AvatarFallback>{initials(who)}</AvatarFallback></Avatar><a href="#" className="tw:font-medium tw:text-foreground tw:no-underline">{who}</a></div>
                <div className="tw:min-w-0 tw:text-sm"><p>{why}</p><p className="tw:text-muted-foreground">{more}</p></div>
                <div className="tw:max-md:flex tw:max-md:items-center tw:max-md:justify-between tw:max-md:gap-3 tw:md:contents"><span><StatusBadge tone={tone}>{state}</StatusBadge></span><Button variant={tone === "danger" ? "default" : "outline"} className="tw:min-h-11">{act}</Button></div>
              </li>
            ))}
          </ul>
        </Card>
      ))}
    </Hub>
  );
}

const DAYS = [["Today", ROWS.slice(0, 6)], ["Yesterday", ROWS.slice(6)]];
function ListPage() {
  return (
    <Hub tab="all">
      <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
        <div className="tw:flex tw:flex-col tw:gap-3 tw:p-4 tw:xl:flex-row tw:xl:items-center tw:xl:justify-between">
          <Show />
          <InputGroup className="tw:h-11 tw:xl:w-72"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search calls" placeholder="Search calls" /></InputGroup>
        </div>
        <Table>
          <TableHeader className="tw:max-md:sr-only"><TableRow>
            <TableHead className="tw:ps-4">Person</TableHead><TableHead className="tw:hidden tw:md:table-cell">What happened</TableHead>
            <TableHead className="tw:hidden tw:md:table-cell">Time</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Length</TableHead><TableHead className="tw:hidden tw:pe-4 tw:text-right tw:md:table-cell">Result</TableHead>
          </TableRow></TableHeader>
          {DAYS.map(([day, rows]) => (
            <TableBody key={day}>
              <TableRow className="tw:bg-secondary tw:hover:bg-secondary"><TableHead scope="rowgroup" colSpan={5} className="tw:h-9 tw:ps-4 tw:text-xs tw:font-semibold">{day}</TableHead></TableRow>
              {rows.map(([who, way, what, more, when, len, result, tone]) => (
                <TableRow key={who + when} className="tw:[&>td]:py-2 tw:[&>td]:whitespace-normal">
                  <TableCell className="tw:ps-4"><Person name={who}>
                    <span className="tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">{what}</span>
                    <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Way out={way === "out"} /><span aria-hidden="true" className="tw:hidden tw:md:inline">{way === "out" ? "Outgoing" : "Incoming"}</span><span className="tw:md:hidden">{when}</span></span>
                    <span className="tw:mt-1 tw:block tw:md:hidden"><StatusBadge tone={tone}>{result}</StatusBadge></span>
                  </Person></TableCell>
                  <TableCell className="tw:hidden tw:max-w-md tw:md:table-cell">{what}<span className="tw:block tw:text-xs tw:text-muted-foreground">{more}</span></TableCell>
                  <TableCell className="tw:hidden tw:whitespace-nowrap! tw:tabular-nums tw:text-muted-foreground tw:md:table-cell">{when}</TableCell>
                  <TableCell className="tw:hidden tw:whitespace-nowrap! tw:tabular-nums tw:text-muted-foreground tw:lg:table-cell">{len}</TableCell>
                  <TableCell className="tw:hidden tw:pe-4 tw:text-right tw:md:table-cell"><StatusBadge tone={tone}>{result}</StatusBadge></TableCell>
                </TableRow>
              ))}
            </TableBody>
          ))}
        </Table>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:px-4 tw:py-2"><p className={MUTED}>Showing 1 to 8 of 62</p><div className="tw:flex tw:gap-2"><Button variant="outline" disabled className="tw:min-h-11">Previous</Button><Button variant="outline" className="tw:min-h-11">Next</Button></div></div>
      </Card>
    </Hub>
  );
}

function SpamTab() {
  const rows = [["Unknown caller", "Siva isn't sure: silent for the whole call, twice today", "Today, 9:14 AM", "Please check", "warning"],
    ["Unknown caller", "Six calls in three minutes, nobody spoke", "Yesterday, 3:02 PM", "Spam", "neutral"],
    ["Unknown caller", "Marked by Theo Example: recorded sales message", "Dec 21, 11:40 AM", "Spam", "neutral"]];
  return (
    <Hub tab="spam" note={<p className={MUTED}>These calls never get a text or a call back. If one is a real person, choose Not spam and it returns to your calls.</p>}>
      <Card className="tw:py-0"><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
        {rows.map(([who, why, when, state, tone]) => (
          <li key={when} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:p-4 tw:sm:flex-nowrap">
            <Avatar className="tw:size-9" aria-hidden="true"><AvatarFallback>{initials(who)}</AvatarFallback></Avatar>
            <div className="tw:min-w-0 tw:flex-1"><p className="tw:font-medium">{who}</p><p className="tw:text-sm">{why}</p><p className="tw:text-xs tw:text-muted-foreground">{when}</p></div>
            <div className="tw:flex tw:w-full tw:flex-wrap tw:items-center tw:gap-2 tw:sm:w-auto"><StatusBadge tone={tone}>{state}</StatusBadge>
              <span className="tw:ms-auto tw:flex tw:gap-2"><Button variant="outline" className="tw:min-h-11">Not spam</Button>{tone === "warning" && <Button variant="outline" className="tw:min-h-11">It's spam</Button>}</span></div>
          </li>
        ))}
      </ul></Card>
    </Hub>
  );
}

// One call, always in the same order. Left, what happened: the summary, the steps, what was said. Right, what to do next, then who it is.
function CallPage({ name, sub, badge, tone, menu, left, right }) {
  return (
    <>
      <div className="tw:flex tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:flex tw:min-w-0 tw:items-center tw:gap-3">
          <Button variant="outline" size="icon" className="tw:size-11 tw:shrink-0" aria-label="Back to calls"><Icon name="arrow_back" size="sm" /></Button>
          <div><div className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-3 tw:gap-y-1"><h1 className="tw:text-2xl tw:font-semibold">{name}</h1><StatusBadge tone={tone}>{badge}</StatusBadge></div><p className={MUTED}>{sub}</p></div>
        </div>
        <DropdownMenu defaultOpen={menu} modal={false}>
          <DropdownMenuTrigger asChild><Button variant="outline" size="icon" className="tw:size-11 tw:shrink-0" aria-label="More for this call"><Icon name="more_horiz" size="sm" /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end" className="tw:w-56">{[["add_task", "Create task"], ["event", "Book a visit"], ["support_agent", "Needs a person"], ["gpp_maybe", "Mark as spam"]].map(([i, l]) => <DropdownMenuItem key={l} className="tw:min-h-11 tw:gap-2"><Icon name={i} size="sm" />{l}</DropdownMenuItem>)}</DropdownMenuContent>
        </DropdownMenu>
      </div>
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-3">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6 tw:lg:order-2">{right}</div>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6 tw:lg:order-1 tw:lg:col-span-2">{left}</div>
      </div>
    </>
  );
}

// Everything to do about this call, in one card: why, the one main button, who has it, and how it ended.
function NextStep({ why, main = "Call now", icon = "call", more, who = "Unassigned", what = "Choose" }) {
  return (
    <Card className={CARD}><CardHeader><CardTitle>What to do next</CardTitle><CardDescription>{why}</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4 tw:[&_[data-slot=native-select-wrapper]]:w-full">
        <Button className="tw:min-h-11"><Icon name={icon} size="sm" />{main}</Button>
        {more && <div className="tw:grid tw:grid-cols-2 tw:gap-2">{more.map((l) => <Button key={l} variant="outline" className="tw:min-h-11">{l}</Button>)}</div>}
        <div className="tw:flex tw:flex-col tw:gap-2 tw:border-t tw:border-border tw:pt-4"><Label htmlFor="m-who">Who has it</Label><NativeSelect id="m-who" className="tw:h-11"><NativeSelectOption>{who}</NativeSelectOption></NativeSelect></div>
        <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="m-what">How it ended</Label><NativeSelect id="m-what" className="tw:h-11"><NativeSelectOption>{what}</NativeSelectOption></NativeSelect></div>
        <Button variant="outline" className="tw:min-h-11">Save</Button>
      </CardContent></Card>
  );
}

// The steps of a call in order, in words: who answered, who it was passed to, and what came of it
function Steps({ title = "What happened", sub, steps }) {
  return (
    <Card className={CARD}>
      <CardHeader><CardTitle>{title}</CardTitle>{sub && <CardDescription className="tw:text-foreground">{sub}</CardDescription>}</CardHeader>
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
      </CardContent>
    </Card>
  );
}

function Said({ lines }) {
  return (
    <Card className={CARD}><CardHeader><CardTitle>What was said</CardTitle></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-3">
      {lines.map(([who, t], i) => <div key={i} className={`tw:max-w-[85%] tw:rounded-[var(--zella-radius-lg)] tw:p-3 ${who === "Siva" ? "tw:self-start tw:bg-secondary" : "tw:self-end tw:bg-primary tw:text-primary-foreground"}`}><p className="tw:text-xs tw:font-semibold">{who === "Siva" ? "Siva (AI)" : "Caller"}</p><p className="tw:text-sm">{t}</p></div>)}
    </CardContent></Card>
  );
}

function Caller({ name, phone, since, earlier, total }) {
  return (
    <Card className={`${CARD}`}><CardHeader><CardTitle>About them</CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        <p className="tw:font-medium">{name}</p><p className="tw:text-muted-foreground">{formatPhoneUs(phone)}</p><p className="tw:text-muted-foreground">{since}</p>
        <Button variant="outline" className="tw:mt-2 tw:min-h-11">Open client</Button>
        <div className="tw:mt-2 tw:border-t tw:border-border tw:pt-4"><p className="tw:font-medium">Earlier calls</p>
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">{earlier.map(([what, when, result]) => <li key={when}><a href="#" className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-3 tw:py-2 tw:text-foreground tw:no-underline"><span className="tw:min-w-0"><span className="tw:block">{what}</span><span className="tw:block tw:text-xs tw:text-muted-foreground">{when}, {result}</span></span><Icon name="chevron_right" size="sm" className="tw:shrink-0 tw:text-muted-foreground" /></a></li>)}</ul>
          <Button variant="ghost" className="tw:min-h-11 tw:w-full">See all {total} calls</Button></div>
      </CardContent></Card>
  );
}

const CARA = { name: "Cara Example", phone: "+15555550102", since: "Client since June 2026, 3 visits", total: 5, earlier: [["Moved an appointment to Monday", "Dec 12", "Answered by Siva"], ["Asked about highlights", "Nov 30", "Answered by Siva"]] };

function Transferred({ menu, spam }) {
  return (
    <>
      <CallPage name="Ben Example" badge="Needs a person" tone="danger" sub="Incoming call, today at 12:28 PM, 1 min 30 s" menu={menu}
        left={<>
          <Steps sub="Ben wants a refund for Saturday's visit and asked for a call back today." steps={[
            ["record_voice_over", "Siva answered", null, "12:28 PM"],
            ["phone_forwarded", "Passed to the front desk", "The caller asked for a person", "12:28 PM"],
            ["phone_missed", "Nobody picked up", "Siva came back to the caller", "12:29 PM", "danger"],
            ["edit_note", "Siva took a message", "An urgent callback was added for your team", "12:29 PM"],
          ]} />
          <Said lines={[["Siva", "Thank you for calling Example Salon. I'm the AI receptionist. How can I help you today?"], ["Caller", "I want to talk to someone about a refund."], ["Siva", "I'll pass you to the front desk."], ["Siva", "The front desk isn't available right now. Can I take a message and have someone call you back?"], ["Caller", "Yes, today please."]]} />
        </>}
        right={<><NextStep why="Ben is waiting for a call about a refund." more={["Mark handled", "Call later"]} who="Maya Example" what="Callback needed" />
          <Caller name="Ben Example" phone="+15555550101" since="Client since April 2026, 4 visits" total={6} earlier={[["Booked a beard trim", "Dec 18", "Answered by Siva"], ["Asked if you're open Sunday", "Dec 2", "Answered by Siva"]]} /></>} />
      {spam && <AlertDialog defaultOpen><AlertDialogContent><AlertDialogHeader><AlertDialogTitle>Mark this call as spam?</AlertDialogTitle><AlertDialogDescription>It moves to Spam, and its callback is canceled. The caller gets no texts or calls about it. You can undo this from the Spam tab.</AlertDialogDescription></AlertDialogHeader><AlertDialogFooter><AlertDialogCancel className="tw:min-h-11">Keep the call</AlertDialogCancel><AlertDialogAction className="tw:min-h-11">Mark as spam</AlertDialogAction></AlertDialogFooter></AlertDialogContent></AlertDialog>}
    </>
  );
}

// a missed call and Siva's tries to return it are one story, on one page
function MissedCall() {
  return (
    <CallPage name="Cara Example" badge="Missed" tone="warning" sub="Incoming call, today at 11:51 AM"
      left={<Steps sub="The caller hung up before Siva answered." steps={[
        ["phone_missed", "Missed call", "It rang for 4 seconds", "11:51 AM", "danger"],
        ["sms", "Text sent", "\"Hi, this is Example Salon. Sorry we missed your call. We can help you shortly. How can we assist?\"", "11:51 AM"],
        ["phone_callback", "Siva called back, no answer", "Try 1 of 2", "11:55 AM"],
        ["schedule", "Siva calls again", "Try 2 of 2, planned", "2:25 PM"],
        ["support_agent", "Then a person", "If nobody answers, your team gets a task", ""],
      ]} />}
      right={<><NextStep why="Siva calls again at 2:25 PM. You can call first." more={["Pause Siva", "I called them"]} /><Caller {...CARA} /></>} />
  );
}

function VoicemailCall() {
  return (
    <CallPage name="Leo Example" badge="Voicemail" tone="info" sub="Incoming call, yesterday at 7:57 PM, 32 s"
      left={<Card className={CARD}><CardHeader><CardTitle>What was said</CardTitle><CardDescription>Written down automatically. Kept until January 21, 2027.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-4"><div className="tw:flex tw:items-center tw:gap-3"><Button variant="outline" size="icon" className="tw:size-11" aria-label="Play the voicemail"><Icon name="play_arrow" size="sm" /></Button><Progress value={0} aria-label="Not played yet" className="tw:flex-1" /><span className="tw:text-sm tw:tabular-nums tw:text-muted-foreground">0:00 / 0:32</span></div>
          <p className="tw:text-sm">Hi, do your gift cards expire? I'd like two for the holidays. Please call me back.</p></CardContent></Card>}
      right={<><NextStep why="Leo asked for a call back. It was due today at 9:30 AM." more={["Mark handled", "Call later"]} />
        <Caller name="Leo Example" phone="+15555550104" since="Client since May 2026, 2 visits" total={3} earlier={[["Asked about gift cards", "Dec 21", "Answered by your team"], ["Booked a cut", "Nov 14", "Answered by Siva"]]} /></>} />
  );
}

const screen = (el) => () => <Shell current="calls">{el}</Shell>;
export const CALLS_FULL = {
  "calls-todo": screen(<TodoTab />),
  "calls-list": screen(<ListPage />),
  "calls-transfer": screen(<Transferred />),
  "calls-transfer-menu": screen(<Transferred menu />),
  "calls-mark-spam": screen(<Transferred spam />),
  "calls-missed": screen(<MissedCall />),
  "calls-voicemail-open": screen(<VoicemailCall />),
  "calls-spam": screen(<SpamTab />),
};
