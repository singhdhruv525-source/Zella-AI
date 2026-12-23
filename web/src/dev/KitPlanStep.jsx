// Mock-up: Create a business, Plan and pricing, now step 2 right after Business (owner, 15 Dec 2026, D-311: "plan step
// should come at very first bcz there are phone number locsation everything is according to the plan"). Built from the
// owner's shadcn UI Kit: Pricing Table 4 (billing tabs, a radio list of plans beside a card for the chosen plan), Card,
// Switch, Checkbox, Field and Alert. Every number is production's price list v11 (read only, 15 Dec 2026); the built
// step reads them from the database (zella_admin_plan_get). Not part of the app: shown at /dev/mockups/create-plan.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Separator } from "@/components/ui/separator";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const n = (v) => v.toLocaleString("en-US");
// price list v11, production (read only, 15 Dec 2026)
const PLANS = {
  core: { name: "Core", month: 239, year: 2390, setup: 199, minutes: 200, texts: 400, emails: 1000, users: 2, contacts: 1000, numbers: 1, locations: 1, voices: 2, calls: 2, runs: 1000, recording: "$19 a month add on", texting: "$19 a month add on", packs: "Essentials included. Follow up Plus, Win back and recall, Membership and package are add ons.", live: "3 business days" },
  nova: { name: "Nova", month: 499, year: 4990, setup: 349, minutes: 600, texts: 800, emails: 2500, users: 5, contacts: 10000, numbers: 1, locations: 1, voices: 6, calls: 5, runs: 2500, recording: "Included, kept 30 days", texting: "$19 a month add on", packs: "Essentials, Follow up Plus, Win back and recall, Membership and package included.", live: "5 business days" },
  apex: { name: "Apex", month: 1099, year: 10990, setup: 799, minutes: 1750, texts: 1750, emails: 5000, users: "Unlimited", contacts: 50000, numbers: 3, locations: 3, voices: 12, calls: 10, runs: 6000, recording: "Included, kept 90 days", texting: "Included", packs: "Every pack included, with AI call back.", live: "7 business days" },
  custom: { name: "Custom", month: 2499, year: 24990, setup: 1999, minutes: 4000, texts: 3500, emails: 10000, users: "Unlimited", contacts: 100000, numbers: 5, locations: 5, voices: 12, calls: 20, runs: null, recording: "Included, kept 365 days", texting: "Set in this Custom plan", packs: "Every pack included, with AI call back.", live: "10 to 15 business days" },
};
const STATES = [["choose", "Nothing chosen"], ["chosen", "Chosen"], ["saving", "Saving"], ["saved", "Saved"], ["approval", "Custom waiting"], ["stripe", "Pays through Stripe"]];

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, t]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} onClick={() => onChange(k)}>{t}</Button>)}
    </div>
  );
}

// one plan in the radio list: name, what it is for in a line, its price
function PlanOption({ id, plan, yearly, disabled }) {
  return (
    <Label htmlFor={`plan-${id}`} className="tw:flex tw:min-h-[64px] tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:bg-card tw:p-4 tw:font-normal tw:leading-normal tw:transition-colors tw:hover:bg-[var(--zella-subtle)] tw:has-[[data-state=checked]]:border-[var(--zella-live)] tw:has-[[data-state=checked]]:bg-[var(--zella-primary-soft)]">
      <RadioGroupItem value={id} id={`plan-${id}`} disabled={disabled} />
      <div className="tw:flex tw:min-w-0 tw:flex-1 tw:items-center tw:justify-between tw:gap-3">
        <div className="tw:min-w-0">
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span className="tw:font-semibold">{plan.name}</span>{id === "custom" && <StatusBadge tone="neutral">Needs approval</StatusBadge>}</div>
          <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{n(plan.minutes)} AI minutes, {typeof plan.users === "number" ? `${plan.users} users` : "unlimited users"}, {plan.locations} {plan.locations === 1 ? "location" : "locations"}</p>
        </div>
        <div className="tw:shrink-0 tw:text-right tw:whitespace-nowrap">
          <span className="tw:text-lg tw:font-semibold tw:tabular-nums">{id === "custom" ? "From " : ""}${n(yearly ? plan.year : plan.month)}</span>
          <span className="tw:block tw:text-xs tw:text-muted-foreground">a {yearly ? "year" : "month"}</span>
        </div>
      </div>
    </Label>
  );
}

// what the plan sets for the steps after this one: the reason the plan comes second
function NextSteps({ plan }) {
  const rows = [
    ["call", "Phone number", `${plan.numbers} ${plan.numbers === 1 ? "number" : "numbers"} included, up to ${plan.calls} calls at once`],
    ["store", "Locations", `${plan.locations} ${plan.locations === 1 ? "location" : "locations"} included`],
    ["support_agent", "AI receptionist", `${plan.voices} AI voices. Call recordings and transcripts: ${plan.recording.toLowerCase()}`],
    ["group", "Team", typeof plan.users === "number" ? `${plan.users} users` : "Unlimited users"],
    ["bolt", "Automations", `${plan.runs ? `Up to ${n(plan.runs)} runs a month. ` : ""}${plan.packs}`],
    ["sms", "Two way AI texting", plan.texting],
  ];
  return (
    <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
      {rows.map(([icon, step, text]) => (
        <li key={step} className="tw:flex tw:gap-3">
          <span className="tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
          <div className="tw:min-w-0"><p className="tw:m-0 tw:text-sm tw:font-medium">{step}</p><p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{text}</p></div>
        </li>
      ))}
    </ul>
  );
}

function PlanDetail({ id, plan, yearly }) {
  const price = yearly ? plan.year : plan.month;
  return (
    <Card>
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-lg tw:font-semibold">{plan.name}</h2></CardTitle>
        <CardDescription>{id === "custom" ? "For larger businesses: 10 or more users, with 4 or more locations or 3,000 or more AI minutes a month. A Zella Voice owner approves the price." : "Every plan includes the AI receptionist and the CRM."}</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-5">
        <div>
          <p className="tw:m-0 tw:flex tw:items-baseline tw:gap-1"><span className="tw:text-3xl tw:font-semibold tw:tracking-[-0.025em] tw:tabular-nums">{id === "custom" ? "From " : ""}${n(price)}</span><span className="tw:text-sm tw:text-muted-foreground">a {yearly ? "year" : "month"}</span></p>
          <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">${n(plan.setup)} setup fee, once. Live in {plan.live} after setup.</p>
        </div>
        <div className="tw:grid tw:grid-cols-2 tw:gap-x-4 tw:gap-y-2 tw:text-sm">
          {[["AI minutes a month", plan.minutes], ["Texts a month", plan.texts], ["Emails a month", plan.emails], ["CRM contacts", plan.contacts]].map(([k, v]) => (
            <div key={k} className="tw:flex tw:flex-col"><span className="tw:font-semibold tw:tabular-nums">{n(v)}</span><span className="tw:text-[13px] tw:text-muted-foreground">{k}</span></div>
          ))}
        </div>
        <Separator />
        <div className="tw:flex tw:flex-col tw:gap-3">
          <h3 className="tw:m-0 tw:text-sm tw:font-semibold">What it sets for the next steps</h3>
          <NextSteps plan={plan} />
        </div>
      </CardContent>
    </Card>
  );
}

function CustomForm() {
  return (
    <Card>
      <CardHeader>
        <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">This business's Custom plan</h2></CardTitle>
        <CardDescription>Sent to a Zella Voice owner to approve. Nothing is charged until it is approved.</CardDescription>
      </CardHeader>
      <CardContent>
        <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          {[["Price a month", "$2,499"], ["Setup fee", "$1,999"], ["AI minutes a month", "4,000"], ["Texts a month", "3,500"], ["Locations", "5"], ["Phone numbers", "5"]].map(([l, v]) => (
            <Field key={l}><FieldLabel htmlFor={`c-${l}`}>{l}</FieldLabel><Input id={`c-${l}`} defaultValue={v} inputMode="numeric" /></Field>
          ))}
          <Field orientation="horizontal" className="tw:sm:col-span-2">
            <Switch id="c-texting" defaultChecked />
            <div className="tw:flex tw:flex-col tw:gap-0.5"><FieldLabel htmlFor="c-texting">Two way AI texting included</FieldLabel><FieldDescription>Set for this business only (owner, 15 Dec 2026).</FieldDescription></div>
          </Field>
        </FieldGroup>
      </CardContent>
    </Card>
  );
}

function Options({ id }) {
  return (
    <Card>
      <CardHeader><CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Options</h2></CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-5">
        <Field orientation="horizontal" className="tw:justify-between">
          <div className="tw:flex tw:flex-col tw:gap-0.5"><FieldLabel htmlFor="o-trial">Free trial</FieldLabel><FieldDescription>Offer only when the customer asks. The owner adds a card at signup; nothing is charged until the trial ends.</FieldDescription></div>
          <Switch id="o-trial" />
        </Field>
        <Separator />
        <Field>
          <FieldLabel>Receptionist languages</FieldLabel>
          <FieldDescription>English, Spanish or both, on every plan.</FieldDescription>
          <div className="tw:flex tw:flex-wrap tw:gap-4">
            {["English", "Spanish"].map((l) => <Label key={l} className="tw:flex tw:min-h-[44px] tw:items-center tw:gap-2 tw:font-normal"><Checkbox defaultChecked={l === "English"} />{l}</Label>)}
          </div>
        </Field>
        {id !== "custom" && (<>
          <Separator />
          <Field className="tw:max-w-[320px]">
            <FieldLabel htmlFor="o-discount">Discount on the plan fee</FieldLabel>
            <Input id="o-discount" placeholder="None" inputMode="numeric" />
            <FieldDescription>The plan fee only, never the setup fee, usage or add ons. A Zella Voice owner approves every discount.</FieldDescription>
          </Field>
        </>)}
      </CardContent>
    </Card>
  );
}

// what the owner pays, and the step's one action
function Summary({ id, plan, yearly, state }) {
  const busy = state === "saving";
  const price = plan ? (yearly ? plan.year : plan.month) : 0;
  return (
    <Card className="tw:lg:sticky tw:lg:top-4">
      <CardHeader><CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">What the owner pays</h2></CardTitle></CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-2 tw:text-sm">
        {!plan ? <p className="tw:m-0 tw:text-muted-foreground">Choose a plan to see what the owner pays.</p> : (<>
          <div className="tw:flex tw:justify-between"><span>{plan.name}, {yearly ? "yearly" : "monthly"}</span><span className="tw:tabular-nums">${n(price)}</span></div>
          <div className="tw:flex tw:justify-between"><span>Setup fee, once</span><span className="tw:tabular-nums">${n(plan.setup)}</span></div>
          <Separator />
          <div className="tw:flex tw:justify-between tw:font-semibold"><span>First invoice</span><span className="tw:tabular-nums">${n(price + plan.setup)}</span></div>
          <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Then ${n(price)} a {yearly ? "year" : "month"}. Extra minutes are $0.40 each. Nothing is charged until the owner signs up.</p>
        </>)}
      </CardContent>
      <CardFooter className="tw:flex-col tw:items-stretch tw:gap-2 tw:border-t tw:border-border">
        {state === "saved" ? <p role="status" className="tw:m-0 tw:flex tw:items-center tw:gap-1.5 tw:text-[13px] tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Saved just now.</p>
          : <p role="status" className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{busy ? "Saving the plan" : plan ? "Not saved yet" : "Choose a plan first."}</p>}
        <Button disabled={!plan || busy || state === "stripe"}>{busy && <Spinner label="Saving" />}{busy ? "Saving" : id === "custom" ? "Send for approval and continue" : "Save plan and continue"}</Button>
      </CardFooter>
    </Card>
  );
}

export function KitPlanStep() {
  const [state, setState] = useState("chosen");
  const [billing, setBilling] = useState("monthly");
  const [id, setId] = useState("core");
  const yearly = billing === "yearly";
  const chosen = state === "choose" ? "" : state === "approval" ? "custom" : id;
  const plan = PLANS[chosen] ?? null;
  const locked = state === "stripe" || state === "saving";
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-xs tw:text-muted-foreground">Mockup controls (not part of the screen)</span>
        <Switcher value={state} onChange={setState} options={STATES} label="State" />
      </div>

      <div>
        <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Step 2 of 12</p>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">Plan and pricing</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">The plan decides what the next steps offer: phone numbers, locations, the team, automations and more.</p>
      </div>

      {state === "stripe" && (
        <Alert><Icon name="lock" /><AlertTitle>You can view this plan but not change it here</AlertTitle>
          <AlertDescription><p className="tw:m-0">This business pays through Stripe. Change its plan from the business's Billing tab.</p><Button variant="outline" size="sm" className="tw:mt-2">Open the Billing tab</Button></AlertDescription></Alert>
      )}
      {state === "approval" && (
        <Alert><Icon name="schedule" /><AlertTitle>Custom plan waiting for approval</AlertTitle>
          <AlertDescription>Sent Dec 15 at 2:40 PM. A Zella Voice owner approves it; until then the next steps offer what every plan includes.</AlertDescription></Alert>
      )}

      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_320px]">
        <div className="tw:flex tw:flex-col tw:gap-6">
          <Card>
            <CardHeader>
              <CardTitle><h2 className="tw:m-0 tw:text-base tw:font-semibold">Choose a plan</h2></CardTitle>
              <CardDescription>Price list v11.</CardDescription>
            </CardHeader>
            <CardContent className="tw:grid tw:items-start tw:gap-4 tw:xl:grid-cols-5">
              <Tabs value={billing} onValueChange={setBilling} className="tw:xl:col-span-5">
                <TabsList aria-label="Billing"><TabsTrigger value="monthly">Monthly</TabsTrigger><TabsTrigger value="yearly">Yearly<StatusBadge tone="success">2 months free</StatusBadge></TabsTrigger></TabsList>
              </Tabs>
              <RadioGroup value={chosen} onValueChange={setId} aria-label="Plan" className="tw:gap-3 tw:xl:col-span-2">
                {Object.entries(PLANS).map(([k, p]) => <PlanOption key={k} id={k} plan={p} yearly={yearly} disabled={locked} />)}
              </RadioGroup>
              <div className="tw:xl:col-span-3">
                {plan ? <PlanDetail id={chosen} plan={plan} yearly={yearly} />
                  : <div className="tw:flex tw:min-h-[240px] tw:flex-col tw:items-center tw:justify-center tw:gap-1 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-6 tw:text-center">
                      <Icon name="sell" /><p className="tw:m-0 tw:text-sm tw:font-medium">No plan chosen yet</p><p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Choose one to see what it includes and what it sets for the next steps.</p></div>}
              </div>
            </CardContent>
          </Card>
          {chosen === "custom" && <CustomForm />}
          {plan && <Options id={chosen} />}
        </div>
        <Summary id={chosen} plan={plan} yearly={yearly} state={state} />
      </div>

      <div className="tw:flex tw:justify-start tw:border-t tw:border-border tw:py-3">
        <Button variant="outline">Back</Button>
      </div>
    </div>
  );
}
