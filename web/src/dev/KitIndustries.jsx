// Mock-up only: the Industries page in the kit look, in its two lives.
//   /dev/mockups/industries-kit             the list of every industry
//   /dev/mockups/industry-setup             one industry before it launches (Healthcare: regulated, waiting for legal review)
//   /dev/mockups/industry-live              one industry after it launched (Plumbing: businesses are using it)
//   /dev/mockups/industry-words             the Words tab
//   /dev/mockups/industry-modules           the Modules and records tab
// Static example data. The names are the 19 industries in the database today; counts and dates are examples.
// Launch status (not launched, pilot, launched) comes from sql/zella_industry_launch_gate.sql (built, not applied).
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Progress } from "@/components/ui/progress";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const LAUNCH = { launched: ["success", "Launched"], pilot: ["info", "Pilot"], closed: ["neutral", "Not launched"] };

// name, icon, launch, businesses, booking, sensitive, regulated, updated
const ROWS = [
  ["Automotive", "directions_car", "launched", 4, "Staff appointments", false, false, "Dec 2, 2026"],
  ["Beauty & Salon", "content_cut", "launched", 11, "Staff appointments", false, false, "Dec 9, 2026"],
  ["Dental", "dentistry", "closed", 2, "Staff appointments", true, true, "Dec 1, 2026"],
  ["Ecommerce", "shopping_bag", "launched", 1, "No bookings", false, false, "Nov 28, 2026"],
  ["Education", "school", "launched", 3, "Classes", false, false, "Nov 30, 2026"],
  ["Electrical", "electrical_services", "launched", 6, "Field jobs", false, false, "Dec 4, 2026"],
  ["Financial Services", "account_balance", "closed", 0, "Consultations", true, true, "Nov 26, 2026"],
  ["Fitness", "fitness_center", "launched", 7, "Classes", false, false, "Dec 6, 2026"],
  ["HVAC", "mode_fan", "launched", 9, "Field jobs", false, false, "Dec 10, 2026"],
  ["Healthcare", "medical_services", "closed", 0, "Staff appointments", true, true, "Dec 12, 2026"],
  ["Home Services", "home_repair_service", "launched", 5, "Field jobs", false, false, "Dec 3, 2026"],
  ["Hospitality", "hotel", "pilot", 1, "Stays", false, false, "Dec 11, 2026"],
  ["Legal", "gavel", "closed", 1, "Consultations", true, true, "Dec 5, 2026"],
  ["Plumbing", "plumbing", "launched", 14, "Field jobs", false, false, "Dec 12, 2026"],
];

function Stat({ label, value, note }) {
  return (
    <Card className="tw:gap-1 tw:py-4">
      <CardContent className="tw:px-4">
        <div className="tw:text-sm tw:text-muted-foreground">{label}</div>
        <div className="tw:mt-1 tw:text-2xl tw:font-semibold">{value}</div>
        <div className="tw:mt-1 tw:text-xs tw:text-muted-foreground">{note}</div>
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
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">What each industry's businesses start with: words, AI receptionist wording, modules and automations.</p>
        </div>
        <Button><Icon name="add" size="sm" /> New industry</Button>
      </div>
      <div className="tw:grid tw:grid-cols-2 tw:gap-4 tw:lg:grid-cols-4">
        <Stat label="Industries" value="19" note="All offered industries" />
        <Stat label="Launched" value="14" note="New businesses can join" />
        <Stat label="Pilot" value="1" note="Only chosen pilot businesses" />
        <Stat label="Not launched" value="4" note="Regulated: waiting for legal review" />
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-4">
          <div>
            <H2>All industries</H2>
            <CardDescription>A business can only be created in a launched industry, or in a pilot one when it is a chosen pilot business.</CardDescription>
          </div>
          <CardAction className="tw:flex tw:flex-wrap tw:gap-2">
            <div className="tw:relative">
              <Icon name="search" size="sm" className="tw:absolute tw:left-3 tw:top-1/2 tw:-translate-y-1/2 tw:text-muted-foreground" />
              <Input aria-label="Search industries" placeholder="Search industries" className="tw:w-52 tw:pl-9" />
            </div>
          </CardAction>
        </CardHeader>
        <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:px-4 tw:py-3">
          {[["All", 19], ["Launched", 14], ["Pilot", 1], ["Not launched", 4], ["Sensitive", 4]].map(([t, n], i) => (
            <button key={t} type="button" aria-pressed={i === 0}
              className={`tw:inline-flex tw:h-9 tw:items-center tw:gap-1.5 tw:rounded-full tw:border tw:px-3 tw:text-sm ${i === 0 ? "tw:border-foreground tw:bg-foreground tw:text-background" : "tw:text-muted-foreground"}`}>
              {t} <span className="tw:text-xs">{n}</span>
            </button>
          ))}
        </div>
        <div className="tw:overflow-x-auto">
          <Table>
            <TableHeader>
              <TableRow>
                {["Industry", "Launch", "Businesses", "Booking", "Privacy", "Updated"].map((h) => <TableHead key={h} className={`tw:px-4 ${h === "Businesses" ? "tw:text-right" : ""}`}>{h}</TableHead>)}
                <TableHead className="tw:w-12"><span className="tw:sr-only">Open</span></TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {ROWS.map(([name, icon, launch, n, booking, sensitive, regulated, updated]) => (
                <TableRow key={name}>
                  <TableCell className="tw:px-4 tw:py-3">
                    <div className="tw:flex tw:items-center tw:gap-3">
                      <span className="tw:flex tw:size-9 tw:items-center tw:justify-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span>
                      <span className="tw:font-medium">{name}</span>
                    </div>
                  </TableCell>
                  <TableCell className="tw:px-4">
                    <div className="tw:flex tw:flex-col tw:items-start tw:gap-1">
                      <StatusBadge tone={LAUNCH[launch][0]}>{LAUNCH[launch][1]}</StatusBadge>
                      {regulated && launch === "closed" && <span className="tw:text-xs tw:text-muted-foreground">Regulated, legal review first</span>}
                    </div>
                  </TableCell>
                  <TableCell className="tw:px-4 tw:text-right tw:tabular-nums">{n}</TableCell>
                  <TableCell className="tw:px-4">{booking}</TableCell>
                  <TableCell className="tw:px-4">{sensitive ? <StatusBadge tone="warning">Sensitive</StatusBadge> : <span className="tw:text-muted-foreground">Standard</span>}</TableCell>
                  <TableCell className="tw:px-4 tw:text-muted-foreground">{updated}</TableCell>
                  <TableCell><Button variant="ghost" size="icon" aria-label={`Open ${name}`}><Icon name="chevron_right" size="sm" /></Button></TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </div>
        <div className="tw:flex tw:items-center tw:justify-between tw:border-t tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground">
          <span>Showing 1 to 14 of 19</span>
          <div className="tw:flex tw:gap-2">
            <Button variant="outline" size="icon" aria-label="Previous page" disabled><Icon name="chevron_left" size="sm" /></Button>
            <Button variant="outline" size="icon" aria-label="Next page"><Icon name="chevron_right" size="sm" /></Button>
          </div>
        </div>
      </Card>
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Industry names are the real ones; counts and dates here are examples.</p>
    </div>
  );
}

// ---------- one industry ----------
const TABS = ["Overview", "Words", "AI receptionist", "Modules and records", "Automations", "Look", "Activity"];

function IndustryFrame({ live, tab = "Overview", children }) {
  const name = live ? "Plumbing" : "Healthcare";
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Card className="tw:gap-0 tw:overflow-clip tw:py-0">
        <div className="tw:h-24 tw:bg-[var(--zella-subtle)] tw:md:h-28" aria-hidden="true" />
        <div className="tw:px-5 tw:pb-4 tw:md:px-6">
          <div className="tw:-mt-10 tw:flex tw:size-20 tw:items-center tw:justify-center tw:rounded-full tw:border-4 tw:border-card tw:bg-[var(--zella-subtle)]">
            <Icon name={live ? "plumbing" : "medical_services"} className="tw:text-[34px]!" />
          </div>
          <div className="tw:mt-3 tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
            <div className="tw:min-w-0">
              <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">{name}</h1>
                {live ? <StatusBadge tone="success">Launched</StatusBadge> : <><StatusBadge tone="neutral">Not launched</StatusBadge><StatusBadge tone="warning">Sensitive</StatusBadge></>}
              </div>
              <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">
                {live ? "14 businesses · Field jobs · Updated Dec 12, 2026" : "Regulated industry · No businesses yet · Staff appointments"}
              </p>
            </div>
            <div className="tw:flex tw:gap-2">
              {live
                ? <Button variant="outline"><Icon name="add_business" size="sm" /> Businesses in Plumbing</Button>
                : <Button disabled title="Legal review comes first"><Icon name="rocket_launch" size="sm" /> Start a pilot</Button>}
              <Button variant="outline" size="icon" aria-label="More actions"><Icon name="more_horiz" size="sm" /></Button>
            </div>
          </div>
        </div>
        <nav aria-label="Industry sections" className="tw:overflow-x-auto tw:border-t tw:px-3 tw:md:px-4">
          <div className="tw:flex tw:w-max tw:gap-1">
            {TABS.map((t) => (
              <button key={t} type="button" aria-current={t === tab ? "page" : undefined}
                className={`tw:inline-flex tw:h-12 tw:items-center tw:border-b-2 tw:px-3 tw:text-sm tw:whitespace-nowrap ${t === tab ? "tw:border-foreground tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
                {t}
              </button>
            ))}
          </div>
        </nav>
      </Card>
      {children}
    </div>
  );
}

function Row({ ok, title, detail, action }) {
  return (
    <li className="tw:flex tw:items-start tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0">
      <span className="tw:flex tw:gap-3">
        <Icon name={ok ? "check_circle" : "radio_button_unchecked"} size="sm" className={ok ? "tw:text-[var(--zella-success)]" : "tw:text-muted-foreground"} />
        <span><span className="tw:block tw:font-medium">{title}</span><span className="tw:text-sm tw:text-muted-foreground">{detail}</span></span>
      </span>
      {action}
    </li>
  );
}

const Facts = ({ rows }) => (
  <dl className="tw:m-0 tw:grid tw:grid-cols-[minmax(130px,auto)_1fr] tw:gap-x-6 tw:gap-y-3 tw:text-sm">
    {rows.map(([k, v]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>)}
  </dl>
);

// before it launches: what stands between this industry and its first business leads
export function KitIndustrySetup() {
  return (
    <IndustryFrame live={false}>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <Card>
          <CardHeader>
            <H2>Before it launches</H2>
            <CardDescription>A business can't be created in Healthcare until every step is done.</CardDescription>
            <CardAction className="tw:text-sm"><strong>2 of 5 done</strong></CardAction>
          </CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-4">
            <Progress value={40} aria-label="Launch steps done" />
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:p-0">
              <Row ok title="Starting setup saved" detail="Words, AI receptionist wording, 8 modules and the default automations." />
              <Row ok title="Marked sensitive" detail="Staff never see call transcripts. Follow up messages are drafts a person approves." />
              <Row title="Legal review" detail="Counsel reviews this regulated industry first. Recorded by a Zella Voice owner."
                action={<Button variant="outline" size="sm">Record review</Button>} />
              <Row title="AI receptionist checks pass" detail="The Healthcare test calls: booking, unknown question, emergency, privacy and more." />
              <Row title="A pilot business signs off" detail="One chosen business uses it first, then Healthcare can launch for everyone." />
            </ul>
          </CardContent>
        </Card>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><H2>Starting setup</H2><CardAction><Button variant="ghost" size="sm">Edit</Button></CardAction></CardHeader>
            <CardContent>
              <Facts rows={[["Customers are called", "Patients"], ["Bookings are called", "Appointments"], ["Booking", "Staff appointments"],
                ["Modules", "8 offered"], ["Automations", "2 on for new businesses"]]} />
            </CardContent>
          </Card>
          <Card>
            <CardHeader><H2>Privacy</H2></CardHeader>
            <CardContent className="tw:flex tw:flex-col tw:items-start tw:gap-2 tw:text-sm">
              <StatusBadge tone="warning">Sensitive</StatusBadge>
              <p className="tw:m-0 tw:text-muted-foreground">Calls and messages never reveal that someone is a patient. Review requests are off by default.</p>
            </CardContent>
          </Card>
        </div>
      </div>
    </IndustryFrame>
  );
}

// after it launched: how the businesses in it are doing leads
export function KitIndustryLive() {
  return (
    <IndustryFrame live>
      <div className="tw:grid tw:grid-cols-2 tw:gap-4 tw:lg:grid-cols-4">
        <Stat label="Businesses" value="14" note="12 live, 2 setting up" />
        <Stat label="Calls, last 30 days" value="1,842" note="Across all Plumbing businesses" />
        <Stat label="Words changed by businesses" value="6" note="They keep their own words" />
        <Stat label="Knowledge gaps" value="9" note="Questions the AI couldn't answer" />
      </div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,2fr)_minmax(0,1fr)]">
        <Card className="tw:min-w-0 tw:gap-0 tw:pb-0">
          <CardHeader className="tw:pb-4"><H2>Businesses in Plumbing</H2><CardAction><Button variant="outline" size="sm">All 14</Button></CardAction></CardHeader>
          <div className="tw:overflow-x-auto"><Table>
            <TableHeader><TableRow>{["Business", "Stage", "Plan", "Calls, 30 days"].map((h) => <TableHead key={h} className={`tw:px-4 ${h.startsWith("Calls") ? "tw:text-right" : ""}`}>{h}</TableHead>)}</TableRow></TableHeader>
            <TableBody>
              {[["Example Pipe Pros", "Live", "success", "Nova", 312], ["Example Rivera Plumbing", "Live", "success", "Nova", 25], ["Example Drain Masters", "Live", "success", "Apex", 401], ["Example Plumbing Co", "Setting up", "warning", "No plan", 0]].map(([b, s, t, p, c]) => (
                <TableRow key={b}>
                  <TableCell className="tw:px-4 tw:py-3 tw:font-medium">{b}</TableCell>
                  <TableCell className="tw:px-4"><StatusBadge tone={t}>{s}</StatusBadge></TableCell>
                  <TableCell className="tw:px-4">{p}</TableCell>
                  <TableCell className="tw:px-4 tw:text-right tw:tabular-nums">{c}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table></div>
        </Card>
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><H2>How changes apply</H2></CardHeader>
            <CardContent className="tw:text-sm tw:text-muted-foreground">
              <p className="tw:m-0">New words show up straight away, except where a business changed that word. Switching a module off removes it from every business that has it on, and you see how many first.</p>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><H2>Latest changes</H2><CardAction><Button variant="ghost" size="sm">All activity</Button></CardAction></CardHeader>
            <CardContent>
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:p-0 tw:text-sm">
                {[["Changed the greeting", "Zella Voice owner", "Dec 12, 2026"], ["Switched on Memberships", "Zella Voice owner", "Dec 3, 2026"], ["Launched Plumbing", "Zella Voice owner", "Nov 20, 2026"]].map(([w, who, when]) => (
                  <li key={w}><span className="tw:block tw:font-medium">{w}</span><span className="tw:text-muted-foreground">{who}, {when}</span></li>
                ))}
              </ul>
            </CardContent>
          </Card>
        </div>
      </div>
    </IndustryFrame>
  );
}

const WORDS = [["Customer", "Customer", 1], ["Customers", "Customers", 1], ["Appointment", "Job", 3], ["Appointments", "Jobs", 3], ["Staff member", "Technician", 2], ["Service", "Service", 0], ["Location", "Service area", 0]];
export function KitIndustryWords() {
  return (
    <IndustryFrame live tab="Words">
      <Card className="tw:min-w-0 tw:gap-0 tw:pb-0">
        <CardHeader className="tw:pb-4">
          <H2>Words</H2>
          <CardDescription>The words every Plumbing business sees in its CRM and hears from its AI receptionist. A business can change its own.</CardDescription>
          <CardAction><Button size="sm" disabled>Save words</Button></CardAction>
        </CardHeader>
        <div className="tw:overflow-x-auto"><Table>
          <TableHeader><TableRow>{["Standard word", "Plumbing says", "Businesses using their own"].map((h) => <TableHead key={h} className={`tw:px-4 ${h.startsWith("Businesses") ? "tw:text-right" : ""}`}>{h}</TableHead>)}</TableRow></TableHeader>
          <TableBody>
            {WORDS.map(([g, v, n]) => (
              <TableRow key={g}>
                <TableCell className="tw:px-4 tw:py-2 tw:text-muted-foreground">{g}</TableCell>
                <TableCell className="tw:px-4 tw:py-2"><Input aria-label={`Plumbing's word for ${g}`} defaultValue={v} className="tw:max-w-60" /></TableCell>
                <TableCell className="tw:px-4 tw:text-right tw:tabular-nums">{n || <span className="tw:text-muted-foreground">None</span>}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table></div>
      </Card>
    </IndustryFrame>
  );
}

const MODS = [["Appointments and bookings", "Book and move jobs", 14, true], ["Jobs and dispatch", "Send technicians out", 12, true], ["Estimates", "Quotes before the work", 9, true],
  ["Invoices", "Bills after the work", 7, true], ["Memberships", "Yearly service plans", 2, true], ["Inventory", "Parts on the van", 0, false]];
const RECS = [["Properties", "Addresses the team works at", true], ["Equipment", "Water heaters and boilers on site", true], ["Warranties", "Parts and labor warranties", true]];
export function KitIndustryModules() {
  return (
    <IndustryFrame live tab="Modules and records">
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>Modules</H2><CardDescription>5 of 6 offered. Switching one off removes it from every business that has it on; you see how many first. Nothing is deleted.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:divide-y">
            {MODS.map(([m, what, n, on]) => (
              <label key={m} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0">
                <span><span className="tw:block tw:font-medium">{m}</span><span className="tw:text-sm tw:text-muted-foreground">{what}. {n ? `On for ${n} businesses` : "Not on for any business"}</span></span>
                <Switch defaultChecked={on} aria-label={m} />
              </label>
            ))}
            <div className="tw:flex tw:justify-between tw:pt-3"><Button variant="outline" size="sm"><Icon name="add" size="sm" /> Add module</Button><Button size="sm" disabled>Save modules</Button></div>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Industry records</H2><CardDescription>Record types each Plumbing business keeps for its customers.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:divide-y">
            {RECS.map(([r, what, on]) => (
              <label key={r} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:first:pt-0">
                <span><span className="tw:block tw:font-medium">{r}</span><span className="tw:text-sm tw:text-muted-foreground">{what}</span></span>
                <Switch defaultChecked={on} aria-label={r} />
              </label>
            ))}
          </CardContent>
        </Card>
      </div>
    </IndustryFrame>
  );
}
