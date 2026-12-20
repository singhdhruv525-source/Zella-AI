// Development only: mock-ups of Security and abuse and Audit logs in the owner's shadcn UI Kit, for the owner to approve
// before they are built (owner decisions, 20 Dec 2026):
//   Security and abuse: four tabs (Overview, Incidents, Protection by business, Rules). Rules holds the platform
//   defaults, the global block rules and the spam automation (the Spam Response workflow and AI second opinion).
//   An incident opens in a side panel. Senders are partly hidden; no message text, transcript or note is shown.
//   Audit logs: the list with its filters and CSV export; an entry opens in a side panel (who, when, what changed,
//   the raw record one click away), full screen on a phone. Times in the viewer's zone, labelled (AA23).
//   An empty value shows a small en dash alone (owner, 20 Dec 2026); a value that failed to load says so in words.
// Production on 20 Dec 2026 (read only): 0 spam incidents, 0 business spam settings (every business on the defaults),
// 0 global block rules, the Spam Response workflow and AI second opinion both off, AI reviews 200 per business per
// month, the defaults below; 302 audit entries, 120 in the last 30 days, the actions and times listed below. Incident
// rows, sender endings and business names are examples, marked on screen; nothing here is a real customer's data.
// Routes (MockupsPage): sec-overview, sec-incidents, sec-incident, sec-coverage, sec-rules, sec-readonly,
// sec-notsetup, audit-list, audit-entry, audit-empty, audit-error.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const ZONE = "Eastern Time";
const EMPTY = "\u2013";   // an empty value, alone in its cell (owner, 20 Dec 2026)
const Empty = () => <span className="tw:text-muted-foreground" aria-label="None">{EMPTY}</span>;

/* ---------------- shared parts ---------------- */

function Heading({ title, text, actions }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
      <div className="tw:min-w-0">
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">{title}</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">{text}</p>
      </div>
      {actions && <div className="tw:flex tw:flex-wrap tw:gap-2">{actions}</div>}
    </div>
  );
}

// One row of tabs across the top; each tab is its own address (the real page keeps /security-abuse/<tab>).
function TabRow({ tabs, current }) {
  return (
    <nav aria-label="Security and abuse sections" className="tw:-mb-px tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
      {tabs.map(([key, label]) => (
        <a key={key} href={`/dev/mockups/sec-${key}`} aria-current={current === key ? "page" : undefined}
          className={`tw:inline-flex ${TAP} tw:shrink-0 tw:items-center tw:gap-2 tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline ${current === key ? "tw:border-[var(--zella-live)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground tw:hover:text-foreground"}`}>
          {label}
        </a>
      ))}
    </nav>
  );
}

function Stat({ label, value, icon, tone = "neutral" }) {
  const tint = { warning: "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]", danger: "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]",
    success: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]", neutral: "tw:bg-[var(--zella-subtle)] tw:text-foreground" }[tone];
  return (
    <Card className="tw:gap-2 tw:py-4">
      <CardContent className="tw:flex tw:items-center tw:gap-3 tw:px-4">
        <span aria-hidden="true" className={`tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-control)] ${tint}`}><Icon name={icon} size="sm" /></span>
        <div className="tw:min-w-0">
          <div className="tw:text-2xl tw:font-semibold tw:leading-tight">{value}</div>
          <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
        </div>
      </CardContent>
    </Card>
  );
}

function Field({ label, hint, children, id }) {
  return (
    <div className="tw:grid tw:gap-1.5">
      <Label htmlFor={id}>{label}</Label>
      {children}
      {hint && <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">{hint}</p>}
    </div>
  );
}

function Select({ id, value, options, disabled }) {
  return (
    <NativeSelect id={id} defaultValue={value} disabled={disabled} className={TAP}>
      {options.map((o) => <NativeSelectOption key={o} value={o}>{o}</NativeSelectOption>)}
    </NativeSelect>
  );
}

function ExampleNote({ children }) {
  return (
    <Alert className="tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)]">
      <Icon name="info" size="sm" />
      <AlertTitle>Example rows</AlertTitle>
      <AlertDescription>{children}</AlertDescription>
    </Alert>
  );
}

function Facts({ rows }) {
  return (
    <dl className="tw:m-0 tw:divide-y tw:divide-border">
      {rows.map(([k, v]) => (
        <div key={k} className="tw:grid tw:grid-cols-[9rem_minmax(0,1fr)] tw:gap-3 tw:py-2.5 tw:text-sm">
          <dt className="tw:text-muted-foreground">{k}</dt>
          <dd className="tw:m-0 tw:min-w-0 tw:break-words">{v ?? <Empty />}</dd>
        </div>
      ))}
    </dl>
  );
}

/* ---------------- Security and abuse ---------------- */

const SEC_TABS = [["overview", "Overview"], ["incidents", "Incidents"], ["coverage", "Protection by business"], ["rules", "Rules"]];

const CHANNELS = ["Calls", "Texts", "Email", "Bookings", "Web"];
const STATUS = { New: "warning", "Under review": "warning", Escalated: "danger", "Confirmed spam": "danger", "Not spam": "success", Resolved: "neutral" };
const RISK = { High: "danger", Medium: "warning", Low: "neutral" };

// Example incidents (production has none yet). Senders show only their last characters, as the server sends them.
const INCIDENTS = [
  { biz: "Example Salon", channel: "Texts", sender: "Number ending 4821", risk: "High", score: 86, action: "Held for review", status: "New", seen: "Dec 20, 2026, 9:12 AM", contacts: 14, first: "Dec 20, 2026, 8:40 AM",
    why: ["Flooding: 14 texts in one hour (limit 10)", "Suspicious link"] },
  { biz: "Example Pipe Pros", channel: "Calls", sender: "Number ending 0377", risk: "Medium", score: 52, action: "Screened", status: "Under review", seen: "Dec 19, 2026, 4:55 PM", contacts: 6, first: "Dec 19, 2026, 4:01 PM",
    why: ["Repeated contact: 6 calls in 60 minutes (limit 5)", "No caller ID on 2 of them"] },
  { biz: "Example Salon", channel: "Email", sender: "Sender at mail.example.net", risk: "High", score: 78, action: "Blocked", status: "Confirmed spam", seen: "Dec 18, 2026, 11:20 AM", contacts: 3, first: "Dec 18, 2026, 11:02 AM",
    why: ["On a block list", "Spam wording"] },
  { biz: "Example Bistro", channel: "Bookings", sender: "Contact ending 19", risk: "Low", score: 31, action: "Flagged", status: "Not spam", seen: "Dec 17, 2026, 7:45 PM", contacts: 4, first: "Dec 17, 2026, 6:30 PM",
    why: ["Too many bookings: 4 in a day (limit 3)"] },
];

function SecurityFrame({ tab, children, banner }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Heading title="Security and abuse" text="Spam and abuse across every business. Senders are partly hidden; message text, transcripts and notes never show here. Each business reviews its own incidents in its app."
        actions={<>
          <NativeSelect aria-label="Period" defaultValue="Last 30 days" className={TAP}>
            {["Last 7 days", "Last 30 days", "Last 90 days"].map((p) => <NativeSelectOption key={p} value={p}>{p}</NativeSelectOption>)}
          </NativeSelect>
          <Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button>
        </>} />
      <TabRow tabs={SEC_TABS} current={tab} />
      {banner}
      {children}
    </div>
  );
}

export function KitSecOverview() {
  return (
    <SecurityFrame tab="overview">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Last 30 days. On production today there are no incidents yet, so every count is 0.</p>
      <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2 tw:lg:grid-cols-3">
        <Stat label="Incidents" value="0" icon="gpp_maybe" tone="warning" />
        <Stat label="Waiting for review" value="0" icon="pending_actions" tone="warning" />
        <Stat label="High risk" value="0" icon="report" tone="danger" />
        <Stat label="Blocked or screened" value="0" icon="block" tone="danger" />
        <Stat label="Confirmed spam" value="0" icon="verified" tone="success" />
        <Stat label="Marked not spam" value="0" icon="undo" />
      </div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><CardTitle>Detection accuracy</CardTitle><CardDescription>How often businesses agreed with what was flagged. Many "not spam" answers mean the defaults are too strict.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:items-baseline tw:gap-3">
            <span className="tw:text-3xl tw:font-semibold"><Empty /></span>
            <span className="tw:text-sm tw:text-muted-foreground">No incidents reviewed in this period.</span>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>By channel</CardTitle></CardHeader>
          <CardContent>
            <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">
              {CHANNELS.map((c) => <li key={c} className="tw:flex tw:justify-between tw:py-2 tw:text-sm"><span>{c}</span><strong>0</strong></li>)}
            </ul>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Most affected businesses</CardTitle></CardHeader>
          <CardContent><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No incidents in this period.</p></CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Open abuse alerts</CardTitle><CardDescription>Floods and call volume. These also appear in Operations, Health.</CardDescription></CardHeader>
          <CardContent><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No open flood or call volume alerts.</p></CardContent>
        </Card>
      </div>
    </SecurityFrame>
  );
}

function IncidentTable({ onOpen }) {
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4">
        <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:md:grid-cols-4">
          <Field label="Channel" id="f-ch"><Select id="f-ch" value="All channels" options={["All channels", ...CHANNELS]} /></Field>
          <Field label="Status" id="f-st"><Select id="f-st" value="All statuses" options={["All statuses", ...Object.keys(STATUS)]} /></Field>
          <Field label="Risk" id="f-ri"><Select id="f-ri" value="Any risk" options={["Any risk", "High", "Medium", "Low"]} /></Field>
          <Field label="Business" id="f-bz"><Select id="f-bz" value="All businesses" options={["All businesses", "Example Salon", "Example Pipe Pros", "Example Bistro"]} /></Field>
        </div>
      </CardHeader>
      <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:border-t tw:p-0 tw:md:hidden">
        {INCIDENTS.map((r, i) => (
          <li key={i}>
            <button type="button" onClick={() => onOpen(r)} className={`${TAP} tw:flex tw:w-full tw:flex-col tw:items-start tw:gap-1 tw:bg-transparent tw:px-4 tw:py-3 tw:text-left`}>
              <span className="tw:font-medium">{r.channel} from {r.sender}</span>
              <span className="tw:text-sm tw:text-muted-foreground">{r.biz}, {r.seen}</span>
              <span className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone={RISK[r.risk]}>{r.risk}, {r.score}</StatusBadge><StatusBadge tone={STATUS[r.status]}>{r.status}</StatusBadge></span>
            </button>
          </li>
        ))}
      </ul>
      <div className="tw:hidden tw:md:block">
        <Table>
          <TableHeader>
            <TableRow>{["Business", "Channel", "Sender", "Risk", "What happened", "Status", "Last seen"].map((h) => <TableHead key={h}>{h}</TableHead>)}</TableRow>
          </TableHeader>
          <TableBody>
            {INCIDENTS.map((r, i) => (
              <TableRow key={i} className="tw:cursor-pointer" onClick={() => onOpen(r)}>
                <TableCell className="tw:font-medium">{r.biz}</TableCell>
                <TableCell>{r.channel}</TableCell>
                <TableCell><Button variant="link" className={`${TAP} tw:h-auto tw:px-0`} onClick={(e) => { e.stopPropagation(); onOpen(r); }}>{r.sender}</Button></TableCell>
                <TableCell><StatusBadge tone={RISK[r.risk]}>{r.risk}, {r.score}</StatusBadge></TableCell>
                <TableCell>{r.action}</TableCell>
                <TableCell><StatusBadge tone={STATUS[r.status]}>{r.status}</StatusBadge></TableCell>
                <TableCell className="tw:whitespace-nowrap tw:text-muted-foreground">{r.seen}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </div>
      <CardFooter className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:py-3">
        <span className="tw:text-sm tw:text-muted-foreground">4 of 4 incidents, newest first. Times in {ZONE}.</span>
        <div className="tw:flex tw:gap-2"><Button variant="outline" className={TAP} disabled>Previous</Button><Button variant="outline" className={TAP} disabled>Next</Button></div>
      </CardFooter>
    </Card>
  );
}

function IncidentPanel({ r, onClose }) {
  return (
    <Sheet open onOpenChange={(o) => !o && onClose()}>
      <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-lg">
        <SheetHeader className="tw:pr-14">
          <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone={RISK[r.risk]}>{r.risk} risk, score {r.score}</StatusBadge><StatusBadge tone={STATUS[r.status]}>{r.status}</StatusBadge></div>
          <SheetTitle className="tw:text-lg">{r.channel} from {r.sender}</SheetTitle>
          <SheetDescription>{r.biz}. Only the end of the sender shows; message text stays with the business.</SheetDescription>
        </SheetHeader>
        <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">
          <section>
            <h3 className="tw:m-0 tw:mb-1 tw:text-sm tw:font-semibold">Summary</h3>
            <Facts rows={[["Business", r.biz], ["Channel", r.channel], ["What happened", r.action], ["Contacts", `${r.contacts} in this incident`], ["First seen", r.first], ["Last seen", `${r.seen}, ${ZONE}`], ["Reviewed by", null]]} />
          </section>
          <section>
            <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">Why it was flagged</h3>
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
              {r.why.map((w) => <li key={w} className="tw:flex tw:gap-2 tw:text-sm"><Icon name="flag" size="sm" className="tw:mt-0.5 tw:text-[var(--zella-warning)]" />{w}</li>)}
            </ul>
          </section>
          <section>
            <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">History</h3>
            <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:border-l tw:border-border tw:p-0 tw:pl-4">
              <li className="tw:text-sm"><strong className="tw:font-medium">Detected, held for review</strong><div className="tw:text-muted-foreground">{r.first}</div></li>
              <li className="tw:text-sm"><strong className="tw:font-medium">Business owner notified</strong><div className="tw:text-muted-foreground">{r.first}</div></li>
              <li className="tw:text-sm"><strong className="tw:font-medium">{r.contacts} contacts counted</strong><div className="tw:text-muted-foreground">{r.seen}</div></li>
            </ol>
          </section>
          <Alert>
            <Icon name="storefront" size="sm" />
            <AlertTitle>Reviewed by the business</AlertTitle>
            <AlertDescription>The business marks it spam or not spam in its own app. To stop this sender everywhere, add a global block rule on the Rules tab.</AlertDescription>
          </Alert>
        </div>
        <SheetFooter className="tw:flex-row tw:flex-wrap tw:justify-end">
          <Button variant="outline" className={TAP} onClick={onClose}>Close</Button>
          <Button variant="outline" className={TAP}><Icon name="storefront" size="sm" /> Open business</Button>
          <Button className={TAP}><Icon name="block" size="sm" /> Block everywhere</Button>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  );
}

export function KitSecIncidents({ panel = false }) {
  const [open, setOpen] = useState(panel ? INCIDENTS[0] : null);
  return (
    <SecurityFrame tab="incidents" banner={<ExampleNote>Production has no incidents yet. These four rows show how incidents look; business names and sender endings are made up.</ExampleNote>}>
      <IncidentTable onOpen={setOpen} />
      {open && <IncidentPanel r={open} onClose={() => setOpen(null)} />}
    </SecurityFrame>
  );
}
export const KitSecIncident = () => <KitSecIncidents panel />;

export function KitSecCoverage() {
  const rows = [["Example Salon", "Setting up"], ["Example Pipe Pros", "Setting up"], ["Example Bistro", "Setting up"], ["Example Smile Dental", "Setting up"], ["Example Fitness Club", "Suspended"]];
  return (
    <SecurityFrame tab="coverage">
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:py-4">
          <CardTitle>Protection by business</CardTitle>
          <CardDescription>5 businesses, all on by default. "On by default" means the business hasn't changed its spam settings and uses the platform defaults.</CardDescription>
          <CardAction><Field label="Show" id="cov"><Select id="cov" value="All businesses (5)" options={["All businesses (5)", "Protection on (5)", "Protection off (0)"]} /></Field></CardAction>
        </CardHeader>
        <Table>
          <TableHeader><TableRow>{["Business", "Protection", "Suspicious callers", "Last changed"].map((h) => <TableHead key={h}>{h}</TableHead>)}</TableRow></TableHeader>
          <TableBody>
            {rows.map(([n, s]) => (
              <TableRow key={n}>
                <TableCell><div className="tw:font-medium">{n}</div><div className="tw:text-xs tw:text-muted-foreground">{s}</div></TableCell>
                <TableCell><StatusBadge tone="success">On by default</StatusBadge></TableCell>
                <TableCell>Flagged for review</TableCell>
                <TableCell><Empty /></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
        <CardFooter className="tw:border-t tw:py-3 tw:text-sm tw:text-muted-foreground">Business names are examples; the five rows match production's five businesses.</CardFooter>
      </Card>
    </SecurityFrame>
  );
}

const POLICY = [
  ["Detection", "When a sender is flagged.", [["Calls from one number before flagging", "5", "calls"], ["Within", "60", "minutes"], ["Texts from one number per hour", "10", "texts"],
    ["Emails from one sender per hour", "10", "emails"], ["Online bookings per contact per day", "3", "bookings"]]],
  ["Risk scores", "How a score turns into a risk level, and how long an automatic restriction lasts.", [["Medium risk from", "40", "points"], ["High risk from", "70", "points"], ["Automatic restriction lasts", "24", "hours"]]],
  ["Alerts and keeping", "When Zella Voice admins are told, and how long incidents are kept.", [["Alert when a business gets this many calls in an hour", "60", "calls"],
    ["Alert when one sender reaches this many contacts in a day", "20", "contacts"], ["Most high risk emails to a business per hour", "3", "emails"], ["Keep incidents for", "365", "days"]]],
];

function PolicyCard({ title, text, rows, readOnly }) {
  return (
    <Card>
      <CardHeader><CardTitle>{title}</CardTitle><CardDescription>{text}</CardDescription></CardHeader>
      <CardContent className="tw:divide-y tw:divide-border">
        {rows.map(([label, v, unit], i) => {
          const id = `${title}-${i}`.replace(/\W+/g, "-");
          return (
            <div key={label} className="tw:grid tw:gap-2 tw:py-3 tw:first:pt-0 tw:sm:grid-cols-[minmax(0,1fr)_12rem] tw:sm:items-center">
              <Label htmlFor={id} className="tw:font-normal">{label}</Label>
              <div className="tw:flex tw:items-center tw:gap-2">
                <Input id={id} type="number" defaultValue={v} disabled={readOnly} className={`${TAP} tw:w-24`} />
                <span className="tw:text-sm tw:text-muted-foreground">{unit}</span>
              </div>
            </div>
          );
        })}
      </CardContent>
      {!readOnly && (
        <CardFooter className="tw:flex-wrap tw:gap-2 tw:border-t">
          <p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:text-xs tw:text-muted-foreground">New businesses start with these. A business can set its own. Each save is in the audit log.</p>
          <Button variant="ghost" className={TAP} disabled>Reset</Button>
          <Button className={TAP} disabled>Save changes</Button>
        </CardFooter>
      )}
    </Card>
  );
}

function BlockRules({ readOnly }) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>Global block rules</CardTitle>
        <CardDescription>Blocks a phone number, email or domain for every business. A business can't override a platform rule, so use this sparingly. Each rule needs a reason and is written to the audit log.</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {!readOnly && (
          <form className="tw:grid tw:gap-3 tw:md:grid-cols-[minmax(0,1.4fr)_minmax(0,0.8fr)_minmax(0,0.8fr)]" onSubmit={(e) => e.preventDefault()}>
            <Field label="Phone, email or domain" id="br-v"><Input id="br-v" placeholder="For example spam.example.com" className={TAP} /></Field>
            <Field label="Channel" id="br-c"><Select id="br-c" value="Every channel" options={["Every channel", "Calls", "Texts", "Email"]} /></Field>
            <Field label="How long" id="br-h"><Select id="br-h" value="Until removed" options={["Until removed", "24 hours", "7 days", "30 days"]} /></Field>
            <div className="tw:md:col-span-3"><Field label="Reason" hint="3 to 300 characters. Kept in the audit log." id="br-r"><Input id="br-r" className={TAP} /></Field></div>
            <div className="tw:flex tw:justify-end tw:md:col-span-3"><Button className={TAP} disabled><Icon name="block" size="sm" /> Add rule</Button></div>
          </form>
        )}
        <div className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-border tw:p-6 tw:text-center">
          <Icon name="shield" className="tw:text-muted-foreground" />
          <p className="tw:m-0 tw:mt-2 tw:font-medium">No global block rules</p>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Every business uses its own block list and the defaults above.</p>
        </div>
      </CardContent>
    </Card>
  );
}

function Automation({ readOnly }) {
  const [ask, setAsk] = useState(false);
  return (
    <Card>
      <CardHeader>
        <CardTitle>Spam automation</CardTitle>
        <CardDescription>Follow up only: alerts, repeat sender checks, an AI second opinion and weekly summaries, run by n8n, the automation workers. Blocking, screening and limits never wait for it.</CardDescription>
      </CardHeader>
      <CardContent className="tw:divide-y tw:divide-border">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0">
          <div className="tw:min-w-0">
            <div className="tw:font-medium">Spam Response workflow</div>
            <div className="tw:text-sm tw:text-muted-foreground">Turning it on needs a second Zella Voice owner's approval, asked for in AI and phone, Switches.</div>
          </div>
          <div className="tw:flex tw:items-center tw:gap-2"><StatusBadge>Off</StatusBadge>{!readOnly && <Button variant="outline" className={TAP}>Open Switches</Button>}</div>
        </div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:py-3">
          <div className="tw:min-w-0">
            <div className="tw:font-medium">AI second opinion</div>
            <div className="tw:text-sm tw:text-muted-foreground">An AI model looks again at a medium risk incident. Turning it on needs a reason.</div>
          </div>
          <label className={`tw:inline-flex ${TAP} tw:items-center tw:gap-2 tw:text-sm`}>
            <Switch aria-label="AI second opinion" checked={false} disabled={readOnly} onCheckedChange={() => setAsk(true)} />Off
          </label>
        </div>
        <div className="tw:grid tw:gap-2 tw:py-3 tw:sm:grid-cols-[minmax(0,1fr)_12rem] tw:sm:items-center">
          <Label htmlFor="ai-limit" className="tw:font-normal">AI reviews per business per month</Label>
          <div className="tw:flex tw:items-center tw:gap-2"><Input id="ai-limit" type="number" defaultValue="200" disabled={readOnly} className={`${TAP} tw:w-24`} /><span className="tw:text-sm tw:text-muted-foreground">reviews</span></div>
        </div>
        <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:pt-3 tw:sm:grid-cols-4">
          {[["Waiting", "0"], ["Sent to n8n", "0"], ["Sent by the database instead", "0"], ["AI reviewed", "0"]].map(([k, v]) => (
            <div key={k} className="tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3"><div className="tw:text-lg tw:font-semibold">{v}</div><div className="tw:text-xs tw:text-muted-foreground">{k}</div></div>
          ))}
        </div>
      </CardContent>
      {ask && (
        <Sheet open onOpenChange={(o) => !o && setAsk(false)}>
          <SheetContent side="right" className="tw:w-full tw:sm:max-w-md">
            <SheetHeader><SheetTitle>Switch on AI second opinion?</SheetTitle><SheetDescription>Medium risk incidents get a second look. Up to 200 reviews per business each month.</SheetDescription></SheetHeader>
            <div className="tw:px-4"><Field label="Reason" hint="Kept in the audit log." id="ai-r"><Textarea id="ai-r" rows={3} /></Field></div>
            <SheetFooter className="tw:flex-row tw:justify-end"><Button variant="outline" className={TAP} onClick={() => setAsk(false)}>Cancel</Button><Button className={TAP} disabled>Switch on</Button></SheetFooter>
          </SheetContent>
        </Sheet>
      )}
    </Card>
  );
}

export function KitSecRules({ readOnly = false }) {
  return (
    <SecurityFrame tab="rules" banner={readOnly && (
      <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
        <Icon name="visibility" size="sm" />
        <AlertTitle>View only</AlertTitle>
        <AlertDescription>Your admin role can see these rules but not change them. A Zella Voice owner, or an admin who manages security, can.</AlertDescription>
      </Alert>
    )}>
      <div className="tw:grid tw:gap-4">
        <h2 className="tw:m-0 tw:text-lg tw:font-semibold">Platform defaults</h2>
        {POLICY.map(([t, d, rows]) => <PolicyCard key={t} title={t} text={d} rows={rows} readOnly={readOnly} />)}
        <h2 className="tw:m-0 tw:mt-2 tw:text-lg tw:font-semibold">Block rules</h2>
        <BlockRules readOnly={readOnly} />
        <h2 className="tw:m-0 tw:mt-2 tw:text-lg tw:font-semibold">Automation</h2>
        <Automation readOnly={readOnly} />
      </div>
    </SecurityFrame>
  );
}
export const KitSecReadOnly = () => <KitSecRules readOnly />;

export function KitSecNotSetUp() {
  return (
    <SecurityFrame tab="overview">
      <Card>
        <CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
          <span className="tw:grid tw:size-12 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]"><Icon name="shield" /></span>
          <h2 className="tw:m-0 tw:text-lg tw:font-semibold">Spam protection isn't set up on this server yet</h2>
          <p className="tw:m-0 tw:max-w-prose tw:text-sm tw:text-muted-foreground">The spam protection update hasn't been applied to the database, so there's nothing to show. A Zella Voice owner applies it through a deploy; nothing here needs doing until then.</p>
          <Button variant="outline" className={`${TAP} tw:mt-2`}><Icon name="refresh" size="sm" /> Check again</Button>
        </CardContent>
      </Card>
    </SecurityFrame>
  );
}

/* ---------------- Audit logs ---------------- */

// Production's latest entries (20 Dec 2026), shown in the viewer's zone. People's emails partly hidden, business names
// replaced by examples. "Zella Voice system" is a change made by the database or a deploy, not a person.
const SYSTEM = "Zella Voice system";
const ENTRIES = [
  { when: "Today, 3:43 AM", full: "Dec 20, 2026 at 3:43 AM", action: "Added a platform setting (system record)", who: SYSTEM, biz: null, record: "Platform setting" },
  { when: "Today, 3:26 AM", full: "Dec 20, 2026 at 3:26 AM", action: "Changed a platform setting (system record)", who: SYSTEM, biz: null, record: "Platform setting" },
  { when: "Dec 15, 10:04 AM", full: "Dec 15, 2026 at 10:04 AM", action: "Changed an industry's launch state or regulated flag", who: SYSTEM, biz: null, record: "Industry: Plumbing", change: true },
  { when: "Dec 15, 10:04 AM", full: "Dec 15, 2026 at 10:04 AM", action: "Changed an industry's launch state or regulated flag", who: SYSTEM, biz: null, record: "Industry: HVAC", change: true },
  { when: "Dec 14, 5:23 AM", full: "Dec 14, 2026 at 5:23 AM", action: "Changed a platform setting (system record)", who: SYSTEM, biz: null, record: "Platform setting" },
  { when: "Dec 13, 6:04 AM", full: "Dec 13, 2026 at 6:04 AM", action: "Recorded a scheduled job's intended state", who: SYSTEM, biz: null, record: "Scheduled job" },
  { when: "Dec 12, 2:20 PM", full: "Dec 12, 2026 at 2:20 PM", action: "Opened business (support access)", who: "a•••@gmail.com", biz: "Example Salon", record: "Business" },
  { when: "Dec 12, 1:49 PM", full: "Dec 12, 2026 at 1:49 PM", action: "Changed live payments switch", who: SYSTEM, biz: null, record: "Platform setting" },
  { when: "Dec 9, 8:04 AM", full: "Dec 9, 2026 at 8:04 AM", action: "Published a price list version", who: SYSTEM, biz: null, record: "Price list" },
  { when: "Dec 9, 7:55 AM", full: "Dec 9, 2026 at 7:55 AM", action: "Updated an industry's default greeting to say Zella Voice", who: SYSTEM, biz: null, record: "Industry: Restaurant" },
  { when: "Nov 28, 10:12 AM", full: "Nov 28, 2026 at 10:12 AM", action: "Suspended business", who: "a•••@gmail.com", biz: "Example Pipe Pros", record: "Business" },
  { when: "Nov 24, 10:50 AM", full: "Nov 24, 2026 at 10:50 AM", action: "Admin added an authenticator app", who: "a•••@gmail.com", biz: null, record: "Authenticator" },
];

function AuditFrame({ children, canExport = true, filtersSet = 0 }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Heading title="Audit logs" text="Every admin and system change: who did it, what changed and when. Nobody can edit or remove an entry."
        actions={<>
          {canExport && <Button variant="outline" className={TAP}><Icon name="download" size="sm" /> Export CSV</Button>}
          <Button variant="outline" className={TAP}><Icon name="refresh" size="sm" /> Refresh</Button>
        </>} />
      <Card className="tw:gap-3 tw:py-4">
        <CardContent className="tw:grid tw:gap-3 tw:px-4 tw:sm:grid-cols-2 tw:lg:grid-cols-6">
          <Field label="Business" id="a-b"><Select id="a-b" value={filtersSet ? "Example Salon" : "All businesses"} options={["All businesses", "Example Salon", "Example Pipe Pros", "Platform changes only"]} /></Field>
          <Field label="Action" id="a-a"><Select id="a-a" value={filtersSet ? "Suspended business" : "All actions"} options={["All actions", "Opened business (support access)", "Suspended business", "Changed live payments switch", "Published a price list version"]} /></Field>
          <Field label="Person" id="a-p"><Select id="a-p" value="Everyone" options={["Everyone", SYSTEM, "a•••@gmail.com"]} /></Field>
          <Field label="Record" id="a-r"><Select id="a-r" value="Any record" options={["Any record", "Business", "Industry", "Platform setting", "Price list", "Authenticator"]} /></Field>
          <Field label={`From (${ZONE})`} id="a-f"><Input id="a-f" type="date" defaultValue={filtersSet ? "2026-12-01" : ""} className={TAP} /></Field>
          <Field label={`To (${ZONE})`} id="a-t"><Input id="a-t" type="date" className={TAP} /></Field>
        </CardContent>
        {filtersSet > 0 && <CardFooter className="tw:px-4"><Button variant="link" className={`${TAP} tw:px-0`}>Clear filters ({filtersSet})</Button></CardFooter>}
      </Card>
      {children}
    </div>
  );
}

function EntryList({ onOpen }) {
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4">
        <CardTitle>302 entries</CardTitle>
        <CardDescription>Newest first, 120 in the last 30 days. Times in {ZONE}. Export downloads up to 10,000 entries for these filters, and the export is itself recorded.</CardDescription>
      </CardHeader>
      {/* Phone: one stacked row per entry; desktop: the table */}
      <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:border-t tw:p-0 tw:md:hidden">
        {ENTRIES.map((e, i) => (
          <li key={i}>
            <button type="button" onClick={() => onOpen(e)} className={`${TAP} tw:flex tw:w-full tw:flex-col tw:items-start tw:gap-0.5 tw:bg-transparent tw:px-4 tw:py-3 tw:text-left`}>
              <span className="tw:font-medium">{e.action}</span>
              <span className="tw:text-sm tw:text-muted-foreground">{e.who}, {e.when}</span>
              <span className="tw:text-sm tw:text-muted-foreground">{e.biz ? `${e.record}, ${e.biz}` : e.record}</span>
            </button>
          </li>
        ))}
      </ul>
      <div className="tw:hidden tw:md:block">
        <Table>
          <TableHeader><TableRow>{["When", "Action", "Who", "Business", "Record", ""].map((h, i) => <TableHead key={i}>{h}</TableHead>)}</TableRow></TableHeader>
          <TableBody>
            {ENTRIES.map((e, i) => (
              <TableRow key={i} className="tw:cursor-pointer" onClick={() => onOpen(e)}>
                <TableCell className="tw:whitespace-nowrap tw:text-muted-foreground" title={e.full}>{e.when}</TableCell>
                <TableCell className="tw:max-w-[22rem] tw:whitespace-normal tw:font-medium">{e.action}</TableCell>
                <TableCell>{e.who}</TableCell>
                <TableCell>{e.biz ?? <Empty />}</TableCell>
                <TableCell>{e.record}</TableCell>
                <TableCell className="tw:text-right"><Button variant="ghost" className={TAP} onClick={(ev) => { ev.stopPropagation(); onOpen(e); }}>Open</Button></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </div>
      <CardFooter className="tw:justify-center tw:border-t tw:py-3"><Button variant="outline" className={TAP}>Show older entries</Button></CardFooter>
    </Card>
  );
}

function EntryPanel({ e, onClose }) {
  const [raw, setRaw] = useState(false);
  return (
    <Sheet open onOpenChange={(o) => !o && onClose()}>
      <SheetContent side="right" className="tw:w-full tw:overflow-y-auto tw:sm:max-w-lg">
        <SheetHeader className="tw:pr-14">
          <SheetDescription>{e.full}, {ZONE}</SheetDescription>
          <SheetTitle className="tw:text-lg">{e.action}</SheetTitle>
        </SheetHeader>
        <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">
          <section>
            <h3 className="tw:m-0 tw:mb-1 tw:text-sm tw:font-semibold">Who and where</h3>
            <Facts rows={[["Who", e.who === SYSTEM ? <>{SYSTEM}<div className="tw:text-xs tw:text-muted-foreground">A change made by the database or a deploy, not by a person.</div></> : e.who],
              ["When", `${e.full}, ${ZONE}`], ["Business", e.biz], ["Record", e.record]]} />
          </section>
          <section>
            <h3 className="tw:m-0 tw:mb-2 tw:text-sm tw:font-semibold">What changed</h3>
            {e.change ? (
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">
                <li className="tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3">
                  <div className="tw:text-muted-foreground">Launch state</div>
                  <div className="tw:mt-1 tw:flex tw:flex-wrap tw:items-center tw:gap-2"><StatusBadge>Not launched</StatusBadge><Icon name="arrow_forward" size="sm" /><StatusBadge tone="success">Launched</StatusBadge></div>
                </li>
                <li className="tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3">
                  <div className="tw:text-muted-foreground">Reason</div>
                  <div className="tw:mt-1">Owner decision L7: every industry except the regulated ones is launched with the launch gate</div>
                </li>
              </ul>
            ) : (
              <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">This entry names what changed but doesn't keep the values before and after.</p>
            )}
          </section>
          <section>
            <Button variant="outline" className={TAP} aria-expanded={raw} onClick={() => setRaw((r) => !r)}>
              <Icon name={raw ? "expand_less" : "data_object"} size="sm" /> {raw ? "Hide the raw record" : "Show the raw record"}
            </Button>
            {raw && (
              <pre className="tw:mt-3 tw:max-h-72 tw:overflow-auto tw:whitespace-pre-wrap tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-xs">
{`before: launch state "not launched"
after:  launch state "launched"
        reason "Owner decision L7: every industry except the regulated ones is launched with the launch gate"`}
              </pre>
            )}
            <p className="tw:m-0 tw:mt-2 tw:text-xs tw:text-muted-foreground">The raw record is exactly what was stored, for checking.</p>
          </section>
        </div>
        <SheetFooter className="tw:flex-row tw:flex-wrap tw:justify-end">
          {e.biz && <Button variant="outline" className={TAP}><Icon name="storefront" size="sm" /> Open business</Button>}
          <Button variant="outline" className={TAP}><Icon name="filter_list" size="sm" /> Entries for this record</Button>
          <Button className={TAP} onClick={onClose}>Close</Button>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  );
}

export function KitAuditList({ panel = false }) {
  const [open, setOpen] = useState(panel ? ENTRIES[2] : null);
  return (
    <AuditFrame>
      <EntryList onOpen={setOpen} />
      {open && <EntryPanel e={open} onClose={() => setOpen(null)} />}
    </AuditFrame>
  );
}
export const KitAuditEntry = () => <KitAuditList panel />;

export function KitAuditEmpty() {
  return (
    <AuditFrame filtersSet={3}>
      <Card>
        <CardContent className="tw:flex tw:flex-col tw:items-center tw:gap-2 tw:py-10 tw:text-center">
          <Icon name="manage_search" className="tw:text-muted-foreground" />
          <h2 className="tw:m-0 tw:text-lg tw:font-semibold">No entries match these filters</h2>
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Nothing was suspended at Example Salon since Dec 1, 2026. Try a wider date range or clear the filters.</p>
          <Button variant="outline" className={`${TAP} tw:mt-2`}>Clear filters</Button>
        </CardContent>
      </Card>
    </AuditFrame>
  );
}

export function KitAuditError() {
  return (
    <AuditFrame canExport={false}>
      <Alert variant="destructive">
        <Icon name="error" size="sm" />
        <AlertTitle>The audit log couldn't be read</AlertTitle>
        <AlertDescription>
          <p className="tw:m-0">The entries below are from before the last refresh failed. Nothing was changed.</p>
          <Button variant="outline" className={`${TAP} tw:mt-2`}><Icon name="refresh" size="sm" /> Try again</Button>
        </AlertDescription>
      </Alert>
      <div className="tw:opacity-70"><EntryList onOpen={() => {}} /></div>
    </AuditFrame>
  );
}
