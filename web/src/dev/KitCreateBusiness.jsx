// Mock-up only: Create a business, on the kit's Onboarding Screen 2 (code read from the kit: one split card, a dark panel listing the steps as done, current or
// still to do, beside the step's form) and its label-left Form Layouts. Its own look: not the business page's profile,
// not Industries' project layout (the owner, 14 Dec 2026).
//   /dev/mockups/create-new        a new business: step 1, nothing saved yet
//   /dev/mockups/create-plan       coming back to a half-finished one: Plan and pricing, 7 of 11 done
//   /dev/mockups/create-review     Review: what is set, and what still blocks finishing
// The 12 steps and 5 groups are the wizard's own (wizardProgress.js WIZARD_STEPS, wizard/groups.js SETUP_GROUPS). Plan
// names and prices are the owner's price list (Core, Nova, Apex, Custom). Example business data only.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const GROUPS = [
  ["Business", [["business", "Business"]]],
  ["Owner", [["owner", "Owner and verification"]]],
  ["Phone number", [["integrations", "Phone and integrations", true]]],
  ["AI receptionist", [["receptionist", "AI receptionist"], ["operations", "Hours and services"], ["team", "Team", true]]],
  ["Before calls", [["automations", "Automations"], ["crm", "CRM setup", true], ["plan", "Plan and pricing"], ["addons", "Add ons", true], ["review", "Review"]]],
];
const ORDER = GROUPS.flatMap(([, steps]) => steps.map(([k]) => k));
const COUNT = 11;   // 12 with Locations, which shows only when the business may have more than one (not this one)

// done, current, attention, todo
function StepRail({ title, line, states, current }) {
  const done = Object.values(states).filter((s) => s === "done").length;
  return (
    <aside aria-label="Setup steps" className="tw:hidden tw:flex-col tw:gap-6 tw:bg-[var(--zella-primary)] tw:p-6 tw:text-[var(--zella-on-primary)] tw:lg:flex">
      <div>
        <div className="tw:text-xs tw:uppercase tw:tracking-wide tw:opacity-70">Create a business</div>
        <div className="tw:mt-1 tw:text-lg tw:font-semibold">{title}</div>
        <div className="tw:text-sm tw:opacity-70">{line}</div>
      </div>
      <div>
        <div className="tw:mb-1.5 tw:flex tw:justify-between tw:text-sm"><span className="tw:opacity-70">Steps done</span><span>{done} of {COUNT}</span></div>
        <div className="tw:h-1.5 tw:overflow-hidden tw:rounded-full tw:bg-white/15"><div className="tw:h-full tw:bg-white" style={{ width: `${(done / COUNT) * 100}%` }} /></div>
      </div>
      <nav className="tw:flex tw:flex-col tw:gap-4">
        {GROUPS.map(([g, steps]) => (
          <div key={g}>
            <div className="tw:mb-1 tw:text-xs tw:uppercase tw:tracking-wide tw:opacity-60">{g}</div>
            <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">
              {steps.map(([key, label, optional]) => {
                const s = states[key] ?? "todo", here = key === current, n = ORDER.indexOf(key) + 1;
                return (
                  <li key={key}>
                    <a href={`#${key}`} aria-current={here ? "step" : undefined}
                      className={`tw:flex tw:min-h-10 tw:items-center tw:gap-2.5 tw:rounded-[var(--zella-radius-control)] tw:px-2 tw:text-sm tw:text-inherit tw:no-underline ${here ? "tw:bg-white/10 tw:font-semibold" : ""}`}>
                      <span aria-hidden="true" className={`tw:flex tw:size-5 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-[11px] ${
                        s === "done" ? "tw:bg-white tw:text-[var(--zella-primary)]" : here ? "tw:border-2 tw:border-[var(--zella-live)] tw:font-semibold" : s === "attention" ? "tw:bg-[var(--zella-warning)] tw:text-white" : "tw:border tw:border-white/25 tw:text-white/50"}`}>
                        {s === "done" ? <Icon name="check" className="tw:text-[14px]!" /> : s === "attention" ? "!" : n}
                      </span>
                      <span className="tw:flex-1">{label}</span>
                      {s === "attention" ? <span className="tw:text-xs tw:text-[var(--zella-warning-border)]">Needs you</span> : optional && s !== "done" ? <span className="tw:text-xs tw:opacity-60">Optional</span> : null}
                    </a>
                  </li>
                );
              })}
            </ol>
          </div>
        ))}
      </nav>
    </aside>
  );
}

function Row({ label, hint, children }) {
  return (
    <div className="tw:grid tw:gap-2 tw:border-t tw:px-5 tw:py-4 tw:first:border-t-0 tw:md:grid-cols-[minmax(0,1fr)_minmax(0,1.6fr)] tw:md:gap-6">
      <div><div className="tw:text-sm tw:font-medium">{label}</div>{hint && <div className="tw:text-sm tw:text-muted-foreground">{hint}</div>}</div>
      <div className="tw:min-w-0">{children}</div>
    </div>
  );
}
const Select = ({ label, value }) => (
  <button type="button" aria-label={label} className="tw:flex tw:h-10 tw:w-full tw:items-center tw:justify-between tw:rounded-[var(--zella-radius-control)] tw:border tw:border-[var(--zella-border-strong)] tw:bg-card tw:px-3 tw:text-sm">
    <span className={value ? "" : "tw:text-muted-foreground"}>{value || "Choose…"}</span><Icon name="expand_more" size="sm" />
  </button>
);

function Frame({ rail, step, label, children }) {
  return (
    <Card className="tw:grid tw:gap-0 tw:overflow-hidden tw:py-0 tw:shadow-none tw:lg:grid-cols-[18rem_minmax(0,1fr)]">
      {rail}
      <div className="tw:flex tw:min-w-0 tw:flex-col">
        {/* phones: the step list is hidden, as in the kit; where you are stays visible */}
        <div className="tw:flex tw:flex-col tw:gap-2 tw:border-b tw:px-5 tw:py-3 tw:lg:hidden">
          <div className="tw:flex tw:justify-between tw:text-sm"><span>{label}</span><span className="tw:text-muted-foreground">Step {step} of {COUNT}</span></div>
          <div className="tw:h-1.5 tw:overflow-hidden tw:rounded-full tw:bg-[var(--zella-subtle)]"><div className="tw:h-full tw:bg-[var(--zella-primary)]" style={{ width: `${(step / COUNT) * 100}%` }} /></div>
        </div>
        {children}
      </div>
    </Card>
  );
}
function Footer({ left, primary, secondary }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:bg-[var(--zella-alt)] tw:px-5 tw:py-3 tw:text-sm tw:text-muted-foreground">
      <span>{left}</span>
      <div className="tw:flex tw:gap-2">{secondary}{primary}</div>
    </div>
  );
}

// ---------- 1. a new business: step 1 ----------
export function KitCreateNew() {
  return (
    <Frame step={1} label="Business" rail={<StepRail title="New business" line="Nothing saved yet" states={{}} current="business" />}>
      <section className="tw:flex tw:flex-col">
        <CardHeader className="tw:py-5">
          <div className="tw:text-sm tw:text-muted-foreground">Step 1 of {COUNT}</div>
          <CardTitle><h1 className="tw:m-0 tw:text-xl tw:font-semibold">Business</h1></CardTitle>
          <CardDescription>Who the business is. The industry decides its words, modules and AI receptionist wording.</CardDescription>
        </CardHeader>
        <Row label="Business name" hint="As callers know it"><Input aria-label="Business name" placeholder="Example Rivera Plumbing" /></Row>
        <Row label="Industry" hint="Only launched industries are offered. A pilot industry needs a chosen pilot business.">
          <Select label="Industry" value="" />
        </Row>
        <Row label="Legal name" hint="Optional"><Input aria-label="Legal name" placeholder="Example Rivera Plumbing LLC" /></Row>
        <Row label="Country and time zone" hint="The United States only at launch">
          <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2"><Select label="Country" value="United States" /><Select label="Time zone" value="" /></div>
        </Row>
        <Row label="Business phone and email" hint="Where the business can be reached; not the Zella Voice number">
          <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2"><Input aria-label="Business phone" placeholder="(555) 555-0140" /><Input aria-label="Business email" placeholder="office@example.com" /></div>
        </Row>
        <Row label="Website" hint="Optional"><Input aria-label="Website" placeholder="https://example.com" /></Row>
        <Row label="Address" hint="Street, city, state and ZIP code">
          <div className="tw:grid tw:gap-2"><Input aria-label="Street address" placeholder="100 Example Street" />
            <div className="tw:grid tw:gap-2 tw:sm:grid-cols-[2fr_1fr_1fr]"><Input aria-label="City" placeholder="Brooklyn" /><Select label="State" value="" /><Input aria-label="ZIP code" placeholder="11201" /></div></div>
        </Row>
        <Footer left="Nothing is saved until you continue." secondary={<Button variant="outline">Cancel</Button>}
          primary={<Button disabled>Create draft and continue <Icon name="arrow_forward" size="sm" /></Button>} />
      </section>
    </Frame>
  );
}

// ---------- 2. coming back: Plan and pricing ----------
const HALF = { business: "done", owner: "attention", integrations: "done", receptionist: "done", operations: "done", team: "done", automations: "done", crm: "done" };
const PLANS = [
  ["Core", "$239", "a month", ["200 AI minutes", "400 texts"], false],
  ["Nova", "$499", "a month", ["600 AI minutes", "800 texts"], true],
  ["Apex", "$1,099", "a month", ["1,750 AI minutes", "1,750 texts"], false],
  ["Custom", "From $2,499", "a month, quoted", ["Built for this business", "Needs approval"], false],
];
export function KitCreatePlan() {
  return (
    <Frame step={9} label="Plan and pricing" rail={<StepRail title="Example Rivera Plumbing" line="Plumbing · Saved 2 minutes ago" states={HALF} current="plan" />}>
      <div className="tw:mx-5 tw:mt-5 tw:flex tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-4 tw:text-sm">
        <Icon name="error" size="sm" className="tw:text-[var(--zella-warning)]" />
        <div className="tw:flex-1"><strong>Owner and verification needs you.</strong> The owner's photo ID isn't uploaded yet. You can carry on; it must be done before finishing.</div>
        <Button variant="outline" size="sm">Go to step</Button>
      </div>
      <section className="tw:flex tw:flex-col">
        <CardHeader className="tw:py-5">
          <div className="tw:text-sm tw:text-muted-foreground">Step 9 of {COUNT}</div>
          <CardTitle><h1 className="tw:m-0 tw:text-xl tw:font-semibold">Plan and pricing</h1></CardTitle>
          <CardDescription>What the business pays each month. Nothing is charged until the business goes live and its first payment is taken.</CardDescription>
        </CardHeader>
        <div className="tw:grid tw:gap-3 tw:px-5 tw:pb-5 tw:sm:grid-cols-2 tw:xl:grid-cols-4" role="radiogroup" aria-label="Plan">
          {PLANS.map(([name, price, per, lines, picked]) => (
            <button key={name} type="button" role="radio" aria-checked={picked}
              className={`tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:p-4 tw:text-left ${picked ? "tw:border-2 tw:border-[var(--zella-primary)]" : "tw:border-[var(--zella-border)]"}`}>
              <span className="tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">{name}</span>
                <span aria-hidden="true" className={`tw:size-4 tw:rounded-full tw:border-2 ${picked ? "tw:border-[5px] tw:border-[var(--zella-primary)]" : "tw:border-[var(--zella-border-strong)]"}`} /></span>
              <span><span className="tw:text-2xl tw:font-semibold">{price}</span> <span className="tw:text-sm tw:text-muted-foreground">{per}</span></span>
              <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0 tw:text-sm tw:text-muted-foreground">
                {lines.map((l) => <li key={l} className="tw:flex tw:gap-1.5"><Icon name="check" size="sm" />{l}</li>)}
              </ul>
            </button>
          ))}
        </div>
        <Row label="Setup fee" hint="From the price list for Nova"><span className="tw:text-sm">As on the price list, charged with the first payment</span></Row>
        <Row label="Discount" hint="Optional. Needs a second admin's approval"><Button variant="outline" size="sm"><Icon name="add" size="sm" /> Ask for a discount</Button></Row>
        <Footer left="Nova chosen, not saved yet." secondary={<Button variant="outline"><Icon name="arrow_back" size="sm" /> Back</Button>}
          primary={<Button>Save plan and continue <Icon name="arrow_forward" size="sm" /></Button>} />
      </section>
    </Frame>
  );
}

// ---------- 3. Review ----------
const REVIEW = [
  ["Business", "Example Rivera Plumbing · Plumbing · Eastern Time (New York)", "done"],
  ["Owner and verification", "Daniel Rivera, invitation sent. Photo ID not uploaded", "attention"],
  ["Phone and integrations", "New Zella Voice number, Google Calendar connected", "done"],
  ["AI receptionist", "Riley: greeting, 3 services, 5 questions and answers", "done"],
  ["Hours and services", "Mon to Fri 8 AM to 6 PM, Sat 9 AM to 1 PM", "done"],
  ["Team", "2 staff invited", "done"],
  ["Automations", "Appointment reminders and Missed call recovery on", "done"],
  ["CRM setup", "Industry words and records", "done"],
  ["Plan and pricing", "Nova, $499 a month", "done"],
  ["Add ons", "None", "done"],
];
export function KitCreateReview() {
  const states = { ...HALF, plan: "done", addons: "done" };
  return (
    <Frame step={11} label="Review" rail={<StepRail title="Example Rivera Plumbing" line="Plumbing · Saved just now" states={states} current="review" />}>
      <section className="tw:flex tw:flex-col">
        <CardHeader className="tw:py-5">
          <div className="tw:text-sm tw:text-muted-foreground">Step 11 of {COUNT}</div>
          <CardTitle><h1 className="tw:m-0 tw:text-xl tw:font-semibold">Review</h1></CardTitle>
          <CardDescription>Everything this business starts with. Finishing makes it ready for its test call; it doesn't go live or charge anything.</CardDescription>
          <CardAction><StatusBadge tone="warning">1 thing left</StatusBadge></CardAction>
        </CardHeader>
        <div className="tw:mx-5 tw:mb-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:p-4">
          <div className="tw:mb-2 tw:text-sm tw:font-semibold">Before you can finish</div>
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">
            <li className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span className="tw:flex tw:gap-2"><Icon name="radio_button_unchecked" size="sm" className="tw:text-[var(--zella-warning)]" />Upload the required documents.</span><Button variant="ghost" size="sm">Owner and verification</Button></li>
          </ul>
        </div>
        <ul className="tw:m-0 tw:list-none tw:p-0">
          {REVIEW.map(([s, what, st]) => (
            <li key={s} className="tw:flex tw:items-center tw:gap-3 tw:border-t tw:px-5 tw:py-3">
              <Icon name={st === "done" ? "check_circle" : "error"} size="sm" className={st === "done" ? "tw:text-[var(--zella-success)]" : "tw:text-[var(--zella-warning)]"} />
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:text-sm tw:font-medium">{s}</span><span className="tw:text-sm tw:text-muted-foreground">{what}</span></span>
              <Button variant="ghost" size="sm">Edit</Button>
            </li>
          ))}
        </ul>
        <Footer left="Saved just now." secondary={<Button variant="outline"><Icon name="arrow_back" size="sm" /> Back</Button>}
          primary={<Button disabled title="Upload the required documents first">Finish setup</Button>} />
      </section>
    </Frame>
  );
}
