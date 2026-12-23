// Mock-up only (owner, 20 Dec 2026: "start with industry config and modules features"; review what an admin panel
// needs, then build). Built on the 14 Dec mock-up (claude/admin-kit-mockups, KitIndustries) and the owner's four answers
// of 20 Dec 2026: cards then the industry's page; a Zella Voice owner changes launch status with a reason; safety lines
// are shown to every admin and edited only by an owner with a reason (a regulated industry also ticks legal review);
// changes stay direct, after saying how many businesses they reach. Real data from production (read only, 20 Dec
// 2026): the 28 industries, their booking models, launch status (22 launched, 6 not launched), regulated (6) and
// sensitive (7) flags, the 10 modules, Healthcare's and Plumbing's words and safety lines, Plumbing's automations.
// Business counts are examples (production has 5 test businesses).
//   /dev/mockups/industries-v2              every industry as a card, filters and search
//   /dev/mockups/industry-v2-plumbing        a launched industry's Overview
//   /dev/mockups/industry-v2-healthcare      a regulated, not launched industry's Overview, owner sees Change status
//   /dev/mockups/industry-v2-launch          the Change launch status dialog
//   /dev/mockups/industry-v2-words           Words
//   /dev/mockups/industry-v2-ai              AI receptionist: greeting words and safety lines (owner editing)
//   /dev/mockups/industry-v2-modules         Modules, with the "N businesses lose it" warning
//   /dev/mockups/modules-v2                  Modules & features: every module and where it's used
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import IndustryArt from "../admin/spaces/IndustryArt.jsx";
import { industryIcon } from "../admin/spaces/identity.js";

const H2 = ({ children }) => <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">{children}</h2></CardTitle>;
const BOOKING = { staff_appointment: "Appointments with a team member", class: "Classes", table: "Table reservations", stay: "Stays",
  consultation: "Consultations", viewing: "Viewings", field_job: "Jobs at the customer's place", none: "No bookings (orders only)", general: "General appointments" };
const LAUNCH = { launched: ["success", "Launched"], pilot: ["info", "Pilot"], not_launched: ["neutral", "Not launched"] };

// [name, slug, art, booking, launch, regulated, sensitive, businesses (example)]
const INDUSTRIES = [
  ["Automotive", "automotive", "auto", "staff_appointment", "launched", false, false, 4],
  ["Beauty & Salon", "beauty-salon", "salon", "staff_appointment", "launched", false, false, 11],
  ["Childcare", "childcare", "childcare", "class", "not_launched", true, true, 0],
  ["Cleaning Services", "cleaning-services", "cleaning", "field_job", "launched", false, false, 3],
  ["Dental", "dental", "dental", "staff_appointment", "not_launched", true, true, 0],
  ["Ecommerce", "ecommerce", "retail", "none", "launched", false, false, 2],
  ["Education", "education", "education", "class", "launched", false, false, 1],
  ["Electrical", "electrical", "electrical", "field_job", "launched", false, false, 6],
  ["Financial Services", "financial-services", "finance", "consultation", "not_launched", true, true, 0],
  ["Fitness", "fitness", "fitness", "class", "launched", false, false, 7],
  ["Healthcare", "healthcare", "health", "staff_appointment", "not_launched", true, true, 0],
  ["Home Services", "home-services", "home", "field_job", "launched", false, false, 5],
  ["Hospitality", "hospitality", "hospitality", "stay", "launched", false, false, 1],
  ["HVAC", "hvac", "hvac", "field_job", "launched", false, false, 9],
  ["Insurance", "insurance", "insurance", "consultation", "not_launched", true, true, 0],
  ["Landscaping & Lawn Care", "landscaping-lawn-care", "landscaping", "field_job", "launched", false, false, 2],
  ["Legal", "legal", "legal", "consultation", "not_launched", true, true, 0],
  ["Other", "other", "generic", "general", "launched", false, false, 1],
  ["Pest Control", "pest-control", "pest", "field_job", "launched", false, false, 2],
  ["Pet Care & Veterinary", "pet-care-veterinary", "vet", "staff_appointment", "launched", false, true, 3],
  ["Photography & Events", "photography-events", "photo", "staff_appointment", "launched", false, false, 1],
  ["Plumbing", "plumbing", "plumbing", "field_job", "launched", false, false, 14],
  ["Professional Services", "professional-services", "professional", "consultation", "launched", false, false, 2],
  ["Property Management", "property-management", "property", "field_job", "launched", false, false, 1],
  ["Real Estate", "real-estate", "realestate", "viewing", "launched", false, false, 3],
  ["Restaurant", "restaurant", "restaurant", "table", "launched", false, false, 4],
  ["Spa & Wellness", "spa-wellness", "spa", "staff_appointment", "launched", false, false, 2],
  ["Travel", "travel", "travel", "consultation", "launched", false, false, 1],
];
const byName = (n) => INDUSTRIES.find((r) => r[0] === n);
// each industry's own colours (industries.identity, production): [ink, deep, tint]
const IDENTITY = {"healthcare": ["#1F5C57", "#8BD0CA", "#E3F7F5"], "dental": ["#1F5C4C", "#8BD0BF", "#E3F7F2"], "automotive": ["#1F385C", "#8BA8D0", "#E3ECF7"], "electrical": ["#5C501F", "#D0C28B", "#F7F3E3"], "home-services": ["#5C381F", "#D0A88B", "#F7ECE3"], "hvac": ["#1F475C", "#8BB9D0", "#E3F0F7"], "plumbing": ["#1F3D5C", "#8BADD0", "#E3EDF7"], "real-estate": ["#2E1F5C", "#9C8BD0", "#E8E3F7"], "legal": ["#3D1F5C", "#AD8BD0", "#EDE3F7"], "financial-services": ["#1F5C3D", "#8BD0AD", "#E3F7ED"], "childcare": ["#5C4C1F", "#D0BF8B", "#F7F2E3"], "insurance": ["#1F335C", "#8BA2D0", "#E3EAF7"], "beauty-salon": ["#5C2B1F", "#D0998B", "#F7E7E3"], "cleaning-services": ["#1F525C", "#8BC4D0", "#E3F4F7"], "ecommerce": ["#381F5C", "#A88BD0", "#ECE3F7"], "education": ["#1F295C", "#8B97D0", "#E3E7F7"], "fitness": ["#5C3D1F", "#D0AD8B", "#F7EDE3"], "hospitality": ["#5C1F33", "#D08BA2", "#F7E3EA"], "landscaping-lawn-care": ["#335C1F", "#A2D08B", "#EAF7E3"], "other": ["#5C471F", "#D0B98B", "#F7F0E3"], "pest-control": ["#475C1F", "#B9D08B", "#F0F7E3"], "pet-care-veterinary": ["#385C1F", "#A8D08B", "#ECF7E3"], "photography-events": ["#5C1F5C", "#D08BD0", "#F7E3F7"], "professional-services": ["#1F245C", "#8B91D0", "#E3E5F7"], "property-management": ["#5C331F", "#D0A28B", "#F7EAE3"], "restaurant": ["#5C241F", "#D0918B", "#F7E5E3"], "spa-wellness": ["#5C1F47", "#D08BB9", "#F7E3F0"], "travel": ["#1F575C", "#8BCAD0", "#E3F5F7"]};
const identityOf = (slug, art) => { const [ink, deep, tint] = IDENTITY[slug] ?? []; return { art, ink, deep, tint }; };

// the 10 modules every industry offers today (industry_modules, production)
const MODULES = [
  ["ai-receptionist", "AI Receptionist", "AI powered receptionist and call handling"],
  ["calls", "Calls", "Business phone and call management"],
  ["calendar", "Calendar", "Appointment and calendar management"],
  ["ai-appointments", "AI Appointments", "AI powered appointment scheduling"],
  ["sms", "SMS", "Business messaging"],
  ["email", "Email", "Business email automation"],
  ["ai-follow-up", "AI Follow up", "Automated customer follow ups"],
  ["automations", "Automations", "Business workflow automation"],
  ["ai-sales", "AI Sales", "AI powered lead qualification and sales"],
  ["ai-support", "AI Support", "AI powered customer support"],
];

function Art({ art, slug, size = 40 }) {
  const id = identityOf(slug, art);
  return (
    <span aria-hidden="true" className="tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)]" style={{ width: size, height: size, background: id.tint, color: id.ink }}>
      <Icon name={industryIcon(art)} size={size > 44 ? undefined : "sm"} />
    </span>
  );
}

function Tags({ regulated, sensitive }) {
  return (
    <>
      {regulated && <StatusBadge tone="warning">Regulated</StatusBadge>}
      {sensitive && <StatusBadge tone="neutral">Sensitive</StatusBadge>}
    </>
  );
}

// ---------- every industry ----------
const FILTERS = [["all", "All"], ["launched", "Launched"], ["pilot", "Pilot"], ["not_launched", "Not launched"], ["regulated", "Regulated"]];

export function KitIndustriesList() {
  const [filter, setFilter] = useState("all");
  const [q, setQ] = useState("");
  const count = (f) => INDUSTRIES.filter((r) => (f === "all" ? true : f === "regulated" ? r[5] : r[4] === f)).length;
  const rows = INDUSTRIES.filter((r) => (filter === "all" ? true : filter === "regulated" ? r[5] : r[4] === filter))
    .filter((r) => !q.trim() || r[0].toLowerCase().includes(q.trim().toLowerCase()));
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Industries</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">28 industries. 22 launched, 6 regulated ones not launched yet. Everything a business starts with comes from its industry.</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <InputGroup className="tw:w-60">
            <InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon>
            <InputGroupInput aria-label="Search industries" placeholder="Search industries" value={q} onChange={(e) => setQ(e.target.value)} />
          </InputGroup>
          <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]"><Icon name="add" size="sm" /> New industry</Button>
        </div>
      </div>
      <div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-2">
        {FILTERS.map(([k, t]) => (
          <button key={k} type="button" aria-pressed={filter === k} onClick={() => setFilter(k)}
            className={`tw:inline-flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-3 tw:text-sm ${filter === k ? "tw:border-foreground tw:bg-card tw:font-semibold" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {t} <span className="tw:text-xs tw:text-muted-foreground">{count(k)}</span>
          </button>
        ))}
      </div>
      {rows.length === 0 ? (
        <Card><CardContent className="tw:py-8 tw:text-center tw:text-muted-foreground">No industry matches "{q.trim()}".</CardContent></Card>
      ) : (
        <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
          {rows.map(([name, slug, art, booking, launch, regulated, sensitive, n]) => {
            const [tone, word] = LAUNCH[launch];
            return (
              <Card key={name} className="tw:gap-3 tw:py-4">
                <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:px-4">
                  <div className="tw:flex tw:items-start tw:gap-3">
                    <Art art={art} slug={slug} />
                    <div className="tw:min-w-0">
                      <div className="tw:truncate tw:font-semibold">{name}</div>
                      <div className="tw:text-sm tw:text-muted-foreground">{BOOKING[booking]}</div>
                    </div>
                  </div>
                  <div className="tw:flex tw:flex-wrap tw:gap-1.5"><StatusBadge tone={tone}>{word}</StatusBadge><Tags regulated={regulated} sensitive={sensitive} /></div>
                  <div className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:text-sm">
                    <span className="tw:text-muted-foreground">{n === 0 ? "No businesses yet" : n === 1 ? "1 business" : `${n} businesses`}</span>
                    <Button variant="outline" size="sm" className="tw:min-h-[var(--zella-tap-min)]" aria-label={`Open ${name}`}>Open</Button>
                  </div>
                </CardContent>
              </Card>
            );
          })}
        </div>
      )}
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Mock up: the industries, booking models and statuses are production's; business counts are examples.</p>
    </div>
  );
}

// ---------- one industry ----------
const TABS = ["Overview", "Words", "AI receptionist", "Modules", "Records", "Automations", "Look", "Activity"];

function IndustryHead({ name, tab, owner = true }) {
  const [, slug, art, booking, launch, regulated, sensitive, n] = byName(name);
  const [tone, word] = LAUNCH[launch];
  return (
    <>
      <div className="tw:text-sm tw:text-muted-foreground"><span className="tw:underline">Industries</span> / {name}</div>
      <Card className="tw:overflow-hidden tw:py-0">
        <CardContent className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:p-5">
          <div className="tw:relative tw:h-20 tw:w-30 tw:shrink-0 tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)]" style={{ width: 120 }}>
            <IndustryArt identity={identityOf(slug, art)} className="tw:size-full" />
          </div>
          <div className="tw:min-w-0 tw:flex-1">
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-1.5"><StatusBadge tone={tone}>{word}</StatusBadge><Tags regulated={regulated} sensitive={sensitive} /></div>
            <h1 className="tw:m-0 tw:mt-1 tw:text-2xl tw:font-semibold">{name}</h1>
            <p className="tw:m-0 tw:text-muted-foreground">{BOOKING[booking]}. {n === 0 ? "No businesses yet." : `${n} businesses.`} Key <code>{slug}</code>.</p>
          </div>
          {owner && <Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]"><Icon name="flag" size="sm" /> Change launch status</Button>}
        </CardContent>
      </Card>
      <div role="tablist" aria-label={`${name} sections`} className="tw:flex tw:gap-1 tw:overflow-x-auto tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-1">
        {TABS.map((t) => (
          <button key={t} type="button" role="tab" aria-selected={t === tab}
            className={`tw:min-h-[var(--zella-tap-min)] tw:shrink-0 tw:rounded-[calc(var(--zella-radius-control)-2px)] tw:px-3 tw:text-sm ${t === tab ? "tw:bg-card tw:font-semibold tw:shadow-sm" : "tw:text-muted-foreground"}`}>{t}</button>
        ))}
      </div>
    </>
  );
}

function Facts({ rows }) {
  return (
    <dl className="tw:m-0 tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4 tw:gap-y-2 tw:text-sm">
      {rows.map(([k, v]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0 tw:min-w-0 tw:text-right">{v}</dd></div>)}
    </dl>
  );
}

function OverviewBody({ name }) {
  const [, , , booking, launch, regulated, sensitive, n] = byName(name);
  const closed = launch !== "launched";
  return (
    <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
        {closed && (
          <Alert><Icon name="lock" size="sm" /><AlertTitle>New businesses can't choose {name} yet</AlertTitle>
            <AlertDescription>It's a regulated industry and isn't launched. A Zella Voice owner launches it, or starts a pilot for chosen businesses, after legal review of calling, texting and recording.</AlertDescription></Alert>
        )}
        <Card>
          <CardHeader><H2>What every {name} business starts with</H2><CardDescription>Copied into a business when it's created. A business keeps anything it changed itself.</CardDescription></CardHeader>
          <CardContent>
            <Facts rows={[["Booking", BOOKING[booking]], ["Customers are called", name === "Healthcare" ? "Patients" : "Customers"], ["Team members are called", name === "Healthcare" ? "Providers" : "Technicians"],
              ["Modules offered", "10 of 10"], ["Automations on at start", name === "Healthcare" ? "8 of 10" : "6 of 8"], ["Safety lines", name === "Healthcare" ? "3 lines" : "2 lines"]]} />
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Businesses</H2><CardDescription>{n === 0 ? `No business uses ${name} yet.` : `${n} businesses use ${name}.`}</CardDescription>
            {n > 0 && <CardAction><Button variant="outline" size="sm" className="tw:min-h-[var(--zella-tap-min)]">See all</Button></CardAction>}</CardHeader>
          {n > 0 && (
            <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
              {[["Example Pipe Pros", "Live"], ["Example Rivera Plumbing", "Live"], ["Example Flow Fixers", "Setting up"]].map(([b, s]) => (
                <div key={b} className="tw:flex tw:items-center tw:justify-between tw:py-2 tw:first:pt-0"><span>{b}</span><StatusBadge tone={s === "Live" ? "success" : "neutral"}>{s}</StatusBadge></div>
              ))}
            </CardContent>
          )}
        </Card>
      </div>
      <div className="tw:flex tw:flex-col tw:gap-4">
        <Card>
          <CardHeader><H2>Privacy</H2></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">
            <Facts rows={[["Regulated", regulated ? "Yes" : "No"], ["Sensitive", sensitive ? "Yes" : "No"]]} />
            <p className="tw:m-0 tw:text-muted-foreground">{sensitive ? "Staff never see call transcripts; follow ups are drafts a person approves." : "Staff may see call transcripts."} Only a Zella Voice owner changes this, with a reason.</p>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Who changes what</H2></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
            <p className="tw:m-0"><span className="tw:font-medium">A Zella Voice owner:</span> launch status, sensitive, safety lines.</p>
            <p className="tw:m-0"><span className="tw:font-medium">Admins with configuration:</span> words, modules, records, automations, look.</p>
          </CardContent>
        </Card>
        <Card className="tw:border-[var(--zella-danger-border)]">
          <CardHeader><H2>Stop offering {name}</H2><CardDescription>New businesses can't choose it. Businesses already in it keep working. Recorded in Audit logs.</CardDescription></CardHeader>
          <CardContent><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]">Stop offering</Button></CardContent>
        </Card>
      </div>
    </div>
  );
}

export const KitIndustryPlumbing = () => <div className="tw:flex tw:flex-col tw:gap-4"><IndustryHead name="Plumbing" tab="Overview" /><OverviewBody name="Plumbing" /></div>;
export const KitIndustryHealthcare = () => <div className="tw:flex tw:flex-col tw:gap-4"><IndustryHead name="Healthcare" tab="Overview" /><OverviewBody name="Healthcare" /></div>;

export function KitIndustryLaunch() {
  const [to, setTo] = useState("pilot");
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <IndustryHead name="Healthcare" tab="Overview" />
      <div className="tw:fixed tw:inset-0 tw:z-40 tw:bg-[var(--zella-scrim)]" aria-hidden="true" />
      <div role="dialog" aria-modal="true" aria-labelledby="ls-t" className="tw:fixed tw:left-1/2 tw:top-1/2 tw:z-50 tw:w-[min(520px,calc(100vw-32px))] tw:-translate-x-1/2 tw:-translate-y-1/2">
        <Card>
          <CardHeader><CardTitle><h2 id="ls-t" className="tw:m-0 tw:text-lg tw:font-semibold">Change Healthcare's launch status</h2></CardTitle>
            <CardDescription>Now: Not launched. Only a Zella Voice owner changes this. Recorded in Audit logs with your reason.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-4">
            <RadioGroup value={to} onValueChange={setTo} className="tw:gap-0">
              {[["not_launched", "Not launched", "No new business can choose it."], ["pilot", "Pilot", "Only businesses you mark as pilots can choose it."], ["launched", "Launched", "Every new business can choose it."]].map(([v, t, d]) => (
                <label key={v} htmlFor={`ls-${v}`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:py-2">
                  <RadioGroupItem id={`ls-${v}`} value={v} className="tw:mt-1" /><span><span className="tw:font-medium">{t}</span><span className="tw:block tw:text-sm tw:text-muted-foreground">{d}</span></span>
                </label>
              ))}
            </RadioGroup>
            <label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:gap-3 tw:text-sm"><Checkbox className="tw:mt-0.5" defaultChecked />
              <span>Legal review of calling, texting and recording for Healthcare is done. (Needed for a regulated industry.)</span></label>
            <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="ls-why">Reason</Label><Textarea id="ls-why" rows={2} defaultValue="Pilot with Example Family Clinic after counsel's review on Dec 18, 2026." /></div>
            <div className="tw:flex tw:justify-end tw:gap-2"><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]">Cancel</Button><Button className="tw:min-h-[var(--zella-tap-min)]">Change to Pilot</Button></div>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

function SaveBar({ note }) {
  return (
    <div className="tw:sticky tw:bottom-4 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:bg-card tw:p-4 tw:shadow-[var(--zella-shadow-md)]">
      <span className="tw:text-sm">{note}</span>
      <span className="tw:flex tw:gap-2"><Button variant="outline" className="tw:min-h-[var(--zella-tap-min)]">Discard</Button><Button className="tw:min-h-[var(--zella-tap-min)]">Save changes</Button></span>
    </div>
  );
}

const WORDS = [["Customer", "Customer", "Customers"], ["Team member", "Technician", "Technicians"], ["Service", "Plumbing Service", "Plumbing Services"], ["Appointment", "Service Call", "Service Calls"], ["Job", "Plumbing Job", "Plumbing Jobs"], ["Visit", "Service Visit", "Service Visits"]];
export function KitIndustryWords() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <IndustryHead name="Plumbing" tab="Words" />
      <Card>
        <CardHeader><H2>Words</H2><CardDescription>What a Plumbing business calls things in its CRM and on calls. A business keeps any word it changed itself.</CardDescription></CardHeader>
        <CardContent className="tw:overflow-x-auto">
          <Table>
            <TableHeader><TableRow><TableHead>Thing</TableHead><TableHead>One</TableHead><TableHead>Many</TableHead></TableRow></TableHeader>
            <TableBody>{WORDS.map(([t, one, many]) => (
              <TableRow key={t}><TableCell className="tw:font-medium">{t}</TableCell>
                <TableCell><Input aria-label={`${t}, one`} defaultValue={one} className="tw:min-h-[var(--zella-tap-min)]" /></TableCell>
                <TableCell><Input aria-label={`${t}, many`} defaultValue={t === "Service" ? "Plumbing services" : many} className="tw:min-h-[var(--zella-tap-min)]" /></TableCell></TableRow>
            ))}</TableBody>
          </Table>
        </CardContent>
      </Card>
      <SaveBar note="1 word changed. New Plumbing businesses get it; the 14 existing ones keep their own words unless they never changed them." />
    </div>
  );
}

const HC_SAFETY = `- You are not a clinician: never diagnose, advise on treatment, medication or symptoms, or say whether something is serious. For urgent symptoms, follow the emergency step above; otherwise book a visit or offer a callback from the team.
- Do not promise insurance coverage or outcomes.
- Confirm the caller's identity before discussing anything about a patient. Never give test results; take a callback request for a clinician. Never put health details in a text message.`;
export function KitIndustryAi() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <IndustryHead name="Healthcare" tab="AI receptionist" />
      <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-2">
        <Card>
          <CardHeader><H2>How the AI receptionist talks</H2><CardDescription>What a new Healthcare business's AI receptionist starts with.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            {[["Greeting", "Thank you for calling. You're speaking with the Zella Voice AI receptionist. How can I assist you today?"], ["The caller is a", "Patient"], ["The team member is a", "Provider"], ["A booking is a", "Appointment"], ["The main service is", "Care Service"]].map(([l, v]) => (
              <div key={l} className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor={`ai-${l}`}>{l}</Label>
                {l === "Greeting" ? <Textarea id={`ai-${l}`} rows={2} defaultValue={v} /> : <Input id={`ai-${l}`} defaultValue={v} className="tw:min-h-[var(--zella-tap-min)]" />}</div>
            ))}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Safety lines</H2><CardDescription>What the AI receptionist must never say or do in Healthcare. Every call uses them. Only a Zella Voice owner changes them.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-3">
            <Textarea aria-label="Safety lines" rows={9} defaultValue={HC_SAFETY} />
            <label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-start tw:gap-3 tw:text-sm"><Checkbox className="tw:mt-0.5" />
              <span>Legal review of these lines is done. (Needed for a regulated industry.)</span></label>
            <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="sl-why">Reason</Label><Input id="sl-why" placeholder="Why these lines change" className="tw:min-h-[var(--zella-tap-min)]" /></div>
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Saving reaches every Healthcare business's next call. Recorded in Audit logs with the lines before and after.</p>
            <div><Button className="tw:min-h-[var(--zella-tap-min)]" disabled>Save safety lines</Button></div>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

export function KitIndustryModules() {
  const [off, setOff] = useState(new Set(["ai-sales"]));
  const used = { "ai-receptionist": 14, calls: 14, calendar: 12, "ai-appointments": 11, sms: 13, email: 9, "ai-follow-up": 8, automations: 10, "ai-sales": 4, "ai-support": 6 };
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <IndustryHead name="Plumbing" tab="Modules" />
      <Card className="tw:gap-0 tw:py-0">
        <CardHeader className="tw:border-b tw:py-4"><H2>Modules</H2><CardDescription>What Plumbing businesses can use. Switching one off removes it at once from every Plumbing business that has it on; nothing is deleted.</CardDescription></CardHeader>
        <ul className="tw:m-0 tw:list-none tw:divide-y tw:p-0">
          {MODULES.map(([slug, name, desc]) => (
            <li key={slug} className="tw:flex tw:items-center tw:gap-4 tw:px-6 tw:py-3">
              <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{desc}. On for {used[slug]} businesses.</div></div>
              <Switch aria-label={`Offer ${name}`} checked={!off.has(slug)} onCheckedChange={(v) => setOff((s) => { const n = new Set(s); if (v) n.delete(slug); else n.add(slug); return n; })} />
            </li>
          ))}
        </ul>
      </Card>
      <Alert variant="destructive"><Icon name="warning" size="sm" /><AlertTitle>AI Sales will be switched off for 4 Plumbing businesses</AlertTitle>
        <AlertDescription>They lose it as soon as you save. Their data is kept. Give a reason; it goes in Audit logs.</AlertDescription></Alert>
      <div className="tw:flex tw:flex-col tw:gap-1"><Label htmlFor="m-why">Reason</Label><Input id="m-why" placeholder="Why it's switched off" className="tw:min-h-[var(--zella-tap-min)]" /></div>
      <SaveBar note="9 of 10 modules offered." />
    </div>
  );
}

// ---------- Modules & features ----------
export function KitModulesPage() {
  const used = { "ai-receptionist": 98, calls: 98, calendar: 86, "ai-appointments": 74, sms: 91, email: 70, "ai-follow-up": 52, automations: 77, "ai-sales": 21, "ai-support": 33 };
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-3">
        <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Modules & features</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Every module on Zella Voice: which industries offer it and how many businesses have it on. Modules are changed on each industry's page.</p></div>
      </div>
      <div className="tw:grid tw:grid-cols-3 tw:gap-2 tw:sm:gap-4">
        {[["Modules", "10"], ["Offered in every industry", "10 of 10"], ["Businesses", "98"]].map(([k, v]) => (
          <Card key={k} className="tw:gap-1 tw:px-4 tw:py-4 tw:sm:px-6"><div className="tw:text-sm tw:text-muted-foreground">{k}</div><div className="tw:text-2xl tw:font-semibold tw:tabular-nums">{v}</div></Card>
        ))}
      </div>
      <Card className="tw:gap-0 tw:py-0">
        <div className="tw:overflow-x-auto">
          <Table>
            <TableHeader><TableRow><TableHead>Module</TableHead><TableHead>Offered in</TableHead><TableHead className="tw:text-right">Businesses with it on</TableHead><TableHead><span className="tw:sr-only">Open</span></TableHead></TableRow></TableHeader>
            <TableBody>{MODULES.map(([slug, name, desc]) => (
              <TableRow key={slug}>
                <TableCell><div className="tw:font-medium">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{desc}</div></TableCell>
                <TableCell>All 28 industries</TableCell>
                <TableCell className="tw:text-right tw:tabular-nums">{used[slug]} of 98</TableCell>
                <TableCell className="tw:text-right"><Button variant="outline" size="sm" className="tw:min-h-[var(--zella-tap-min)]" aria-label={`Where ${name} is used`}>Where it's used</Button></TableCell>
              </TableRow>
            ))}</TableBody>
          </Table>
        </div>
      </Card>
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">Mock up: the 10 modules and "all 28 industries" are production's; business counts are examples.</p>
    </div>
  );
}
