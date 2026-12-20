// Mock up only (owner, 20 Dec 2026: "ohk go ahead" on AI and phone). The owner's answers of 20 Dec 2026: six tabs
// (Today, Numbers, Receptionists, Calls, Quality, Switches); the Providers view leaves AI and phone and Today links to
// the Providers page; vendors are named with their role ("Telnyx, the phone carrier"), never raw IDs or permission
// keys; both owners are "a Zella Voice owner". Real data from production (read only, 20 Dec 2026): 5 receptionists, all
// off; no phone numbers yet; 5 old calls, none in the last 30 days; the 22 switches and their state (payments and voice
// samples on, the rest off or never set). Names of businesses are examples; caller numbers are never shown in full.
//   /dev/mockups/aiphone-today  /aiphone-numbers  /aiphone-receptionists  /aiphone-calls  /aiphone-quality  /aiphone-switches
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
const TABS = [["today", "Today"], ["numbers", "Numbers"], ["receptionists", "Receptionists"], ["calls", "Calls"], ["quality", "Quality"], ["switches", "Switches"]];

function Frame({ tab, waiting = 0, children, action }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">AI and phone</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">AI receptionists, phone numbers and calls for every business. Updated 2:14 PM.</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button>
          {action}
        </div>
      </div>
      <nav aria-label="AI and phone" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, t]) => (
          <a key={k} href={`/dev/mockups/aiphone-${k}`} aria-current={tab === k ? "page" : undefined}
            className={`tw:inline-flex ${TAP} tw:items-center tw:gap-1.5 tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline ${tab === k ? "tw:border-[var(--zella-coral)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {t}{k === "today" && waiting > 0 && <StatusBadge tone="warning">{String(waiting)}</StatusBadge>}
          </a>
        ))}
      </nav>
      {children}
    </div>
  );
}

function Stat({ label, value, note, tone }) {
  return (
    <Card className="tw:gap-1 tw:py-4"><CardContent className="tw:px-4">
      <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
      <div className="tw:flex tw:items-center tw:gap-2 tw:text-2xl tw:font-semibold">{value}{tone && <StatusBadge tone={tone[0]}>{tone[1]}</StatusBadge>}</div>
      {note && <div className="tw:text-xs tw:text-muted-foreground">{note}</div>}
    </CardContent></Card>
  );
}

function Toggle({ view, setView }) {
  return (
    <div role="group" aria-label="Mock up" className="tw:flex tw:gap-2">
      {[["today", "Today (as production)"], ["filled", "Filled (examples)"]].map(([k, t]) => (
        <Button key={k} variant={view === k ? "secondary" : "ghost"} size="sm" aria-pressed={view === k} onClick={() => setView(k)}>{t}</Button>))}
    </div>
  );
}

function Empty({ icon, title, text, children }) {
  return (
    <Card><CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
      <Icon name={icon} />
      <div className="tw:font-semibold">{title}</div>
      <p className="tw:m-0 tw:max-w-md tw:text-sm tw:text-muted-foreground">{text}</p>
      {children}
    </CardContent></Card>
  );
}

// ---------------------------------------------------------------- Today
export function KitAiToday() {
  const [view, setView] = useState("today");
  const filled = view === "filled";
  return (
    <Frame tab="today" waiting={filled ? 2 : 0} action={<Button variant="outline" className={TAP}><Icon name="power_settings_new" size="sm" /> Stop something</Button>}>
      <div className="tw:flex tw:justify-end"><Toggle view={view} setView={setView} /></div>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4">
        <Stat label="Receptionists answering" value={filled ? "4" : "0"} note={filled ? "1 off" : "5 receptionists, all off"} />
        <Stat label="Phone numbers" value={filled ? "6" : "0"} note={filled ? "1 paused" : "None bought or assigned yet"} />
        <Stat label="Calls today" value={filled ? "38" : "0"} note={filled ? "35 answered by the AI, 3 handed to the team" : "No calls in the last 30 days"} />
        <Stat label="Outbound AI calls" value="Off" note="The switch is off, so the AI makes no calls" />
      </div>
      <Card>
        <CardHeader><H2>Waiting for a Zella Voice owner</H2><CardDescription>Moves of a number to another business, switches asked to be turned on, and number orders. Nobody approves their own request.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          {!filled ? <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Nothing is waiting.</p> : [
            ["Move a number", "(555) 010-0142 from Example Pipe Pros to Example Cool Air", "Asked by admin@example.com, Dec 20, 10:12 AM. The number keeps working until the move is approved."],
            ["Turn on a switch", "Texts", "Asked by admin@example.com, Dec 20, 9:40 AM. A second Zella Voice owner approves."],
          ].map(([kind, what, by]) => (
            <div key={what} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:p-3">
              <div className="tw:min-w-0"><div className="tw:text-sm tw:text-muted-foreground">{kind}</div><div className="tw:font-medium">{what}</div><div className="tw:text-xs tw:text-muted-foreground">{by}</div></div>
              <div className="tw:flex tw:gap-2"><Button className={TAP}>Approve</Button><Button variant="outline" className={TAP}>Decline</Button></div>
            </div>
          ))}
        </CardContent>
      </Card>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>Providers</H2><CardDescription>Health is checked only while provider checks are on.</CardDescription>
            <CardAction><Button variant="outline" size="sm" className={TAP}>Open Providers</Button></CardAction></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            {[["Vapi, the voice provider", "Not checked"], ["Telnyx, the phone carrier", "Not checked"]].map(([n, s]) => (
              <div key={n} className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span>{n}</span><StatusBadge tone="neutral">{s}</StatusBadge></div>))}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Find a call</H2><CardDescription>For a support case. Your reason is recorded, and the caller's number is never shown.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            <div className="tw:grid tw:gap-2"><Label htmlFor="fc-biz">Business</Label>
              <NativeSelect id="fc-biz"><NativeSelectOption>Choose a business</NativeSelectOption></NativeSelect></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="fc-when">Around</Label><Input id="fc-when" className={TAP} defaultValue="Dec 19, 2026, 3:00 PM" /></div>
            <div className="tw:grid tw:gap-2"><Label htmlFor="fc-why">Reason</Label><Input id="fc-why" className={TAP} placeholder="The support case it is for" /></div>
            <div><Button className={TAP}>Find</Button></div>
          </CardContent>
        </Card>
      </div>
    </Frame>
  );
}

// ---------------------------------------------------------------- Numbers
const NUMBERS = [
  ["(555) 010-0142", "Example Pipe Pros", "Main line", "Answering", "success"],
  ["(555) 010-0178", "Example Glow Salon", "Main line", "Answering", "success"],
  ["(555) 010-0190", "Example Cool Air", "Second location", "Paused", "warning"],
  ["(555) 010-0203", "Not assigned", "", "Ready to assign", "info"],
];
export function KitAiNumbers() {
  const [view, setView] = useState("today");
  return (
    <Frame tab="numbers" action={<><Button variant="outline" className={TAP}>Ask to buy a number</Button><Button className={TAP}><Icon name="add" size="sm" /> Assign a number</Button></>}>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <InputGroup className="tw:w-64"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput aria-label="Search numbers" placeholder="Search a number or business" /></InputGroup>
        <Toggle view={view} setView={setView} />
      </div>
      {view === "today" ? (
        <Empty icon="call" title="No phone numbers yet" text="A number is bought from Telnyx, the phone carrier, after an owner approves the order, then assigned to a business. Number buying is off, so approved orders wait until it is on.">
          <Button variant="outline" className={TAP}>Ask to buy a number</Button>
        </Empty>
      ) : (
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>Number</TableHead><TableHead>Business</TableHead><TableHead>Status</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>{NUMBERS.map(([n, b, l, s, t]) => (
              <TableRow key={n}>
                <TableCell className="tw:font-medium">{n}</TableCell>
                <TableCell className="tw:whitespace-normal"><div>{b}</div>{l && <div className="tw:text-xs tw:text-muted-foreground">{l}</div>}</TableCell>
                <TableCell><StatusBadge tone={t}>{s}</StatusBadge></TableCell>
                <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Open</Button></TableCell>
              </TableRow>))}</TableBody>
          </Table>
        </CardContent></Card>
      )}
      <Card>
        <CardHeader><H2>(555) 010-0190</H2><CardDescription>Opened from the list, in a side panel. Example Cool Air, Second location.</CardDescription>
          <CardAction><StatusBadge tone="warning">Paused</StatusBadge></CardAction></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
          <dl className="tw:m-0 tw:grid tw:gap-2 tw:sm:grid-cols-2">
            {[["Carrier", "Telnyx, the phone carrier"], ["Voice", "Linked to the business's AI receptionist"], ["Texts", "On the business's own messaging profile"], ["Paused", "Dec 18, 2026, by admin@example.com: storm closure"]].map(([k, v]) => (
              <div key={k}><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>))}
          </dl>
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button className={TAP}>Resume</Button><Button variant="outline" className={TAP}>Move to another business</Button>
            <Button variant="outline" className={TAP}>Place a test call</Button><Button variant="ghost" className={TAP}>Release</Button>
          </div>
          <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Moving and releasing ask for a reason. A move waits for a Zella Voice owner.</p>
        </CardContent>
      </Card>
    </Frame>
  );
}

// ---------------------------------------------------------------- Receptionists
const RECEPTIONISTS = [["Example Pipe Pros", "Plumbing"], ["Example Glow Salon", "Beauty & Salon"], ["Example Cool Air", "HVAC"], ["Example Fit Studio", "Fitness"], ["Example Smile Dental", "Dental"]];
export function KitAiReceptionists() {
  return (
    <Frame tab="receptionists">
      <Alert><Icon name="info" size="sm" /><AlertTitle>All 5 receptionists are off</AlertTitle>
        <AlertDescription>Each test business has one. A receptionist answers once its business goes live and has a number.</AlertDescription></Alert>
      <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
        {[["All", 5], ["Answering", 0], ["Off", 5], ["No transfer number", 5]].map(([t, n], i) => (
          <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t} <span className="tw:text-xs tw:text-muted-foreground">{n}</span></Button>))}
      </div>
      <Card className="tw:py-0"><CardContent className="tw:px-0">
        <Table>
          <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Status</TableHead><TableHead>Transfers to</TableHead><TableHead className="tw:text-right"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
          <TableBody>{RECEPTIONISTS.map(([b, ind]) => (
            <TableRow key={b}>
              <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{b}</div><div className="tw:text-xs tw:text-muted-foreground">{ind}</div></TableCell>
              <TableCell><StatusBadge tone="neutral">Off</StatusBadge></TableCell>
              <TableCell className="tw:text-muted-foreground">Not set</TableCell>
              <TableCell className="tw:text-right"><Button variant="ghost" size="sm" className={TAP}>Open</Button></TableCell>
            </TableRow>))}</TableBody>
        </Table>
      </CardContent></Card>
      <Card>
        <CardHeader><H2>AI changes</H2><CardDescription>A change to the AI model or its instructions for every receptionist. It starts on one pilot business, then 5% for 48 hours, then everyone, each step approved by a Zella Voice owner.</CardDescription>
          <CardAction><Button variant="outline" size="sm" className={TAP}>Propose a change</Button></CardAction></CardHeader>
        <CardContent><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No change is in progress.</p></CardContent>
      </Card>
    </Frame>
  );
}

// ---------------------------------------------------------------- Calls
const CALLS = [
  ["Dec 20, 1:52 PM", "Example Pipe Pros", "Caller ending 0187", "Answered by the AI", "success", "Booked a repair for Monday", "3 min"],
  ["Dec 20, 1:40 PM", "Example Glow Salon", "Caller ending 4410", "Handed to the team", "warning", "Asked about a refund", "1 min"],
  ["Dec 20, 1:21 PM", "Example Cool Air", "Caller ending 9025", "Answered by the AI", "success", "Emergency: no heat, sent to on call", "2 min"],
  ["Dec 20, 12:58 PM", "Example Pipe Pros", "Unknown caller", "Missed", "danger", "Hung up before the greeting", "0 min"],
];
export function KitAiCalls() {
  const [view, setView] = useState("today");
  return (
    <Frame tab="calls">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
          {["All", "Answered by the AI", "Handed to the team", "Missed", "Emergencies"].map((t, i) => (
            <Button key={t} variant={i === 0 ? "secondary" : "ghost"} size="sm" className={TAP}>{t}</Button>))}
        </div>
        <Toggle view={view} setView={setView} />
      </div>
      {view === "today" ? (
        <Empty icon="call_log" title="No calls in the last 30 days" text="Each call shows here with the business, what happened and a short summary. The caller's number is never shown, only its last four digits." />
      ) : (
        <Card className="tw:py-0"><CardContent className="tw:px-0">
          <Table>
            <TableHeader><TableRow><TableHead>When</TableHead><TableHead>Business</TableHead><TableHead>What happened</TableHead><TableHead className="tw:text-right">Length</TableHead></TableRow></TableHeader>
            <TableBody>{CALLS.map(([w, b, c, s, t, sum, len]) => (
              <TableRow key={w + b}>
                <TableCell className="tw:whitespace-nowrap">{w}</TableCell>
                <TableCell className="tw:whitespace-normal"><div>{b}</div><div className="tw:text-xs tw:text-muted-foreground">{c}</div></TableCell>
                <TableCell className="tw:whitespace-normal"><StatusBadge tone={t}>{s}</StatusBadge><div className="tw:text-xs tw:text-muted-foreground">{sum}</div></TableCell>
                <TableCell className="tw:text-right">{len}</TableCell>
              </TableRow>))}</TableBody>
          </Table>
        </CardContent></Card>
      )}
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Opening a call's transcript asks for a reason and is recorded. Only an admin allowed to read call content can open it.</p>
    </Frame>
  );
}

// ---------------------------------------------------------------- Quality
export function KitAiQuality() {
  const [view, setView] = useState("today");
  const filled = view === "filled";
  return (
    <Frame tab="quality">
      <div className="tw:flex tw:justify-end"><Toggle view={view} setView={setView} /></div>
      <div className="tw:grid tw:grid-cols-1 tw:gap-3 tw:md:grid-cols-3">
        <Card>
          <CardHeader><H2>Calls to check</H2><CardDescription>A few calls picked each week for a Zella Voice owner to listen to and mark.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            {!filled ? <p className="tw:m-0 tw:text-muted-foreground">No calls to check. Samples start once calls come in.</p> : (
              <>
                <div className="tw:flex tw:items-center tw:justify-between"><span>Example Glow Salon, Dec 20</span><StatusBadge tone="warning">To check</StatusBadge></div>
                <div className="tw:flex tw:gap-2"><Button size="sm" className={TAP}>Good</Button><Button size="sm" variant="outline" className={TAP}>Needs work</Button><Button size="sm" variant="ghost" className={TAP}>Open transcript</Button></div>
              </>
            )}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Emergencies</H2><CardDescription>Calls where a caller said it was an emergency, to check the AI handled them right.</CardDescription></CardHeader>
          <CardContent className="tw:text-sm">{!filled ? <p className="tw:m-0 tw:text-muted-foreground">None in the last 30 days.</p> : (
            <div className="tw:flex tw:items-center tw:justify-between"><span>Example Cool Air, Dec 20: no heat</span><StatusBadge tone="success">Sent to on call</StatusBadge></div>)}</CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Knowledge gaps</H2><CardDescription>Questions callers asked that the AI couldn't answer, so the business can add the answer.</CardDescription></CardHeader>
          <CardContent className="tw:text-sm">{!filled ? <p className="tw:m-0 tw:text-muted-foreground">None yet.</p> : (
            <ul className="tw:m-0 tw:flex tw:flex-col tw:gap-1 tw:pl-5"><li>Do you take walk ins on Sunday? (3 callers)</li><li>Do you service tankless water heaters? (2 callers)</li></ul>)}</CardContent>
        </Card>
      </div>
      <Card>
        <CardHeader><H2>Try the receptionist</H2><CardDescription>Ask a business's receptionist a question as a caller would, in text. Nothing is said to anyone.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-3">
          <div className="tw:grid tw:gap-2 tw:sm:max-w-sm"><Label htmlFor="q-biz">Business</Label><NativeSelect id="q-biz"><NativeSelectOption>Example Pipe Pros</NativeSelectOption></NativeSelect></div>
          <div className="tw:grid tw:gap-2"><Label htmlFor="q-ask">Question</Label><Textarea id="q-ask" placeholder="Can someone come out today for a leak?" /></div>
          <div><Button className={TAP}>Ask</Button></div>
        </CardContent>
      </Card>
    </Frame>
  );
}

// ---------------------------------------------------------------- Switches
// production, 20 Dec 2026: on, off, or never set (so off)
const SW = {
  "Calls and AI": [["Outbound AI calls", "off"], ["Call summaries", "off"], ["Knowledge drafting", "off"], ["Voice samples", "on"], ["Voice assistant clean up", "off"], ["Call record checks", "off"]],
  Phone: [["Number buying", "never"], ["Setup test calls", "off"], ["Provider checks", "never"]],
  "Texts and email": [["Texts", "off"], ["Emails", "off"], ["Review requests", "off"], ["Review reply drafts", "off"], ["Spam alerts", "off"], ["Spam AI review", "off"]],
  Other: [["Invitation emails", "off"], ["Background workers", "never"], ["Calendar sync", "off"], ["Website reading", "off"], ["Locations pilot", "never"], ["Stop for failed payments", "off"]],
};
export function KitAiSwitches() {
  return (
    <Frame tab="switches">
      <Alert><Icon name="shield" size="sm" /><AlertTitle>Turning something on needs two Zella Voice owners</AlertTitle>
        <AlertDescription>One owner asks and the other approves. Any Zella Voice owner can turn something off at once, with a reason; other admins ask an owner to stop it.</AlertDescription></Alert>
      <div className="tw:grid tw:gap-3 tw:lg:grid-cols-2">
        {Object.entries(SW).map(([g, rows]) => (
          <Card key={g} className="tw:py-0">
            <CardHeader className="tw:pt-4"><H2>{g}</H2></CardHeader>
            <CardContent className="tw:px-0">
              <Table><TableBody>{rows.map(([n, s]) => (
                <TableRow key={n}>
                  <TableCell className="tw:whitespace-normal"><div className="tw:font-medium">{n}</div><div className="tw:text-xs tw:text-muted-foreground">{s === "never" ? "Never set, so it is off" : s === "on" ? "On since Dec 9" : "Off"}</div></TableCell>
                  <TableCell><StatusBadge tone={s === "on" ? "success" : "neutral"}>{s === "on" ? "On" : "Off"}</StatusBadge></TableCell>
                  <TableCell className="tw:text-right">{s === "on" ? <Button variant="outline" size="sm" className={TAP}>Turn off</Button> : <Button variant="ghost" size="sm" className={TAP}>Ask to turn on</Button>}</TableCell>
                </TableRow>))}</TableBody></Table>
            </CardContent>
          </Card>
        ))}
      </div>
    </Frame>
  );
}
