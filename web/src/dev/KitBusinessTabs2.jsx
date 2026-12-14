// Mock-ups only: the business page's set up sections in the kit's layouts, inside the approved business page.
// Static example data; every field is one the real tab already reads (business_detail and the tabs' own reads).
//   AI receptionist      read here, changed in setup (Edit opens the receptionist step)
//   Phone & integrations each connection's state; Connect or Manage opens the right setup step
//   People               members and invitations; emails arrive masked from the server
//   Configuration        terminology (changed in setup), modules and industry records (switched here, saved and audited)
//   Locations            each location's state, number, hours and staff; a location opens its own page
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { KitBusinessProfile } from "./KitBusinessProfile.jsx";

export const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
export const Facts = ({ rows }) => (
  <dl className="tw:m-0 tw:grid tw:grid-cols-[minmax(120px,auto)_1fr] tw:gap-x-6 tw:gap-y-3 tw:text-sm">
    {rows.map(([k, v]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>)}
  </dl>
);
const Tags = ({ items, tone = "neutral" }) => <div className="tw:flex tw:flex-wrap tw:gap-1.5">{items.map((t) => <StatusBadge key={t} tone={tone}>{t}</StatusBadge>)}</div>;

// The kit's Settings page: a section menu on the left, the sections on the right
export function SettingsLayout({ sections, children, note }) {
  return (
    <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[200px_minmax(0,1fr)]">
      <nav aria-label="Sections" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:lg:sticky tw:lg:top-4 tw:lg:flex-col tw:lg:self-start">
        {sections.map(([icon, s], i) => (
          <a key={s} href={`#${s}`} aria-current={i === 0 ? "true" : undefined}
            className={`tw:inline-flex tw:h-10 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm tw:whitespace-nowrap tw:no-underline ${i === 0 ? "tw:bg-[var(--zella-subtle)] tw:font-semibold tw:text-foreground" : "tw:text-muted-foreground"}`}>
            <Icon name={icon} size="sm" />{s}
          </a>
        ))}
        {note && <p className="tw:m-0 tw:mt-3 tw:hidden tw:px-3 tw:text-xs tw:text-muted-foreground tw:lg:block">{note}</p>}
      </nav>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">{children}</div>
    </div>
  );
}

function Receptionist() {
  const edit = <CardAction><Button variant="outline" size="sm"><Icon name="edit" size="sm" /> Edit in setup</Button></CardAction>;
  return (
    <SettingsLayout note="Changes are made in setup and reach the next call."
      sections={[["record_voice_over", "Identity and voice"], ["neurology", "AI model"], ["mic", "Recording"], ["schedule", "About and hours"], ["quiz", "FAQs"], ["policy", "Policies"], ["rule", "Rules"]]}>
      <Card id="Identity and voice">
        <CardHeader><H2>Identity and voice</H2><CardDescription>How the AI receptionist introduces itself.</CardDescription>{edit}</CardHeader>
        <CardContent><Facts rows={[["Status", <StatusBadge key="s" tone="success">Live</StatusBadge>], ["Name", "Riley"], ["Personality", "Friendly and calm"], ["Language", "English and Spanish"],
          ["Greeting", "Thanks for calling Example Pipe Pros, this is Riley. How can I help?"]]} /></CardContent>
      </Card>
      <ModelCard />
      <RecordingCard />
      <Card id="About and hours">
        <CardHeader><H2>About and hours</H2><CardDescription>What the receptionist may say about the business.</CardDescription>{edit}</CardHeader>
        <CardContent><Facts rows={[["Description", "Family plumbing company: repairs, water heaters and drain cleaning."], ["Service area", "Brooklyn and Queens"],
          ["Hours", "Monday to Friday 8 AM to 6 PM, Saturday 9 AM to 1 PM, Sunday closed"]]} /></CardContent>
      </Card>
      <Card id="FAQs">
        <CardHeader><H2>FAQs</H2><CardDescription>12 approved answers</CardDescription>{edit}</CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
          {["Do you charge for estimates?", "Do you handle emergencies at night?", "Which payment methods do you take?"].map((q) => (
            <div key={q} className="tw:flex tw:items-center tw:justify-between tw:py-3 tw:first:pt-0"><span>{q}</span><Icon name="expand_more" size="sm" /></div>
          ))}
        </CardContent>
      </Card>
      <Card id="Rules">
        <CardHeader><H2>Rules</H2><CardDescription>What it may do, when it hands over, and what it must never do.</CardDescription>{edit}</CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:gap-4 tw:text-sm">
          <div><div className="tw:mb-2 tw:font-medium">Can do</div><Tags tone="success" items={["Book appointments", "Take messages", "Answer FAQs"]} /></div>
          <div><div className="tw:mb-2 tw:font-medium">Hands over to a person when</div><Tags items={["Emergency", "Caller asks for a person", "Complaint"]} />
            <p className="tw:m-0 tw:mt-2 tw:text-muted-foreground">Transfers to the owner, weekdays 8 AM to 6 PM</p></div>
          <div><div className="tw:mb-2 tw:font-medium">Must never</div><Tags tone="danger" items={["Quote a price", "Promise a same day visit"]} /></div>
        </CardContent>
      </Card>
    </SettingsLayout>
  );
}

// Each business's own AI model (owner, 14 Dec 2026). Names come from the approved list in platform settings (AI-19);
// a model is offered only after it passed the business's industry test calls (AI-15, AI-16). Saving needs a reason,
// is audited and reaches the next call. Example labels only: no model names in code (REL-11).
const MODELS = [
  ["Platform default", "Used by every business that has no choice of its own", "Passed Dec 12, 2026", "success", true],
  ["Approved model 2", "Faster answers, shorter replies", "Passed Dec 12, 2026", "success", false],
  ["Approved model 3", "Most careful on complex questions, slower", "Passed Dec 10, 2026", "success", false],
  ["New model 4", "Added to the list Dec 13, 2026", "Test calls not run yet", "warning", false, true],
];
function ModelCard() {
  return (
    <Card id="AI model">
      <CardHeader><H2>AI model</H2><CardDescription>The model this business's receptionist thinks with. Only models that passed this industry's test calls can be chosen.</CardDescription>
        <CardAction><Button size="sm">Save model</Button></CardAction></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2">
        <div role="radiogroup" aria-label="AI model" className="tw:flex tw:flex-col tw:gap-2">
          {MODELS.map(([name, about, test, tone, chosen, blocked]) => (
            <label key={name} className={`tw:flex tw:min-h-11 tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:p-3 tw:text-sm ${chosen ? "tw:border-[var(--zella-live)] tw:bg-[var(--zella-subtle)]" : ""} ${blocked ? "tw:opacity-60" : ""}`}>
              <input type="radio" name="model" defaultChecked={chosen} disabled={blocked} className="tw:mt-1" />
              <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-0.5"><span className="tw:font-medium">{name}</span><span className="tw:text-muted-foreground">{about}</span></span>
              <StatusBadge tone={tone}>{test}</StatusBadge>
            </label>
          ))}
        </div>
        <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Saving asks for a reason, is recorded in Activity and reaches the next call. Calls in progress keep their model.</p>
      </CardContent>
    </Card>
  );
}

// Recording and transcripts follow the plan (owner, 14 Dec 2026, D-294): the server's zella_recording_status
function RecordingCard() {
  return (
    <Card id="Recording">
      <CardHeader><H2>Recording and transcripts</H2><CardDescription>Follows the plan. The caller hears "Please note that this call may be recorded and transcribed."</CardDescription></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        <Facts rows={[["Status", <StatusBadge key="s" tone="success">Recording</StatusBadge>], ["Plan", "Nova: included, kept 30 days"],
          ["Business choice", "On (the default for this industry)"], ["Legal approval", "Approved by the Zella Voice owner"]]} />
        <div className="tw:flex tw:items-center tw:justify-between tw:gap-4 tw:rounded-[var(--zella-radius-control)] tw:border tw:p-3 tw:text-sm">
          <span className="tw:flex tw:flex-col"><span className="tw:font-medium">Record calls for this business</span><span className="tw:text-muted-foreground">Switching off asks for a reason and stops from the next call.</span></span>
          <Switch defaultChecked aria-label="Record calls for this business" />
        </div>
      </CardContent>
    </Card>
  );
}

const CONNECTIONS = [
  ["call", "Phone number", "+1 555 555 0100, new Zella Voice number", "Connected", "success", "Manage"],
  ["settings_voice", "Voice connection", "Answering calls, last call 14 minutes ago", "Connected", "success", "Manage"],
  ["calendar_month", "Calendar", "Google Calendar, bookings go on the owner's calendar", "Connected", "success", "Manage"],
  ["web", "Website form", "New leads arrive from the contact form", "Connected", "success", "Manage"],
  ["storefront", "Google Business leads", "Not connected yet", "Not connected", "neutral", "Connect"],
  ["mail", "Email", "Replies come from the business's own address", "Needs attention", "warning", "Fix"],
];
function Phone() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-4">
        <Icon name="error" className="tw:text-[var(--zella-warning)]" />
        <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">1 connection needs attention</div>
          <div className="tw:text-sm tw:text-muted-foreground">Email: the sending address isn't verified yet.</div></div>
        <Button variant="outline" size="sm">Fix</Button>
      </Card>
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-2 tw:xl:grid-cols-3">
        {CONNECTIONS.map(([icon, name, what, status, tone, action]) => (
          <Card key={name} className="tw:gap-3 tw:px-6">
            <div className="tw:flex tw:items-start tw:justify-between tw:gap-2">
              <span className="tw:flex tw:size-10 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
              <StatusBadge tone={tone}>{status}</StatusBadge>
            </div>
            <div><div className="tw:font-medium">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{what}</div></div>
            <Button variant="outline" size="sm" className="tw:self-start">{action}</Button>
          </Card>
        ))}
      </div>
    </div>
  );
}

const MEMBERS = [["MR", "Maria Rossi", "m…@pipepros.example.com", "Owner", "Active", "success", "Today", "On"],
  ["JC", "James Chen", "j…@pipepros.example.com", "Admin", "Active", "success", "Yesterday", "On"],
  ["ST", "Sam Torres", "s…@pipepros.example.com", "Staff", "Active", "success", "Dec 9, 2026", "Off"]];
function People() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:py-4"><H2>Members</H2><CardDescription>3 people. Emails are partly hidden.</CardDescription>
          <CardAction><Button size="sm"><Icon name="person_add" size="sm" /> Invite</Button></CardAction></CardHeader>
        <Table>
          <TableHeader><TableRow><TableHead className="tw:ps-6">Name</TableHead><TableHead>Role</TableHead><TableHead className="tw:hidden tw:md:table-cell">Status</TableHead>
            <TableHead className="tw:hidden tw:lg:table-cell">Last sign in</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Two step sign in</TableHead><TableHead className="tw:w-14"><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
          <TableBody>
            {MEMBERS.map(([ini, name, email, role, status, tone, last, two]) => (
              <TableRow key={name}>
                <TableCell className="tw:py-3 tw:ps-6"><div className="tw:flex tw:items-center tw:gap-3">
                  <span className="tw:flex tw:size-9 tw:items-center tw:justify-center tw:rounded-full tw:border tw:text-xs tw:text-muted-foreground">{ini}</span>
                  <div><div className="tw:font-medium">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{email}</div></div></div></TableCell>
                <TableCell>{role}</TableCell>
                <TableCell className="tw:hidden tw:md:table-cell"><StatusBadge tone={tone}>{status}</StatusBadge></TableCell>
                <TableCell className="tw:hidden tw:lg:table-cell tw:text-muted-foreground">{last}</TableCell>
                <TableCell className="tw:hidden tw:lg:table-cell">{two === "On" ? <StatusBadge tone="success">On</StatusBadge> : <StatusBadge tone="warning">Off</StatusBadge>}</TableCell>
                <TableCell><Button variant="ghost" size="icon" aria-label={`Actions for ${name}`}><Icon name="more_horiz" size="sm" /></Button></TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </Card>
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:py-4"><H2>Invitations</H2><CardDescription>1 waiting</CardDescription></CardHeader>
        <Table>
          <TableBody>
            <TableRow>
              <TableCell className="tw:py-3 tw:ps-6"><div className="tw:font-medium">a…@pipepros.example.com</div><div className="tw:text-sm tw:text-muted-foreground">Staff, sent Dec 12, expires Dec 19</div></TableCell>
              <TableCell className="tw:hidden tw:sm:table-cell"><StatusBadge tone="warning">Waiting</StatusBadge></TableCell>
              <TableCell className="tw:pe-6 tw:text-end"><Button variant="outline" size="sm">Send again</Button></TableCell>
            </TableRow>
          </TableBody>
        </Table>
      </Card>
    </div>
  );
}

const MODULES = [["Appointments and bookings", true], ["Jobs and dispatch", true], ["Estimates", true], ["Invoices", false], ["Memberships", false]];
const RECORDS = [["Properties", "Addresses the team works at", true], ["Equipment", "Water heaters and boilers on site", true], ["Warranties", "Parts and labor warranties", false]];
export function Configuration() {
  return (
    <SettingsLayout sections={[["toggle_on", "Modules"], ["folder", "Industry records"], ["translate", "Terminology"]]}>
      <Card id="Modules">
        <CardHeader><H2>Modules</H2><CardDescription>3 of 5 switched on. Only modules plumbing offers are listed.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:divide-y">
          {MODULES.map(([m, on]) => (
            <label key={m} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0"><span>{m}</span><Switch defaultChecked={on} aria-label={m} /></label>
          ))}
          <div className="tw:flex tw:justify-end tw:pt-3"><Button size="sm" disabled>Save modules</Button></div>
        </CardContent>
      </Card>
      <Card id="Industry records">
        <CardHeader><H2>Industry records</H2><CardDescription>Switching one off hides it; its records are kept.</CardDescription></CardHeader>
        <CardContent className="tw:flex tw:flex-col tw:divide-y">
          {RECORDS.map(([r, what, on]) => (
            <label key={r} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0">
              <span><span className="tw:block">{r}</span><span className="tw:text-sm tw:text-muted-foreground">{what}</span></span><Switch defaultChecked={on} aria-label={r} /></label>
          ))}
        </CardContent>
      </Card>
      <Card id="Terminology">
        <CardHeader><H2>Terminology</H2><CardDescription>How this business's CRM names things.</CardDescription>
          <CardAction><Button variant="outline" size="sm"><Icon name="edit" size="sm" /> Edit in setup</Button></CardAction></CardHeader>
        <CardContent><Facts rows={[["Customers", "Customers"], ["Appointments", "Jobs"], ["Staff", "Technicians"]]} /></CardContent>
      </Card>
    </SettingsLayout>
  );
}

const LOCS = [["Main shop", "Brooklyn, NY", "Live", "success", "+1 555 555 0100", "Mon to Fri 8 AM to 6 PM", "4 staff"],
  ["Queens branch", "Queens, NY", "Setting up", "warning", "None yet", "Not set", "1 staff"]];
function Locations() {
  return (
    <Card className="tw:gap-0 tw:py-0">
      <CardHeader className="tw:py-4"><H2>Locations</H2><CardDescription>2 of 3 allowed on the plan.</CardDescription>
        <CardAction><Button size="sm"><Icon name="add" size="sm" /> Add location</Button></CardAction></CardHeader>
      <Table>
        <TableHeader><TableRow><TableHead className="tw:ps-6">Location</TableHead><TableHead>Status</TableHead><TableHead className="tw:hidden tw:md:table-cell">Number</TableHead>
          <TableHead className="tw:hidden tw:lg:table-cell">Hours</TableHead><TableHead className="tw:hidden tw:lg:table-cell">Staff</TableHead><TableHead className="tw:w-14"><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
        <TableBody>
          {LOCS.map(([name, place, status, tone, num, hours, staff]) => (
            <TableRow key={name} className="tw:cursor-pointer">
              <TableCell className="tw:py-3 tw:ps-6"><div className="tw:font-medium">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{place}</div></TableCell>
              <TableCell><StatusBadge tone={tone}>{status}</StatusBadge></TableCell>
              <TableCell className="tw:hidden tw:md:table-cell">{num}</TableCell>
              <TableCell className="tw:hidden tw:lg:table-cell tw:text-muted-foreground">{hours}</TableCell>
              <TableCell className="tw:hidden tw:lg:table-cell">{staff}</TableCell>
              <TableCell><Icon name="chevron_right" size="sm" /></TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
    </Card>
  );
}

export const KitBusinessReceptionist = () => <KitBusinessProfile live tab="AI receptionist" body={<Receptionist />} />;
export const KitBusinessPhone = () => <KitBusinessProfile live tab="Phone & integrations" body={<Phone />} />;
export const KitBusinessPeople = () => <KitBusinessProfile live tab="People" body={<People />} />;
export const KitBusinessConfiguration = () => <KitBusinessProfile live tab="Configuration" body={<Configuration />} />;
export const KitBusinessLocations = () => <KitBusinessProfile live tab="Locations" body={<Locations />} />;
