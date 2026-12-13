// Mock-up only: the Industries page, on the kit's Project List, Project Detail and Settings layouts (not the
// business page's profile layout: the owner, 13 Dec 2026, "dont copy business pages").
//   /dev/mockups/industries-kit       every industry as a card with its launch progress
//   /dev/mockups/industry-setup       one industry before it launches (Healthcare: regulated, waiting for legal review)
//   /dev/mockups/industry-live        one industry after it launched (Plumbing: businesses are using it)
//   /dev/mockups/industry-words       editing: the Words section in the Settings layout
//   /dev/mockups/industry-modules     editing: the Modules section in the Settings layout
// Static example data. The 19 names are the industries in the database today; counts and dates are examples.
// Launch status (not launched, pilot, launched) comes from sql/zella_industry_launch_gate.sql (built, not applied).
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Progress } from "@/components/ui/progress";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const H2 = ({ children, note }) => (
  <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}{note && <span className="tw:ms-2 tw:text-sm tw:font-normal tw:text-muted-foreground">{note}</span>}</h2></CardTitle>
);
const LAUNCH = { launched: ["success", "Launched"], pilot: ["info", "Pilot"], closed: ["neutral", "Not launched"] };
const Dot = ({ tone, children }) => (
  <span className="tw:inline-flex tw:items-center tw:gap-1.5 tw:rounded-full tw:border tw:px-2 tw:py-0.5 tw:text-xs">
    <span aria-hidden="true" className={`tw:size-1.5 tw:rounded-full ${tone === "success" ? "tw:bg-[var(--zella-success)]" : tone === "info" ? "tw:bg-[var(--zella-info)]" : "tw:bg-[var(--zella-text-faint)]"}`} />{children}
  </span>
);

// name, icon, launch, businesses, booking, steps done (of 5), sensitive
const ROWS = [
  ["Plumbing", "plumbing", "launched", 14, "Field jobs", 5, false],
  ["Beauty & Salon", "content_cut", "launched", 11, "Staff appointments", 5, false],
  ["HVAC", "mode_fan", "launched", 9, "Field jobs", 5, false],
  ["Fitness", "fitness_center", "launched", 7, "Classes", 5, false],
  ["Hospitality", "hotel", "pilot", 1, "Stays", 4, false],
  ["Healthcare", "medical_services", "closed", 0, "Staff appointments", 2, true],
  ["Dental", "dentistry", "closed", 2, "Staff appointments", 2, true],
  ["Legal", "gavel", "closed", 1, "Consultations", 2, true],
  ["Financial Services", "account_balance", "closed", 0, "Consultations", 1, true],
  ["Electrical", "electrical_services", "launched", 6, "Field jobs", 5, false],
  ["Home Services", "home_repair_service", "launched", 5, "Field jobs", 5, false],
  ["Automotive", "directions_car", "launched", 4, "Staff appointments", 5, false],
];

function IndustryCard({ name, icon, launch, n, booking, steps, sensitive }) {
  const [tone, label] = LAUNCH[launch];
  return (
    <Card className="tw:gap-4 tw:py-4">
      <CardContent className="tw:flex tw:flex-col tw:gap-4 tw:px-4">
        <div className="tw:flex tw:items-start tw:gap-3">
          <span className="tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span>
          <div className="tw:min-w-0">
            <div className="tw:truncate tw:font-semibold">{name}</div>
            <div className="tw:text-sm tw:text-muted-foreground">{booking}{sensitive ? " · Sensitive" : ""}</div>
          </div>
        </div>
        <div>
          <div className="tw:mb-1.5 tw:flex tw:justify-between tw:text-sm"><span className="tw:text-muted-foreground">Launch steps</span><span>{steps} of 5</span></div>
          <Progress value={steps * 20} aria-label={`${name}: ${steps} of 5 launch steps done`} />
        </div>
        <div className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:text-sm">
          <span className="tw:text-muted-foreground">{n === 1 ? "1 business" : `${n} businesses`}</span>
          <Dot tone={tone}>{label}</Dot>
        </div>
      </CardContent>
    </Card>
  );
}

export function KitIndustries() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Industries</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">19 industries. 14 launched, 1 in pilot, 4 waiting for legal review.</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <div className="tw:relative">
            <Icon name="search" size="sm" className="tw:absolute tw:left-3 tw:top-1/2 tw:-translate-y-1/2 tw:text-muted-foreground" />
            <Input aria-label="Search industries" placeholder="Search industries" className="tw:w-52 tw:pl-9" />
          </div>
          <Button><Icon name="add" size="sm" /> New industry</Button>
        </div>
      </div>
      <div className="tw:flex tw:flex-wrap tw:gap-2">
        {[["All", 19], ["Launched", 14], ["Pilot", 1], ["Not launched", 4]].map(([t, n], i) => (
          <button key={t} type="button" aria-pressed={i === 0}
            className={`tw:inline-flex tw:h-9 tw:items-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm ${i === 0 ? "tw:bg-[var(--zella-subtle)] tw:font-semibold" : "tw:text-muted-foreground"}`}>
            {t} <span className="tw:text-xs tw:text-muted-foreground">{n}</span>
          </button>
        ))}
      </div>
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
        {ROWS.map(([name, icon, launch, n, booking, steps, sensitive]) => (
          <IndustryCard key={name} name={name} icon={icon} launch={launch} n={n} booking={booking} steps={steps} sensitive={sensitive} />
        ))}
      </div>
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Showing 12 of 19. Industry names are the real ones; counts and dates here are examples.</p>
    </div>
  );
}

// ---------- one industry: the kit's Project Detail ----------
const TABS = [["Overview"], ["Words"], ["AI receptionist"], ["Modules and records", "6"], ["Automations"], ["Look"], ["Activity"]];

function IndustryHead({ live, tab }) {
  return (
    <>
      <Card className="tw:py-5">
        <CardContent className="tw:flex tw:flex-col tw:gap-5 tw:px-5">
          <div className="tw:flex tw:flex-wrap tw:items-start tw:gap-4">
            <span className="tw:flex tw:size-14 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-lg)] tw:bg-[var(--zella-subtle)]">
              <Icon name={live ? "plumbing" : "medical_services"} className="tw:text-[28px]!" />
            </span>
            <div className="tw:min-w-0 tw:flex-1">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-3 tw:gap-y-1 tw:text-sm tw:text-muted-foreground">
                {live ? <Dot tone="success">Launched</Dot> : <Dot tone="neutral">Not launched</Dot>}
                <span>{live ? "14 businesses" : "Regulated industry"}</span>
                <span>{live ? "Updated Dec 12, 2026" : "Sensitive"}</span>
              </div>
              <h1 className="tw:m-0 tw:mt-1 tw:text-xl tw:font-semibold">{live ? "Plumbing" : "Healthcare"}</h1>
              <p className="tw:m-0 tw:mt-1 tw:max-w-3xl tw:text-muted-foreground">
                {live ? "Plumbers and drain specialists. Field jobs at the customer's address, booked by the AI receptionist."
                  : "Clinics and practices. Staff appointments; patients' details are private, so staff never see call transcripts."}
              </p>
            </div>
            <div className="tw:flex tw:gap-2">
              <Button variant="outline"><Icon name="content_copy" size="sm" /> Copy to new</Button>
              {live ? <Button variant="outline" size="icon" aria-label="More actions"><Icon name="more_horiz" size="sm" /></Button>
                : <Button disabled title="Legal review comes first"><Icon name="rocket_launch" size="sm" /> Start a pilot</Button>}
            </div>
          </div>
          <div>
            <div className="tw:mb-2 tw:flex tw:justify-between tw:text-sm">
              <span className="tw:text-muted-foreground">Launch steps · {live ? "5 of 5 done" : "2 of 5 done"}</span>
              <span className="tw:font-semibold">{live ? "100%" : "40%"}</span>
            </div>
            <Progress value={live ? 100 : 40} aria-label="Launch steps done" />
          </div>
        </CardContent>
      </Card>
      <div role="tablist" aria-label="Industry sections" className="tw:flex tw:w-full tw:max-w-full tw:gap-1 tw:overflow-x-auto tw:self-start tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-1 tw:sm:w-max">
        {TABS.map(([t, n]) => (
          <button key={t} type="button" role="tab" aria-selected={t === tab}
            className={`tw:inline-flex tw:h-9 tw:items-center tw:gap-1.5 tw:rounded-[calc(var(--zella-radius-control)-2px)] tw:px-3 tw:text-sm tw:whitespace-nowrap ${t === tab ? "tw:bg-card tw:font-semibold tw:shadow-sm" : "tw:text-muted-foreground"}`}>
            {t}{n && <span className="tw:text-xs tw:text-muted-foreground">{n}</span>}
          </button>
        ))}
      </div>
    </>
  );
}

function Step({ ok, title, detail, right }) {
  return (
    <li className="tw:flex tw:items-start tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0 tw:last:pb-0">
      <span className="tw:flex tw:gap-3">
        <Icon name={ok ? "check_circle" : "radio_button_unchecked"} size="sm" className={ok ? "tw:text-[var(--zella-success)]" : "tw:text-muted-foreground"} />
        <span><span className="tw:block tw:font-medium">{title}</span>{detail && <span className="tw:text-sm tw:text-muted-foreground">{detail}</span>}</span>
      </span>
      {right && <span className="tw:shrink-0 tw:text-sm tw:text-muted-foreground">{right}</span>}
    </li>
  );
}

function Numbers({ items }) {
  return (
    <Card className="tw:py-5">
      <CardContent className="tw:grid tw:grid-cols-2 tw:gap-5 tw:px-5 tw:md:grid-cols-4">
        {items.map(([big, small, label]) => (
          <div key={label}>
            <div className="tw:text-2xl tw:font-semibold">{big}<span className="tw:text-base tw:font-normal tw:text-muted-foreground">{small}</span></div>
            <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
          </div>
        ))}
      </CardContent>
    </Card>
  );
}

function InfoList({ title, rows, action }) {
  return (
    <Card className="tw:gap-0 tw:pb-0">
      <CardHeader className="tw:pb-3"><H2>{title}</H2>{action && <CardAction>{action}</CardAction>}</CardHeader>
      <dl className="tw:m-0">
        {rows.map(([k, v]) => (
          <div key={k} className="tw:flex tw:justify-between tw:gap-4 tw:border-t tw:px-6 tw:py-3 tw:text-sm">
            <dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0 tw:text-right">{v}</dd>
          </div>
        ))}
      </dl>
    </Card>
  );
}

export function KitIndustrySetup() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <IndustryHead tab="Overview" />
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><H2>Before it launches</H2><CardDescription>A business can't be created in Healthcare until every step is done.</CardDescription></CardHeader>
            <CardContent>
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:p-0">
                <Step ok title="Starting setup saved" right="Dec 12, 2026" />
                <Step ok title="Marked sensitive" detail="Staff never see call transcripts; follow ups are drafts a person approves." right="Dec 12, 2026" />
                <Step title="Legal review" detail="Counsel reviews this regulated industry. A Zella Voice owner records it."
                  right={<Button variant="outline" size="sm">Record review</Button>} />
                <Step title="AI receptionist test calls pass" detail="Booking, unknown question, emergency, privacy and more." right="Not run yet" />
                <Step title="A pilot business signs off" detail="One chosen business uses it first." right="After legal review" />
              </ul>
            </CardContent>
          </Card>
          <Numbers items={[["0", "", "Businesses"], ["8", "", "Modules offered"], ["2", "/6", "Automations on at start"], ["14", "", "Words set"]]} />
        </div>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <InfoList title="Starting setup" action={<Button variant="ghost" size="sm">Edit</Button>} rows={[
            ["Customers are called", "Patients"], ["Bookings are called", "Appointments"], ["Booking", "Staff appointments"], ["Review requests", "Off"]]} />
          <InfoList title="Who decides" rows={[["Launch", "Zella Voice owner"], ["Sensitive setting", "Zella Voice owner"], ["Words and modules", "Admins with configuration"]]} />
        </div>
      </div>
    </div>
  );
}

export function KitIndustryLive() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <IndustryHead live tab="Overview" />
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <Numbers items={[["14", "", "Businesses · 12 live"], ["1,842", "", "Calls, last 30 days"], ["6", "", "Words businesses changed"], ["9", "", "Questions the AI couldn't answer"]]} />
          <Card className="tw:gap-0 tw:pb-2">
            <CardHeader className="tw:pb-2"><H2 note="12 live · 2 setting up">Businesses in Plumbing</H2><CardAction><Button variant="outline" size="sm">View all</Button></CardAction></CardHeader>
            <ul className="tw:m-0 tw:list-none tw:p-0">
              {[["Example Drain Masters", "Apex", "401 calls", "success", "Live"], ["Example Pipe Pros", "Nova", "312 calls", "success", "Live"],
                ["Example Rivera Plumbing", "Nova", "25 calls", "success", "Live"], ["Example Plumbing Co", "No plan", "No calls yet", "warning", "Setting up"]].map(([b, p, c, t, s]) => (
                <li key={b} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:px-6 tw:py-3">
                  <span className="tw:min-w-0"><span className="tw:block tw:truncate tw:font-medium">{b}</span><span className="tw:text-sm tw:text-muted-foreground">{p} · {c} in 30 days</span></span>
                  <StatusBadge tone={t}>{s}</StatusBadge>
                </li>
              ))}
            </ul>
          </Card>
        </div>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <InfoList title="Starting setup" action={<Button variant="ghost" size="sm">Edit</Button>} rows={[
            ["Customers are called", "Customers"], ["Bookings are called", "Jobs"], ["Staff are called", "Technicians"], ["Booking", "Field jobs"], ["Modules", "5 of 6 offered"]]} />
          <Card>
            <CardHeader><H2>Latest changes</H2><CardAction><Button variant="ghost" size="sm">All</Button></CardAction></CardHeader>
            <CardContent>
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0 tw:text-sm">
                {[["Changed the greeting", "Dec 12, 2026"], ["Switched on Memberships", "Dec 3, 2026"], ["Launched Plumbing", "Nov 20, 2026"]].map(([w, when]) => (
                  <li key={w} className="tw:flex tw:justify-between tw:gap-3"><span>{w}</span><span className="tw:shrink-0 tw:text-muted-foreground">{when}</span></li>
                ))}
              </ul>
            </CardContent>
          </Card>
        </div>
      </div>
    </div>
  );
}

// ---------- editing: the kit's Settings layout ----------
const SECTIONS = [["translate", "Words"], ["support_agent", "AI receptionist"], ["toggle_on", "Modules and records"], ["bolt", "Automations"], ["palette", "Look"]];
function EditLayout({ current, children }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground"><Icon name="arrow_back" size="sm" className="tw:align-middle" /> Plumbing</p>
        <h1 className="tw:m-0 tw:mt-1 tw:text-2xl tw:font-semibold">Plumbing setup</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">What every Plumbing business starts with. A business keeps any word it changed itself.</p>
      </div>
      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[200px_minmax(0,1fr)]">
        <nav aria-label="Setup sections" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:lg:flex-col">
          {SECTIONS.map(([icon, s]) => (
            <a key={s} href={`#${s}`} aria-current={s === current ? "page" : undefined}
              className={`tw:inline-flex tw:h-10 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm tw:whitespace-nowrap tw:no-underline ${s === current ? "tw:bg-[var(--zella-subtle)] tw:font-semibold tw:text-foreground" : "tw:text-muted-foreground"}`}>
              <Icon name={icon} size="sm" />{s}
            </a>
          ))}
        </nav>
        <Card className="tw:min-w-0 tw:gap-0 tw:py-0">{children}</Card>
      </div>
    </div>
  );
}
function FieldRow({ label, hint, children }) {
  return (
    <div className="tw:grid tw:gap-3 tw:border-t tw:px-5 tw:py-4 tw:md:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)]">
      <div><div className="tw:font-medium">{label}</div>{hint && <div className="tw:text-sm tw:text-muted-foreground">{hint}</div>}</div>
      <div className="tw:min-w-0">{children}</div>
    </div>
  );
}
function SaveBar({ note }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:bg-[var(--zella-alt)] tw:px-5 tw:py-3 tw:text-sm tw:text-muted-foreground">
      <span>{note}</span>
      <div className="tw:flex tw:gap-2"><Button variant="outline" size="sm" disabled>Discard</Button><Button size="sm" disabled>Save changes</Button></div>
    </div>
  );
}

export function KitIndustryWords() {
  return (
    <EditLayout current="Words">
      <div className="tw:px-5 tw:pt-5 tw:pb-4"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Words</h2><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Shown in the CRM and said by the AI receptionist.</p></div>
      {[["Customer", "Customer", ""], ["Booking", "Job", "3 businesses use their own word"], ["Staff member", "Technician", "2 businesses use their own word"], ["Location", "Service area", ""], ["Service", "Service", ""]].map(([w, v, h]) => (
        <FieldRow key={w} label={w} hint={h || "Standard word"}><Input aria-label={`Plumbing's word for ${w}`} defaultValue={v} /></FieldRow>
      ))}
      <FieldRow label="Default greeting" hint="New businesses start with it; each can change its own.">
        <Textarea aria-label="Default greeting" defaultValue="Thanks for calling. Do you need a plumber today, or is it about a job we've booked?" />
      </FieldRow>
      <SaveBar note="New words show up straight away, except where a business changed that word." />
    </EditLayout>
  );
}

export function KitIndustryModules() {
  const MODS = [["Appointments and bookings", "On for 14 businesses", true], ["Jobs and dispatch", "On for 12 businesses", true], ["Estimates", "On for 9 businesses", true],
    ["Invoices", "On for 7 businesses", true], ["Memberships", "On for 2 businesses", true], ["Inventory", "Not offered", false]];
  return (
    <EditLayout current="Modules and records">
      <div className="tw:px-5 tw:pt-5 tw:pb-4"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Modules and records</h2><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Switching a module off removes it from every business that has it on. You see how many before it saves. Nothing is deleted.</p></div>
      {MODS.map(([m, h, on]) => (
        <FieldRow key={m} label={m} hint={h}><Switch defaultChecked={on} aria-label={m} /></FieldRow>
      ))}
      <FieldRow label="Industry records" hint="What each Plumbing business keeps for its customers.">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-1.5">{["Properties", "Equipment", "Warranties"].map((r) => <StatusBadge key={r} tone="neutral">{r}</StatusBadge>)}
          <Button variant="outline" size="sm"><Icon name="add" size="sm" /> Add</Button></div>
      </FieldRow>
      <SaveBar note="5 of 6 modules offered." />
    </EditLayout>
  );
}
