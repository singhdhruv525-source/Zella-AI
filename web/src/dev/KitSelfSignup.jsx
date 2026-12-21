// Development only: the WEB self sign-up mock-ups for the owner's approval (/dev/mockups/su-*), matching the Zella Voice
// architecture §10.21 (D-324 order, D-320, D-321, D-79, D-323, D-332) and the owner's answers of 21 Dec 2026: the
// industry is a simple dropdown; a "Teach your receptionist" step after Business, so Zella Voice learns the business and
// the receptionist (Vapi, the voice provider) answers well; no bot check line (it runs invisibly); integrations only after
// go live; the Payment step uses the UI Kit's Credit card tilt. Layouts follow the owner's shadcn UI Kit, read only:
// register (auth split layout), onboarding-flow (one card per step), checkout1 (two columns with a sticky summary).
// Plans, add-ons, industries and voices are production's (read only); the example business is made up (BIZ-9). Nothing
// is saved and nothing calls a server. Notes for the owner live only on the notes page (su-notes).
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput, InputGroupText } from "@/components/ui/input-group";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Tilt } from "@/components/zv/Tilt.jsx";
import { Icon } from "@/Icon";
import { ADDONS, EXAMPLE, INDUSTRIES, PLANS, VOICES, money } from "./signup/signupData.js";
import { AuthSplit } from "./signup/AuthSplit.jsx";
import { PlanLabel, SignupFrame, TAP, TopBar } from "./signup/SignupParts.jsx";
import { Carousel } from "@/components/zv/Carousel.jsx";

// a choice card: a whole card is the target, with a radio mark (the kit's ChoiceGroup)
function Choice({ id, value, title, icon, children, badge, checked }) {
  return (
    <label htmlFor={id} className={`tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-4 ${checked ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
      <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-1">
        <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">{icon ? <Icon name={icon} size="sm" /> : null}{title}{badge}</span>
        <span className="tw:text-sm tw:text-muted-foreground">{children}</span>
      </span>
      <RadioGroupItem id={id} value={value} className="tw:mt-1" />
    </label>
  );
}

// a bordered section inside a step card (no card inside a card)
function Panel({ title, description, action, children, className = "" }) {
  return (
    <section className={`tw:grid tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4 ${className}`}>
      {title ? <div className="tw:flex tw:items-start tw:justify-between tw:gap-3"><div><h2 className="tw:font-semibold">{title}</h2>{description ? <p className="tw:text-sm tw:text-muted-foreground">{description}</p> : null}</div>{action}</div> : null}
      {children}
    </section>
  );
}

/* ---------------- 0. Welcome: see how it works (the demo and its guided tour) ---------------- */

export function SuDemo() {
  const rows = [["Jamie Example", "Water heater, leaking", "Booked Tue 9:00 AM", "success", "Booked"],
    ["Taylor Example", "Quote for a bathroom", "Call back today", "warning", "Call back"],
    ["Morgan Example", "Clogged kitchen drain", "Urgent, sent to on call", "danger", "Urgent"]];
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <TopBar step="demo" />
      <main className="tw:mx-auto tw:max-w-[1152px] tw:px-4 tw:pb-12 tw:pt-8 tw:lg:px-6 tw:lg:pt-10">
        <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
          <div>
            <StatusBadge tone="info">Sample data</StatusBadge>
            <h1 className="tw:mt-2 tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">See how Zella Voice works</h1>
            <p className="tw:mt-1 tw:text-muted-foreground">A demo workspace with made up customers. Nothing here is real and nothing is saved.</p>
          </div>
          <div className="tw:flex tw:gap-2"><Button variant="outline" className={TAP}>Skip the tour</Button><Button className={TAP}>Get started<Icon name="arrow_forward" size="sm" /></Button></div>
        </div>
        <div className="tw:relative tw:grid tw:gap-4 tw:lg:grid-cols-[220px_minmax(0,1fr)]">
          <nav aria-label="Demo menu" className="tw:hidden tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-3 tw:lg:flex">
            {[["today", "Today", true], ["call", "Calls"], ["inbox", "Inbox"], ["calendar_month", "Calendar"], ["group", "Customers"]].map(([icon, label, on]) => (
              <span key={label} className={`tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:px-3 ${on ? "tw:bg-[var(--zella-nav-active)] tw:font-semibold" : ""}`}><Icon name={icon} size="sm" />{label}</span>
            ))}
          </nav>
          <div className="tw:grid tw:gap-4">
            <div className="tw:grid tw:gap-4 tw:sm:grid-cols-3">
              {[["Calls answered today", "14"], ["Booked by the AI receptionist", "6"], ["Waiting for a call back", "2"]].map(([l, v]) => (
                <Card key={l} className="tw:gap-1 tw:py-4 tw:shadow-none"><CardContent><div className="tw:text-sm tw:text-muted-foreground">{l}</div><div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v}</div></CardContent></Card>
              ))}
            </div>
            <Card className="tw:relative tw:shadow-none">
              <CardHeader><CardTitle>Today's calls</CardTitle><CardDescription>Every call your AI receptionist answered, and what it did.</CardDescription></CardHeader>
              <CardContent className="tw:divide-y tw:divide-border">
                {rows.map(([who, what, did, tone, word]) => (
                  <div key={who} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-3">
                    <div><div className="tw:font-medium">{who}</div><div className="tw:text-sm tw:text-muted-foreground">{what}</div></div>
                    <div className="tw:flex tw:items-center tw:gap-2"><span className="tw:text-sm">{did}</span><StatusBadge tone={tone}>{word}</StatusBadge></div>
                  </div>
                ))}
              </CardContent>
              <div role="dialog" aria-label="Tour, step 4 of 4" className="tw:absolute tw:right-4 tw:top-[-12px] tw:z-10 tw:w-[300px] tw:max-w-[calc(100%-2rem)] tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4 tw:shadow-[var(--zella-shadow-pop)]">
                <div className="tw:text-xs tw:text-muted-foreground">Tour, 4 of 4</div>
                <div className="tw:mt-1 tw:font-semibold">Urgent calls never wait</div>
                <p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">When a caller has an emergency, your AI receptionist sends it straight to the person on call and tells you.</p>
                <div className="tw:mt-3 tw:flex tw:justify-between tw:gap-2"><Button variant="ghost" className={TAP}>Back</Button><Button className={TAP}>Get started</Button></div>
              </div>
            </Card>
          </div>
        </div>
      </main>
    </div>
  );
}

/* ---------------- 1. Create your account: the shared split layout (owner, 21 Dec 2026) ---------------- */

export function SuAccount({ code = false }) {
  return (
    <AuthSplit eyebrow="Step 1 of 9" title={code ? "Check your email" : "Create your account"}
      lead={code ? <>We sent a 6 digit code to <span className="tw:font-semibold tw:text-foreground">{EXAMPLE.email}</span>.</> : "Your AI receptionist is about 10 minutes away."}>
      {code ? (
        <>
          <div className="tw:flex tw:justify-center tw:gap-2" role="group" aria-label="6 digit code">
            {["4", "8", "1", "", "", ""].map((d, i) => (
              <span key={i} className={`tw:grid tw:h-14 tw:w-12 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:border tw:bg-card tw:text-2xl tw:font-semibold ${i === 3 ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-[var(--zella-border-strong)]"}`}>{d}</span>
            ))}
          </div>
          <Button className={`tw:w-full ${TAP}`} disabled>Continue</Button>
          <div className="tw:flex tw:justify-between tw:text-sm"><Button variant="link" className={`tw:px-0 ${TAP}`}>Send a new code</Button><Button variant="link" className={`tw:px-0 ${TAP}`}>Use another email</Button></div>
        </>
      ) : (
        <>
          <div className="tw:grid tw:gap-3">
            <Button variant="outline" className={`tw:w-full ${TAP}`}><Icon name="account_circle" size="sm" />Continue with Google</Button>
            <Button variant="outline" className={`tw:w-full ${TAP}`}><Icon name="ios" size="sm" />Continue with Apple</Button>
          </div>
          <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or<Separator className="tw:flex-1" /></div>
          <FieldGroup>
            <Field><FieldLabel htmlFor="su-email">Work email</FieldLabel><Input id="su-email" type="email" defaultValue={EXAMPLE.email} autoComplete="email" className="tw:h-11" /><FieldDescription>We email you a 6 digit code. No password needed.</FieldDescription></Field>
          </FieldGroup>
          <Button className={`tw:w-full ${TAP}`}>Continue with email</Button>
          <p className="tw:text-center tw:text-sm tw:text-muted-foreground">Already have an account? <a href="#signin" className="tw:font-semibold tw:text-foreground tw:underline">Sign in</a></p>
        </>
      )}
    </AuthSplit>
  );
}

/* ---------------- 2. Consent: Terms, Privacy, how calls are handled, product emails ---------------- */

const CONSENT = [
  ["support_agent", "Your AI receptionist answers for you", "It listens to each caller, answers from what you teach it, books or takes a message, and writes you a short summary."],
  ["mic", "What is recorded and kept", "Recordings and transcripts only if your plan includes them, kept 30 days on Nova and 90 days on Apex, then deleted."],
  ["campaign", "Callers hear a notice", "Before anything is recorded, every caller hears a short notice that the call may be recorded."],
  ["lock", "Your data stays yours", "We never sell it or use it to advertise. You can download it or delete your account at any time."],
];

function Agree({ id, checked, required, children }) {
  return (
    <label htmlFor={id} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4">
      <Checkbox id={id} defaultChecked={checked} className="tw:mt-0.5" />
      <span className="tw:flex-1 tw:text-sm">{children}</span>
      {required ? <StatusBadge tone="neutral">Required</StatusBadge> : <StatusBadge tone="info">Optional</StatusBadge>}
    </label>
  );
}

export function SuConsent() {
  return (
    <SignupFrame step="consent" title="What Zella Voice does with your calls" lead="A quick look before we set things up." back={false} next={["Agree and continue", "arrow_forward"]}>
      <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {CONSENT.map(([icon, t, d]) => (
          <div key={t} className="tw:flex tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4">
            <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} size="sm" /></span>
            <span><span className="tw:block tw:font-semibold">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
          </div>
        ))}
      </div>
      <div className="tw:mt-6 tw:grid tw:gap-3">
        <Agree id="c-terms" checked required>I agree to the Zella Voice <a href="#terms" className="tw:font-semibold tw:underline">Terms of Service</a> and <a href="#privacy" className="tw:font-semibold tw:underline">Privacy Policy</a>.</Agree>
        <Agree id="c-calls" checked required>I understand how Zella Voice answers, records and summarizes my business's calls, and that callers hear a recording notice. <a href="#calls" className="tw:font-semibold tw:underline">Read the details</a></Agree>
        <Agree id="c-news">Send me product news and tips by email. You can stop them at any time.</Agree>
      </div>
      <p className="tw:mt-3 tw:text-sm tw:text-muted-foreground">We save which version you agreed to and when.</p>
    </SignupFrame>
  );
}

/* ---------------- 3. Your business ---------------- */

// owner, 21 Dec 2026: the industry is a simple dropdown (A to Z), not tiles. The six regulated industries are listed but
// can't be chosen; they say "Talk to Zella Voice" (BIZ-8).
const SORTED = [...INDUSTRIES].sort((x, y) => x.name.localeCompare(y.name));
const REGULATED = INDUSTRIES.filter((i) => i.regulated).map((i) => i.name);

// open: the industry list is shown open (to see the regulated industries that can't be chosen)
export function SuBusiness({ open = false }) {
  const [several, setSeveral] = useState("one");
  const [industry, setIndustry] = useState(open ? undefined : "Plumbing");
  return (
    <SignupFrame step="business" title="Tell us about your business" lead="We use this to set up your Zella Voice workspace.">
      <FieldGroup>
        <Field><FieldLabel htmlFor="biz-name">Business name</FieldLabel><Input id="biz-name" defaultValue={EXAMPLE.business} className="tw:h-11" /></Field>
        <Field>
          <FieldLabel htmlFor="biz-industry">Industry</FieldLabel>
          <Select value={industry} onValueChange={setIndustry} defaultOpen={open}>
            <SelectTrigger id="biz-industry" className="tw:h-11 tw:w-full"><SelectValue placeholder="Choose your industry" /></SelectTrigger>
            <SelectContent position="popper" className="tw:max-h-[360px]">
              {SORTED.map((i) => (
                <SelectItem key={i.name} value={i.name} disabled={i.regulated} className="tw:min-h-[var(--zella-tap-min)]">
                  {i.name}{i.regulated ? <span className="tw:ml-2 tw:text-xs tw:text-muted-foreground">Talk to Zella Voice</span> : null}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          <FieldDescription>{REGULATED.join(", ")} need a few extra checks, so our team sets them up with you. <a href="#talk" className="tw:font-semibold tw:text-foreground tw:underline">Talk to Zella Voice</a></FieldDescription>
        </Field>
        <div className="tw:grid tw:gap-5 tw:sm:grid-cols-2">
          <Field><FieldLabel htmlFor="biz-addr">Address</FieldLabel><Input id="biz-addr" defaultValue="100 Example Street, Austin, TX 78701" className="tw:h-11" /><FieldDescription>Time zone: {EXAMPLE.zone}</FieldDescription></Field>
          <Field><FieldLabel htmlFor="biz-web">Website, optional</FieldLabel><Input id="biz-web" defaultValue={EXAMPLE.website} inputMode="url" className="tw:h-11" /><FieldDescription>Next, we read it to teach your receptionist.</FieldDescription></Field>
        </div>
        <Field>
          <FieldLabel>Locations</FieldLabel>
          <RadioGroup value={several} onValueChange={setSeveral} className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <Choice id="loc-one" value="one" title="One location" checked={several === "one"}>Everything runs from one place.</Choice>
            <Choice id="loc-many" value="many" title="Several locations" checked={several === "many"} badge={<PlanLabel>Included in Apex</PlanLabel>}>Each location gets its own number and hours.</Choice>
          </RadioGroup>
        </Field>
      </FieldGroup>
    </SignupFrame>
  );
}

/* ---------------- 4. Teach your receptionist: how Zella Voice learns the business (owner, 21 Dec 2026) ---------------- */

const SERVICES = [["Drain cleaning", "From $149"], ["Water heater repair", "From $189"], ["Leak detection", "$129"], ["Toilet repair", "From $119"], ["Emergency plumbing", "$199 call out, after 6 PM"]];
const HOURS = [["Monday to Friday", "8:00 AM to 6:00 PM"], ["Saturday", "9:00 AM to 1:00 PM"], ["Sunday", "Closed, emergencies only"]];
const QUESTIONS = [["Do you charge for a quote?", "No. Quotes are free in Austin and 25 miles around."], ["Do you handle emergencies at night?", "Yes. Urgent calls go straight to the plumber on call."], ["Which payment methods do you take?", "Card, cash and bank transfer."]];
const EMERGENCY = ["Burst or leaking pipe", "Flooding", "No water", "Sewage backing up"];
const TRANSFERS = [["Alex Rivera, owner", "Billing questions and complaints, Monday to Friday 8 AM to 6 PM"], ["Plumber on call", "Emergencies, any time"]];
const NEVER = ["Never quote a final price for a job over the phone", "Never promise a same day visit", "Never say a repair is covered by a warranty"];

// one thing the receptionist knows: Looks right or Edit, and add or remove inside
function KnowCard({ icon, title, description, confirmed, suggested, add, children, empty }) {
  return (
    <Card className="tw:gap-3 tw:shadow-none">
      <CardHeader>
        <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><Icon name={icon} size="sm" />{title}{confirmed ? <StatusBadge tone="success">Looks right</StatusBadge> : suggested ? <StatusBadge tone="info">Suggested for plumbing</StatusBadge> : null}</CardTitle>
        {description ? <CardDescription>{description}</CardDescription> : null}
        <CardAction><Button variant="ghost" className={TAP}><Icon name="edit" size="sm" />Edit</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">{empty ?? children}</CardContent>
      <CardFooter className="tw:justify-between tw:gap-2 tw:border-t tw:pt-3">
        {add ? <Button variant="ghost" className={`tw:px-2 ${TAP}`}><Icon name="add" size="sm" />{add}</Button> : <span />}
        {confirmed ? <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Confirmed</span> : <Button variant="outline" className={TAP} disabled={Boolean(empty)}><Icon name="check" size="sm" />Looks right</Button>}
      </CardFooter>
    </Card>
  );
}

function Rows({ rows, remove }) {
  return (
    <ul className="tw:divide-y tw:divide-border">
      {rows.map(([a, b]) => (
        <li key={a} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-3 tw:py-1.5">
          <span className="tw:min-w-0"><span className="tw:block tw:font-medium">{a}</span>{b ? <span className="tw:text-muted-foreground">{b}</span> : null}</span>
          {remove ? <Button variant="ghost" size="icon" aria-label={`Remove ${a}`}><Icon name="close" size="sm" /></Button> : null}
        </li>
      ))}
    </ul>
  );
}

function NoneYet({ text, add }) {
  return <div className="tw:grid tw:place-items-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-5 tw:text-center tw:text-muted-foreground"><span>{text}</span><Button variant="outline" className={TAP}><Icon name="add" size="sm" />{add}</Button></div>;
}

const CHAT = [["you", "Do you charge for a quote?"], ["ava", "No, quotes are free in Austin and 25 miles around. Would you like me to book one?"], ["you", "My basement is flooding."], ["ava", "That sounds urgent. I'm putting you through to the plumber on call now. Please stay on the line."]];

function TryIt({ disabled }) {
  return (
    <Card className="tw:gap-3 tw:bg-[var(--zella-subtle)] tw:shadow-none">
      <CardHeader><CardTitle>Try it</CardTitle><CardDescription>Ask Ava what a caller would. She answers only from what's on this page.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2">
        {disabled ? <p className="tw:text-sm tw:text-muted-foreground">Add your services first, then try Ava here.</p> : CHAT.map(([who, t], i) => (
          <div key={i} className={`tw:max-w-[88%] tw:rounded-[var(--zella-radius-lg)] tw:px-3 tw:py-2 tw:text-sm ${who === "ava" ? "tw:bg-card tw:border tw:border-border" : "tw:ml-auto tw:bg-primary tw:text-primary-foreground"}`}>
            {who === "ava" ? <span className="tw:mb-0.5 tw:block tw:text-xs tw:font-semibold tw:text-muted-foreground">Ava</span> : null}{t}
          </div>
        ))}
        <div className="tw:mt-1 tw:flex tw:flex-wrap tw:gap-2">
          {["What are your hours?", "Can you come today?", "How much is a water heater?"].map((q) => <Button key={q} variant="outline" size="sm" disabled={disabled} className={`tw:rounded-full ${TAP}`}>{q}</Button>)}
        </div>
      </CardContent>
      <CardFooter>
        <InputGroup className="tw:h-11 tw:bg-card">
          <InputGroupInput placeholder="Ask Ava something" aria-label="Ask Ava something" disabled={disabled} />
          <InputGroupAddon align="inline-end"><Button size="icon-sm" aria-label="Send" disabled={disabled}><Icon name="send" size="sm" /></Button></InputGroupAddon>
        </InputGroup>
      </CardFooter>
    </Card>
  );
}

// state: "done" the import found things to confirm; "importing" still reading; "failed" the site couldn't be read
export function SuTeach({ state = "done" }) {
  const importing = state === "importing";
  const failed = state === "failed";
  const sk = <div className="tw:grid tw:gap-2"><Skeleton className="tw:h-5 tw:w-2/3" /><Skeleton className="tw:h-5 tw:w-1/2" /><Skeleton className="tw:h-5 tw:w-3/5" /></div>;
  return (
    <SignupFrame step="teach" title="Teach your receptionist" lead="Zella Voice reads your website, then you check what Ava learned. The more she knows, the better she answers." wide aside={<TryIt disabled={importing || failed} />} hint={failed ? "Add at least one service to continue." : importing ? "Reading your website…" : undefined}>
      <div className="tw:grid tw:gap-4">
        <Card className="tw:gap-3 tw:shadow-none">
          <CardHeader><CardTitle>Import from your website</CardTitle><CardDescription>We read your services, prices, hours and common questions. You check everything below.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3">
            <div className="tw:flex tw:gap-2"><Input defaultValue={EXAMPLE.website} inputMode="url" aria-label="Website" className="tw:h-11" /><Button className="tw:h-11" variant={failed ? "default" : "outline"} disabled={importing}>{failed ? <><Icon name="refresh" size="sm" />Try again</> : <><Icon name="download" size="sm" />Import again</>}</Button></div>
            {importing ? (
              <div className="tw:grid tw:gap-2"><div className="tw:flex tw:justify-between tw:text-sm"><span>Reading examplepipepros.com</span><span className="tw:tabular-nums tw:text-muted-foreground">3 of 5 pages</span></div><Progress value={60} aria-label="Reading your website, 3 of 5 pages" /></div>
            ) : failed ? (
              <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]"><Icon name="error" size="sm" /><AlertTitle>We couldn't read your website. Add your services below.</AlertTitle><AlertDescription>The site didn't answer, or it blocks reading. You can try again, or type them in.</AlertDescription></Alert>
            ) : (
              <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Found 5 services, your hours, your service area and 3 questions. 2 of 7 checked.</p>
            )}
          </CardContent>
        </Card>
        <div className="tw:grid tw:items-start tw:gap-4 tw:xl:grid-cols-2">
          <KnowCard icon="home_repair_service" title="Services and prices" description="What you do and what it costs." confirmed={state === "done"} add="Add a service"
            empty={importing ? sk : failed ? <NoneYet text="No services yet." add="Add a service" /> : undefined}><Rows rows={SERVICES} remove /></KnowCard>
          <KnowCard icon="schedule" title="Hours" confirmed={state === "done"} suggested={failed}
            empty={importing ? sk : undefined}><Rows rows={HOURS} /></KnowCard>
          <KnowCard icon="map" title="Service area" add="Add a place" suggested={failed}
            empty={importing ? sk : undefined}><p>Austin, Texas, and 25 miles around.</p><div className="tw:flex tw:flex-wrap tw:gap-2">{["Round Rock", "Cedar Park", "Pflugerville", "Georgetown"].map((c) => <span key={c} className="tw:inline-flex tw:min-h-[32px] tw:items-center tw:rounded-full tw:border tw:border-border tw:px-3">{c}</span>)}</div></KnowCard>
          <KnowCard icon="quiz" title="Common questions" description="What callers ask, and what Ava says." add="Add a question"
            empty={importing ? sk : failed ? <NoneYet text="No questions yet." add="Add a question" /> : undefined}><Rows rows={QUESTIONS} remove /></KnowCard>
          <KnowCard icon="emergency" title="Emergencies" description="What counts as urgent, and what Ava does." suggested add="Add an emergency"
            empty={importing ? sk : undefined}><div className="tw:flex tw:flex-wrap tw:gap-2">{EMERGENCY.map((c) => <span key={c} className="tw:inline-flex tw:min-h-[32px] tw:items-center tw:rounded-full tw:bg-[var(--zella-danger-bg)] tw:px-3 tw:text-[var(--zella-danger)]">{c}</span>)}</div><p><span className="tw:font-medium">Then:</span> put the caller through to the plumber on call. If no one answers in 30 seconds, take a message and text you.</p></KnowCard>
          <KnowCard icon="phone_forwarded" title="Who to transfer calls to" description="Who Ava puts callers through to, and when." add="Add a person"
            empty={importing ? sk : undefined}><Rows rows={TRANSFERS} remove /></KnowCard>
          <KnowCard icon="block" title="Never say or promise" description="Lines Ava never crosses, whatever the caller asks." suggested add="Add a rule"
            empty={importing ? sk : undefined}><ul className="tw:grid tw:gap-1.5">{NEVER.map((n) => <li key={n} className="tw:flex tw:gap-2"><Icon name="do_not_disturb_on" size="sm" className="tw:text-[var(--zella-danger)]" />{n}</li>)}</ul></KnowCard>
        </div>
        <div className="tw:lg:hidden"><TryIt disabled={importing || failed} /></div>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 5. Your AI receptionist: how it sounds, the voice in a carousel (owner, 21 Dec 2026) ---------------- */

const LANGS = [["en", "English"], ["es", "Spanish"], ["both", "English and Spanish"]];
// the English voices are production's names (voice_tts_choices); the Spanish ones are placeholders until the voice list
// for Spanish is read from production
const SPANISH = [["Lucía", "Warm and calm", "Spanish, Mexico"], ["Mateo", "Clear and friendly", "Spanish, United States"]];
const ACCENT = { Marissa: "American English", Burt: "American English", Andrea: "American English", Steve: "American English", Sarah: "British English", Ryan: "American English" };
const BARS = [0.3, 0.6, 0.9, 0.5, 1, 0.7, 0.4, 0.8, 0.55, 0.9, 0.35, 0.65, 0.85, 0.45, 0.7, 0.3, 0.6, 0.9, 0.5, 0.75];

function VoiceCard({ name, feel, accent, plan, playing, chosen, onPlay, onChoose }) {
  return (
    <div className={`tw:grid tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-5 ${chosen ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
      <div className="tw:flex tw:items-start tw:justify-between tw:gap-3">
        <div><div className="tw:text-lg tw:font-semibold">{name}</div><div className="tw:text-sm tw:text-muted-foreground">{accent}</div></div>
        {chosen ? <StatusBadge tone="success">Chosen</StatusBadge> : plan ? <PlanLabel>{plan}</PlanLabel> : null}
      </div>
      <p className="tw:text-sm">{feel}</p>
      <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)] tw:p-3">
        <Button size="icon" className="tw:size-12 tw:shrink-0 tw:rounded-full" aria-label={playing ? `Pause ${name}` : `Play ${name}`} aria-pressed={playing} onClick={onPlay}><Icon name={playing ? "pause" : "play_arrow"} /></Button>
        <span className="tw:flex tw:h-10 tw:min-w-0 tw:flex-1 tw:items-center tw:justify-between tw:overflow-hidden" aria-hidden="true">
          {BARS.map((h, i) => <span key={i} className={`tw:w-1 tw:shrink-0 tw:rounded-full ${playing && i < 9 ? "tw:bg-[var(--zella-live)]" : "tw:bg-[var(--zella-border-strong)]"} ${playing ? "tw:motion-safe:animate-pulse" : ""}`} style={{ height: `${h * 100}%`, animationDelay: `${i * 60}ms` }} />)}
        </span>
        <span className="tw:text-xs tw:tabular-nums tw:text-muted-foreground">{playing ? "0:03" : "0:08"}</span>
      </div>
      <Button variant={chosen ? "default" : "outline"} className={TAP} onClick={onChoose}>{chosen ? <><Icon name="check" size="sm" />Chosen</> : "Choose this voice"}</Button>
    </div>
  );
}

// playing, chosen, slide, lang: starting states for the screenshots
export function SuReceptionist({ playing: p0 = null, chosen: c0 = "Marissa", slide = 0, lang: l0 = "en" }) {
  const [lang, setLang] = useState(l0);
  const [playing, setPlaying] = useState(p0);
  const [chosen, setChosen] = useState(c0);
  const [index, setIndex] = useState(slide);
  const voices = [
    ...(lang === "es" ? [] : VOICES.map(([n, feel], k) => ({ name: n, feel, accent: ACCENT[n], plan: k >= 2 ? "Nova and up" : null }))),
    ...(lang === "en" ? [] : SPANISH.map(([n, feel, accent]) => ({ name: n, feel, accent, plan: null }))),
  ];
  return (
    <SignupFrame step="receptionist" title="How your receptionist sounds" lead="Her name, voice and greeting. What she knows comes from the last step.">
      <FieldGroup>
        <div className="tw:grid tw:gap-5 tw:sm:grid-cols-2">
          <Field><FieldLabel htmlFor="rc-name">Name</FieldLabel><Input id="rc-name" defaultValue="Ava" className="tw:h-11" /></Field>
          <Field>
            <FieldLabel htmlFor="rc-lang">Languages</FieldLabel>
            <NativeSelect id="rc-lang" value={lang} onChange={(e) => { setLang(e.target.value); setIndex(0); }} className="tw:w-full">
              {LANGS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
            </NativeSelect>
            <FieldDescription>Included in every plan.</FieldDescription>
          </Field>
        </div>
        <Field>
          <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><FieldLabel>Voice</FieldLabel><span className="tw:text-sm tw:text-muted-foreground">{voices.length} voices, {chosen} chosen</span></div>
          <Carousel label="Voices" index={index} onIndex={setIndex}>
            {voices.map((v) => <VoiceCard key={v.name} {...v} playing={playing === v.name} chosen={chosen === v.name} onPlay={() => setPlaying(playing === v.name ? null : v.name)} onChoose={() => setChosen(v.name)} />)}
          </Carousel>
          <FieldDescription>Play a sample, then choose. Core includes 2 voices, Nova 6, Apex 12.</FieldDescription>
        </Field>
        <Field><FieldLabel htmlFor="rc-greet">Greeting</FieldLabel><Textarea id="rc-greet" rows={2} defaultValue="Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?" /></Field>
      </FieldGroup>
    </SignupFrame>
  );
}

/* ---------------- 6. Choose a plan, with add-ons as a compact list ---------------- */

function Interval({ yearly, setYearly }) {
  return (
    <div role="radiogroup" aria-label="Billing period" className="tw:inline-flex tw:rounded-full tw:border tw:border-border tw:bg-card tw:p-1">
      {[["Monthly", false], ["Yearly, save 17%", true]].map(([l, v]) => (
        <button key={l} type="button" role="radio" aria-checked={yearly === v} onClick={() => setYearly(v)}
          className={`tw:min-h-[var(--zella-tap-min)] tw:rounded-full tw:px-4 tw:text-sm tw:font-semibold ${yearly === v ? "tw:bg-primary tw:text-primary-foreground" : "tw:text-muted-foreground"}`}>{l}</button>
      ))}
    </div>
  );
}

const tint = (k) => ({ background: `var(--zella-plan-${k}-tint)`, color: `var(--zella-plan-${k}-ink)` });
const MONTHLY_ADDONS = ADDONS.filter((a) => a.per === "month");
const ADDON_ICON = { recordings: "graphic_eq", texting: "sms", "web-leads": "language", "social-leads": "campaign", "extra-number": "call", "extra-user": "person_add", followup: "bolt" };
const CHOSEN = { recordings: true, "web-leads": true };
const unit = (yearly) => (yearly ? "yr" : "mo");

function AddonList({ plan, yearly, on, setOn }) {
  const included = plan === "apex" ? MONTHLY_ADDONS.filter((a) => a.key === "texting") : [];
  const rows = MONTHLY_ADDONS.filter((a) => !included.includes(a));
  return (
    <section aria-labelledby="su-addons" className="tw:grid tw:gap-3">
      <div><h2 id="su-addons" className="tw:text-lg tw:font-semibold">Add-ons</h2><p className="tw:text-sm tw:text-muted-foreground">Optional extras, charged with your plan. Turn them on or off any time.</p></div>
      <Card className="tw:gap-0 tw:overflow-hidden tw:py-0 tw:shadow-none">
        {rows.map((a, k) => (
          <div key={a.key}>
            {k > 0 ? <Separator /> : null}
            <div className={`tw:flex tw:min-h-[64px] tw:items-center tw:gap-3 tw:px-4 tw:py-3 ${on[a.key] ? "tw:bg-[var(--zella-primary-soft)]" : ""}`}>
              <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)]"><Icon name={ADDON_ICON[a.key] ?? "add"} size="sm" /></span>
              <label htmlFor={`ad-${a.key}`} className="tw:grid tw:min-w-0 tw:flex-1 tw:cursor-pointer"><span className="tw:font-medium">{a.name}</span>{a.note ? <span className="tw:text-sm tw:text-muted-foreground">{a.note}</span> : null}</label>
              <span className="tw:shrink-0 tw:text-sm tw:font-medium tw:tabular-nums">+{money(yearly ? a.price * 12 : a.price)}/{unit(yearly)}</span>
              <span className={`tw:grid ${TAP} tw:shrink-0 tw:place-items-center`}><Switch id={`ad-${a.key}`} checked={Boolean(on[a.key])} onCheckedChange={(v) => setOn({ ...on, [a.key]: v })} aria-label={a.name} /></span>
            </div>
          </div>
        ))}
        {included.length ? <div className="tw:flex tw:items-center tw:gap-2 tw:border-t tw:bg-[var(--zella-subtle)] tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground"><Icon name="check_circle" size="sm" />Included in Apex: {included.map((a) => a.name).join(", ")}</div> : null}
      </Card>
    </section>
  );
}

export function SuPlan({ initialYearly = false }) {
  const [yearly, setYearly] = useState(initialYearly);
  const [plan, setPlan] = useState("nova");
  const [on, setOn] = useState(CHOSEN);
  return (
    <SignupFrame step="plan" title="Choose your plan" lead="Every plan includes your AI receptionist and your CRM. Prices are plus applicable sales tax." wide>
      <div className="tw:mb-6"><Interval yearly={yearly} setYearly={setYearly} /></div>
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-2 tw:xl:grid-cols-4">
        {PLANS.map((p) => (
          <Card key={p.key} className={`tw:relative tw:gap-4 tw:shadow-none ${plan === p.key ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : ""}`}>
            <CardHeader>
              <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span className="tw:w-fit tw:rounded-full tw:px-2 tw:py-0.5 tw:text-xs tw:font-semibold" style={tint(p.tint)}>{p.name}</span>{p.popular ? <StatusBadge tone="info">Most chosen</StatusBadge> : null}</span>
              <CardTitle className="tw:mt-2 tw:text-[length:var(--zella-text-kpi)]">{money(yearly ? p.yearly : p.monthly)}<span className="tw:text-base tw:font-normal tw:text-muted-foreground">/{unit(yearly)}</span></CardTitle>
              <CardDescription>One time setup {money(p.setup)}. {p.pitch}</CardDescription>
            </CardHeader>
            <CardContent className="tw:grid tw:gap-2">
              <ul className="tw:grid tw:gap-1.5 tw:text-sm">{p.includes.slice(0, 6).map((x) => <li key={x} className="tw:flex tw:gap-2"><Icon name="check" size="sm" className="tw:text-[var(--zella-success)]" />{x}</li>)}</ul>
              {p.key === "core"
                ? <p className="tw:flex tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="smartphone" size="sm" />Runs in the Zella Voice app. The web CRM comes with Nova and Apex.</p>
                : <p className="tw:flex tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="computer" size="sm" />The Zella Voice app and the web CRM.</p>}
            </CardContent>
            <CardFooter className="tw:mt-auto"><Button className={`tw:w-full ${TAP}`} variant={plan === p.key ? "default" : "outline"} onClick={() => setPlan(p.key)}>{plan === p.key ? "Chosen" : `Choose ${p.name}`}</Button></CardFooter>
          </Card>
        ))}
        <Card className="tw:gap-4 tw:border-dashed tw:shadow-none" style={{ background: "var(--zella-plan-custom-tint)" }}>
          <CardHeader>
            <span className="tw:w-fit tw:rounded-full tw:border tw:border-[var(--zella-plan-custom-deep)] tw:bg-card tw:px-2 tw:py-0.5 tw:text-xs tw:font-semibold tw:text-[var(--zella-plan-custom-ink)]">Enterprise</span>
            <CardTitle className="tw:mt-2 tw:text-[length:var(--zella-text-xl)]">For enterprise needs, contact Zella Voice</CardTitle>
            <CardDescription>Many locations, large teams or high call volume. We agree a plan with you; there is nothing to pay here.</CardDescription>
          </CardHeader>
          <CardFooter className="tw:mt-auto"><Button variant="outline" className={`tw:w-full ${TAP}`}><Icon name="mail" size="sm" />Contact Zella Voice</Button></CardFooter>
        </Card>
      </div>
      <div className="tw:mt-8 tw:max-w-[880px]"><AddonList plan={plan} yearly={yearly} on={on} setOn={setOn} /></div>
      <p className="tw:mt-6 tw:text-sm tw:text-muted-foreground">No free trial. You pay after reviewing your setup, and nothing goes live until Zella Voice approves it.</p>
    </SignupFrame>
  );
}

/* ---------------- 7. Review ---------------- */

const NOVA = PLANS[1];
const CHOSEN_ADDONS = MONTHLY_ADDONS.filter((a) => CHOSEN[a.key]);
const ADDONS_MONTHLY = CHOSEN_ADDONS.reduce((n, a) => n + a.price, 0);
const TOTAL = NOVA.monthly + NOVA.setup + ADDONS_MONTHLY;

const REVIEW = [["Your business", [["Name", EXAMPLE.business], ["Industry", EXAMPLE.industry], ["Address", "100 Example Street, Austin, TX 78701"], ["Time zone", EXAMPLE.zone], ["Website", EXAMPLE.website]]],
  ["What Ava knows", [["Services and prices", "5 services"], ["Hours", "Mon to Fri 8 AM to 6 PM, Sat 9 AM to 1 PM"], ["Service area", "Austin and 25 miles around"], ["Common questions", "3 answers"], ["Emergencies", "4 kinds, put through to the plumber on call"], ["Transfers", "2 people"], ["Never say or promise", "3 rules"]]],
  ["How Ava sounds", [["Name and voice", "Ava, Marissa's voice"], ["Languages", "English"]]],
  ["Plan and add-ons", [["Plan", `Nova, monthly, ${money(NOVA.monthly)}/mo`], ["Add-ons", CHOSEN_ADDONS.map((a) => a.name).join(", ")]]]];

// the kit checkout's summary card: muted background, label rows, a separator, the total, the action in the footer
function TotalCard({ action }) {
  return (
    <Card className="tw:gap-4 tw:bg-[var(--zella-subtle)] tw:shadow-none">
      <CardHeader><CardTitle>Total today</CardTitle><CardDescription>Then {money(NOVA.monthly + ADDONS_MONTHLY)}/mo from Jan 21, 2027.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-4">
        <dl className="tw:grid tw:gap-2 tw:text-sm">
          <div className="tw:flex tw:justify-between"><dt className="tw:text-muted-foreground">Nova, monthly</dt><dd className="tw:font-medium tw:tabular-nums">{money(NOVA.monthly)}</dd></div>
          <div className="tw:flex tw:justify-between"><dt className="tw:text-muted-foreground">One time setup</dt><dd className="tw:font-medium tw:tabular-nums">{money(NOVA.setup)}</dd></div>
          {CHOSEN_ADDONS.map((a) => <div key={a.key} className="tw:flex tw:justify-between"><dt className="tw:text-muted-foreground">{a.name}</dt><dd className="tw:font-medium tw:tabular-nums">+{money(a.price)}/mo</dd></div>)}
        </dl>
        <Separator />
        <div className="tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">Total today</span><span className="tw:text-lg tw:font-semibold tw:tabular-nums">{money(TOTAL)}</span></div>
        <p className="tw:text-sm tw:text-muted-foreground">Plus applicable sales tax.</p>
      </CardContent>
      {action ? <CardFooter className="tw:flex-col tw:gap-2">{action}</CardFooter> : null}
    </Card>
  );
}

export function SuReview() {
  return (
    <SignupFrame step="review" title="Review your setup" lead="Check everything before you pay. Edit any part and come back here." next={["Continue to payment", "arrow_forward"]} wide aside={<TotalCard />}>
      <div className="tw:grid tw:gap-4">
        {REVIEW.map(([t, rows]) => (
          <Card key={t} className="tw:gap-3 tw:shadow-none">
            <CardHeader><CardTitle>{t}</CardTitle><CardAction><Button variant="ghost" className={TAP}><Icon name="edit" size="sm" />Edit</Button></CardAction></CardHeader>
            <CardContent><dl className="tw:grid tw:gap-2 tw:text-sm">{rows.map(([k, v]) => <div key={k} className="tw:grid tw:grid-cols-[170px_minmax(0,1fr)] tw:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}</dl></CardContent>
          </Card>
        ))}
        <div className="tw:lg:hidden"><TotalCard /></div>
        <p className="tw:text-sm tw:text-muted-foreground">After payment: verify your ID, set up your phone, choose your notifications, and make one test call. Then Zella Voice reviews your business.</p>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 8. Payment: the kit's checkout page with the kit's Credit card tilt ---------------- */

// the automatic payment words the owner approved on 21 Dec 2026 (D-329)
const AUTOPAY_WORDS = "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel.";

// what the card picture shows: never the full number, only the last four digits typed
const masked = (num) => {
  const d = num.replace(/\D/g, "");
  return ["••••", "••••", "••••", d.length > 12 ? d.slice(12, 16).padEnd(4, "•") : "••••"].join(" ");
};

function CardPicture({ name, number, exp }) {
  return (
    <Tilt glare glareOpacity={0.4} maxTilt={15} scale={1.04}
      className="tw:flex tw:aspect-[1.586] tw:w-full tw:max-w-[340px] tw:flex-col tw:justify-between tw:rounded-2xl tw:p-6 tw:text-[var(--zella-on-primary)] tw:shadow-[var(--zella-shadow-pop)]"
      style={{ background: "linear-gradient(135deg, var(--zella-primary) 0%, var(--zella-primary-hover) 60%, var(--zella-live) 140%)" }}>
      <div className="tw:flex tw:items-center tw:justify-between">
        <span className="tw:text-sm tw:font-semibold tw:tracking-wide">Zella Voice</span>
        <Icon name="contactless" className="tw:opacity-80" />
      </div>
      <div className="tw:h-8 tw:w-11 tw:rounded-md" style={{ background: "linear-gradient(135deg, var(--zella-metal-1), var(--zella-metal-2) 55%, var(--zella-metal-3))" }} aria-hidden="true" />
      <div className="tw:grid tw:gap-1">
        <p className="tw:font-[family-name:var(--zella-font-mono)] tw:text-lg tw:tracking-widest" aria-label="Card number, last four digits shown">{masked(number)}</p>
        <div className="tw:flex tw:justify-between tw:text-xs tw:uppercase tw:opacity-80"><span>{name || "Name on card"}</span><span>{exp || "MM/YY"}</span></div>
      </div>
    </Tilt>
  );
}

export function SuPayment({ declined = false }) {
  const [name, setName] = useState("Alex Rivera");
  const [number, setNumber] = useState("4242 4242 4242 4242");
  const [exp, setExp] = useState("09/29");
  const pay = <><Button size="lg" className={`tw:h-12 tw:w-full ${TAP}`}><Icon name="lock" size="sm" />Pay {money(TOTAL)}</Button><p className="tw:flex tw:items-center tw:justify-center tw:gap-1 tw:text-center tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" />Paid securely with Stripe, the payment service.</p></>;
  const bar = (
    <div className="tw:mx-auto tw:flex tw:items-center tw:justify-between tw:gap-3 tw:lg:hidden">
      <span><span className="tw:block tw:text-xs tw:text-muted-foreground">Total today, plus tax</span><span className="tw:text-lg tw:font-semibold">{money(TOTAL)}</span></span>
      <Button className={TAP}><Icon name="lock" size="sm" />Pay</Button>
    </div>
  );
  return (
    <SignupFrame step="payment" title="Payment" lead="Pay for your plan and setup. Nothing goes live until Zella Voice approves your business." wide footer={bar} aside={<TotalCard action={pay} />}>
      <div className="tw:grid tw:gap-6">
        {declined ? (
          <Alert className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
            <Icon name="error" size="sm" />
            <AlertTitle>Your card was declined. You weren't charged.</AlertTitle>
            <AlertDescription><p>Your bank didn't approve the payment. Try again, or use another card.</p><Button className={`tw:mt-3 ${TAP}`}><Icon name="refresh" size="sm" />Try again</Button></AlertDescription>
          </Alert>
        ) : null}
        <Card className="tw:shadow-none">
          <CardHeader><CardTitle>Payment details</CardTitle><CardDescription>Stripe, the payment service, holds your card. Card details never reach Zella Voice.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:items-center tw:gap-6 tw:md:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
            <div className="tw:flex tw:justify-center tw:md:order-2"><CardPicture name={name} number={number} exp={exp} /></div>
            <div className="tw:grid tw:gap-4">
              <Field><FieldLabel htmlFor="card-name">Name on card</FieldLabel><Input id="card-name" value={name} onChange={(e) => setName(e.target.value)} autoComplete="cc-name" className="tw:h-11" /></Field>
              <Field>
                <FieldLabel htmlFor="card-no">Card number</FieldLabel>
                <InputGroup className="tw:h-11">
                  <InputGroupInput id="card-no" value={number} onChange={(e) => setNumber(e.target.value)} inputMode="numeric" autoComplete="cc-number" aria-invalid={declined || undefined} />
                  <InputGroupAddon align="inline-end"><InputGroupText className="tw:text-[11px] tw:font-semibold">VISA</InputGroupText></InputGroupAddon>
                </InputGroup>
              </Field>
              <div className="tw:grid tw:grid-cols-2 tw:gap-4">
                <Field><FieldLabel htmlFor="card-exp">Expiry</FieldLabel><Input id="card-exp" value={exp} onChange={(e) => setExp(e.target.value)} placeholder="MM/YY" autoComplete="cc-exp" className="tw:h-11" /></Field>
                <Field><FieldLabel htmlFor="card-cvc">Security code</FieldLabel><Input id="card-cvc" placeholder="123" inputMode="numeric" autoComplete="cc-csc" className="tw:h-11" /></Field>
              </div>
            </div>
          </CardContent>
        </Card>
        <Card className="tw:shadow-none">
          <CardHeader><CardTitle>Automatic payment</CardTitle><CardDescription>On for everyone. Your card is charged on each renewal date, so your receptionist never stops. You can turn it off later in Billing.</CardDescription><CardAction><Switch checked aria-label="Automatic payment, on" /></CardAction></CardHeader>
          <CardContent>
            <label htmlFor="autopay-consent" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4">
              <Checkbox id="autopay-consent" defaultChecked className="tw:mt-0.5" />
              <span className="tw:text-sm">{AUTOPAY_WORDS}</span>
            </label>
          </CardContent>
        </Card>
        <div className="tw:grid tw:gap-3 tw:lg:hidden"><TotalCard /><p className="tw:text-center tw:text-xs tw:text-muted-foreground">Paid securely with Stripe, the payment service.</p></div>
        <p className="tw:text-sm tw:text-muted-foreground">No free trial. If Zella Voice can't approve your business, you get everything back, setup fee included.</p>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 9. The setup checklist after payment ---------------- */

const REQUIRED = <StatusBadge tone="neutral">Required</StatusBadge>;
const RECOMMENDED = <StatusBadge tone="info">Recommended</StatusBadge>;

// stage: "start" just paid, "id" the ID panel open, "call" a test call running, "ready" everything required is done
function checklistRows(stage) {
  const after = stage === "call" || stage === "ready";
  return [
    ["Payment received", `${money(TOTAL)} paid. A receipt is in your email.`, "done", null, "payments", null],
    ["Verify your identity", after ? "Sent. Zella Voice checks it by hand." : "A photo of your driver's license, state ID or passport.", after ? "done" : "action", "Add photo", "badge", REQUIRED],
    ["Set up your phone", after ? "Keep my number and forward calls." : "A new local number, or keep your number and forward calls.", after ? "done" : "next", "Set up", "call_split", REQUIRED],
    ["Notifications", after ? "Email and in the app, for new calls, bookings and urgent calls." : "How we tell you about new calls and bookings.", after ? "done" : "next", "Choose", "notifications", REQUIRED],
    ["Test your AI receptionist", stage === "call" ? "Ava is on the line." : stage === "ready" ? "1 call, 1:12." : "One call of up to 2 minutes from your own phone.", stage === "call" ? "now" : stage === "ready" ? "done" : "next", "Call Ava", "call", RECOMMENDED],
  ];
}

function TestCall() {
  return (
    <Panel title="Test your AI receptionist" description="One call of up to 2 minutes. Call (512) 555 0100 from your own phone and talk to Ava like a customer would.">
      <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-primary-soft)] tw:p-3">
        <span className="tw:relative tw:flex tw:size-3"><span className="tw:absolute tw:inline-flex tw:size-full tw:animate-ping tw:rounded-full tw:bg-[var(--zella-live)] tw:opacity-60" /><span className="tw:relative tw:inline-flex tw:size-3 tw:rounded-full tw:bg-[var(--zella-live)]" /></span>
        <span className="tw:flex-1"><span className="tw:block tw:font-semibold">Ava is on the line</span><span className="tw:text-sm tw:text-muted-foreground">0:42 of 2:00</span></span>
      </div>
      <Progress value={35} aria-label="Call time used" />
      <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3 tw:text-sm">
        <div className="tw:mb-1 tw:text-xs tw:font-semibold tw:text-muted-foreground">Live transcript</div>
        <p><span className="tw:font-semibold">Ava:</span> Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?</p>
        <p className="tw:mt-1"><span className="tw:font-semibold">You:</span> My kitchen sink is blocked.</p>
      </div>
    </Panel>
  );
}

function IdPanel() {
  return (
    <Panel title="Verify your identity" description="Zella Voice checks it by hand. It is stored privately and only used to confirm who owns the business." action={<Button className={TAP} disabled>Send</Button>}>
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
        {["Front of your ID", "Back of your ID"].map((t) => (
          <button key={t} type="button" className="tw:flex tw:min-h-[150px] tw:flex-col tw:items-center tw:justify-center tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-[var(--zella-alt)] tw:p-4 tw:text-sm">
            <Icon name="photo_camera" /><span className="tw:font-semibold">{t}</span><span className="tw:text-muted-foreground">Take a photo or upload a file</span>
          </button>
        ))}
      </div>
      <p className="tw:text-sm tw:text-muted-foreground">A driver's license, state ID or passport. JPG, PNG or PDF, up to 10 MB.</p>
    </Panel>
  );
}

export function SuChecklist({ stage = "start" }) {
  const rows = checklistRows(stage);
  const done = rows.filter((r) => r[2] === "done").length;
  const ready = stage === "ready" || stage === "call";
  return (
    <SignupFrame step="setup" title="Finish setting up Example Pipe Pros" lead="A few steps, then Zella Voice reviews your business. Your answers save as you go." back={false} next={["Submit for approval", "send"]} hint={ready ? undefined : "Opens when your ID, phone and notifications are done."}>
      <div className="tw:grid tw:gap-4">
        <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span className="tw:text-sm tw:text-muted-foreground">{done} of {rows.length} done</span>{ready ? <StatusBadge tone="success">Ready to submit</StatusBadge> : <StatusBadge tone="warning">Action needed</StatusBadge>}</div>
        <Progress value={(done / rows.length) * 100} aria-label="Setup progress" />
        <ol className="tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border">
          {rows.map(([t, d, s, act, icon, badge]) => (
            <li key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:gap-3 tw:px-4 tw:py-3">
              <span className={`tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : s === "action" ? "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" : s === "now" ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}>
                <Icon name={s === "done" ? "check" : icon} size="sm" />
              </span>
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-medium">{t}{s !== "done" ? badge : null}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
              {s === "done" ? <StatusBadge tone="success">Done</StatusBadge> : s === "now" ? <StatusBadge tone="info">In progress</StatusBadge> : <Button className={TAP} variant={s === "action" ? "default" : "outline"}>{act}</Button>}
            </li>
          ))}
        </ol>
        {ready ? <p className="tw:text-sm tw:text-muted-foreground">Zella Voice usually reviews a business in 5 to 10 minutes.</p> : <p className="tw:text-sm tw:text-muted-foreground">The test call is recommended, not required.</p>}
        {stage === "id" ? <IdPanel /> : null}
        {stage === "call" ? <TestCall /> : null}
      </div>
    </SignupFrame>
  );
}

/* ---------------- 9b. Phone: a new local number, or keep my number by forwarding ---------------- */

export function SuPhone({ pick: initial = "new" }) {
  const [pick, setPick] = useState(initial);
  return (
    <SignupFrame step="setup" title="How should callers reach your AI receptionist?" lead="You can change this later." next={["Save", "check"]}>
      <div className="tw:grid tw:gap-5">
        <RadioGroup value={pick} onValueChange={setPick} className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
          <Choice id="ph-new" value="new" icon="add_call" title="Get a new local number" checked={pick === "new"}>We hold a number in your area code for you. It is bought when Zella Voice approves your business.</Choice>
          <Choice id="ph-keep" value="keep" icon="phone_forwarded" title="Keep my number" checked={pick === "keep"} badge={<StatusBadge tone="info">Most chosen</StatusBadge>}>Your number stays with your phone company and you forward calls to Zella Voice. Moving your number to Zella Voice comes later, from your CRM.</Choice>
        </RadioGroup>
        {pick === "new" ? (
          <Panel title="Choose your number" description="Area code 512, near Austin, Texas." action={<NativeSelect defaultValue="512" aria-label="Area code"><NativeSelectOption value="512">512</NativeSelectOption><NativeSelectOption value="737">737</NativeSelectOption></NativeSelect>}>
            <RadioGroup defaultValue="0188" className="tw:grid tw:gap-2 tw:sm:grid-cols-3">
              {["0188", "0137", "0164", "0121", "0175", "0199"].map((n) => (
                <label key={n} htmlFor={`num-${n}`} className="tw:flex tw:min-h-[var(--zella-tap-primary)] tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:px-3 tw:font-semibold tw:tabular-nums">
                  <RadioGroupItem id={`num-${n}`} value={n} />(512) 555 {n}
                </label>
              ))}
            </RadioGroup>
            <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="schedule" size="sm" />Held for you while Zella Voice reviews your business. Nothing is charged for it now.</p>
          </Panel>
        ) : (
          <Panel title="Your business number" description="The number your customers call today.">
            <FieldGroup>
              <Field><FieldLabel htmlFor="ph-num">Number</FieldLabel><Input id="ph-num" defaultValue={EXAMPLE.phone} inputMode="tel" autoComplete="tel" className="tw:h-11" /></Field>
              <Field><FieldLabel htmlFor="carrier">Your phone company</FieldLabel><NativeSelect id="carrier" defaultValue="att" className="tw:w-full"><NativeSelectOption value="att">AT&amp;T</NativeSelectOption><NativeSelectOption value="vz">Verizon</NativeSelectOption><NativeSelectOption value="sp">Spectrum</NativeSelectOption><NativeSelectOption value="other">Another company</NativeSelectOption></NativeSelect><FieldDescription>We show the forwarding steps for your phone company once your business is approved.</FieldDescription></Field>
            </FieldGroup>
          </Panel>
        )}
      </div>
    </SignupFrame>
  );
}

/* ---------------- 9c. Notifications ---------------- */

const WHERE = [["mail", "Email", EXAMPLE.email, true, false], ["notifications", "In the Zella Voice app and CRM", "On your phone and computer", true, false], ["sms", "Text messages to you", "Coming soon", false, true]];
const WHAT = [["New calls", "A summary after each call.", true], ["New bookings", "When Ava books a visit.", true], ["Urgent calls", "Right away, when a caller has an emergency.", true], ["Messages", "When a customer texts or emails back.", false]];

export function SuNotifications() {
  return (
    <SignupFrame step="setup" title="How should we tell you about calls?" lead="You can change this any time in Settings." next={["Save", "check"]}>
      <div className="tw:grid tw:gap-4">
        <Panel title="Where">
          {WHERE.map(([icon, t, d, on, off]) => (
            <div key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3">
              <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span>
              <span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
              <Switch defaultChecked={on} disabled={off} aria-label={t} />
            </div>
          ))}
        </Panel>
        <Panel title="What">
          {WHAT.map(([t, d, on]) => (
            <label key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3"><Checkbox defaultChecked={on} /><span><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span></label>
          ))}
        </Panel>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 10. Waiting, changes requested, declined ---------------- */

const TRACK = [["Paid", "Today, 2:31 PM", "done"], ["Submitted", "Today, 2:49 PM", "done"], ["Zella Voice review", "Usually 5 to 10 minutes", "now"], ["Live", "We buy your number and turn Ava on", "next"]];

function Track({ rows }) {
  return (
    <ol className="tw:grid">
      {rows.map(([t, d, s], k) => (
        <li key={t} className="tw:flex tw:gap-3">
          <span className="tw:flex tw:flex-col tw:items-center">
            <span className={`tw:grid tw:size-7 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success)] tw:text-[var(--zella-on-success)]" : s === "now" ? "tw:bg-[var(--zella-live)] tw:text-[var(--zella-on-primary)]" : "tw:border tw:border-border tw:text-muted-foreground"}`}>{s === "done" ? <Icon name="check" size="sm" /> : k + 1}</span>
            {k < rows.length - 1 ? <span aria-hidden="true" className="tw:my-1 tw:w-px tw:flex-1 tw:bg-border" /> : null}
          </span>
          <span className="tw:pb-5"><span className={`tw:block ${s === "now" ? "tw:font-semibold" : ""}`}>{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
        </li>
      ))}
    </ol>
  );
}

// the kit's completion step: an icon, a title, one line, then a card with the details and the actions
function Outcome({ icon, tone, badge, title, lead, children }) {
  return (
    <SignupFrame step="waiting" bare>
      <Card className="tw:shadow-none">
        <CardContent className="tw:grid tw:gap-6 tw:py-4">
          <div className="tw:grid tw:justify-items-center tw:gap-2 tw:text-center">
            <span className={`tw:grid tw:size-12 tw:place-items-center tw:rounded-full ${tone}`}><Icon name={icon} /></span>
            {badge}
            <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">{title}</h1>
            {lead ? <div className="tw:max-w-[520px] tw:text-muted-foreground">{lead}</div> : null}
          </div>
          {children}
        </CardContent>
      </Card>
    </SignupFrame>
  );
}

export function SuWaiting({ afterHours = false }) {
  const rows = afterHours ? TRACK.map((r) => (r[0] === "Zella Voice review" ? [r[0], "Starts at 9 AM Central", "now"] : r)) : TRACK;
  return (
    <Outcome icon={afterHours ? "bedtime" : "hourglass_top"} tone="tw:bg-[var(--zella-primary-soft)]" title="We're reviewing your business"
      lead={afterHours ? <><p>We review signups from 9 AM to 6 PM Central. We'll start yours at 9 AM, and email you at {EXAMPLE.email} as soon as it's done.</p><span className="tw:mt-2 tw:inline-block tw:rounded-full tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:px-2 tw:py-0.5 tw:text-xs">Placeholder hours for the owner to set</span></> : <p>This usually takes 5 to 10 minutes. We'll email you at {EXAMPLE.email} as soon as it's done.</p>}>
      <div className="tw:mx-auto tw:w-full tw:max-w-[440px] tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4"><Track rows={rows} /></div>
      <div className="tw:flex tw:flex-wrap tw:justify-center tw:gap-2"><Button variant="outline" className={TAP}><Icon name="school" size="sm" />Teach Ava more while you wait</Button><Button variant="ghost" className={TAP}><Icon name="help" size="sm" />Help</Button></div>
    </Outcome>
  );
}

const FIX = [["What Ava knows: emergencies", "Add what Ava says about emergencies after 6 PM."], ["Your business", "Use the business name on your registration: Example Pipe Pros LLC."]];

export function SuChanges() {
  return (
    <Outcome icon="edit_note" tone="tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" badge={<StatusBadge tone="warning">Changes asked</StatusBadge>} title="A few changes, then we approve" lead={<p>Zella Voice reviewed your business and needs two things. Nothing is charged again.</p>}>
      <Alert><Icon name="chat" size="sm" /><AlertTitle>Message from Zella Voice</AlertTitle><AlertDescription>Thanks for signing up. Please add your after hours emergency answer and the legal name of your business, then send it back.</AlertDescription></Alert>
      <ul className="tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border">
        {FIX.map(([t, d]) => (
          <li key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:px-4 tw:py-3">
            <span className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]"><Icon name="edit" size="sm" /></span>
            <span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
            <Button variant="outline" className={TAP}>Fix</Button>
          </li>
        ))}
      </ul>
      <div className="tw:grid tw:gap-2"><Button className={`tw:h-12 ${TAP}`} disabled><Icon name="send" size="sm" />Send back for review</Button><span className="tw:text-center tw:text-sm tw:text-muted-foreground">Opens when both are fixed.</span></div>
    </Outcome>
  );
}

export function SuDeclined() {
  return (
    <Outcome icon="block" tone="tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]" badge={<StatusBadge tone="danger">Not approved</StatusBadge>} title="We can't approve Example Pipe Pros"
      lead={<p>We couldn't confirm that the photo ID matches the business owner. You're welcome to sign up again with a matching ID.</p>}>
      <dl className="tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:text-sm">
        <div className="tw:flex tw:items-start tw:justify-between tw:gap-4 tw:px-4 tw:py-3"><dt className="tw:text-muted-foreground">Full refund</dt><dd className="tw:text-right tw:font-medium">{money(TOTAL)}, the {money(NOVA.setup)} setup fee included</dd></div>
        <div className="tw:flex tw:items-start tw:justify-between tw:gap-4 tw:px-4 tw:py-3"><dt className="tw:text-muted-foreground">Back to</dt><dd className="tw:text-right tw:font-medium">Card ending 4242, usually in 5 to 10 business days</dd></div>
        <div className="tw:flex tw:items-start tw:justify-between tw:gap-4 tw:px-4 tw:py-3"><dt className="tw:text-muted-foreground">Phone number</dt><dd className="tw:text-right tw:font-medium">None was bought</dd></div>
        <div className="tw:flex tw:items-start tw:justify-between tw:gap-4 tw:px-4 tw:py-3"><dt className="tw:text-muted-foreground">Your information</dt><dd className="tw:text-right tw:font-medium">Your ID photo and signup details are deleted after 30 days</dd></div>
      </dl>
      <div className="tw:flex tw:flex-wrap tw:justify-center tw:gap-2"><Button variant="outline" className={TAP}><Icon name="mail" size="sm" />Contact Zella Voice</Button><Button variant="ghost" className={TAP}>Delete my information now</Button></div>
    </Outcome>
  );
}

/* ---------------- 11. Welcome after approval ---------------- */

// integrations are only here, after go live (owner, 21 Dec 2026): never a sign-up step
const FINISH = [
  ["event_available", "Connect your calendar and booking tools", "Google Calendar, Outlook, Jobber or Housecall Pro, so Ava books straight into them.", "Connect"],
  ["sms", "Messaging", "Callbacks on and a text summary to you after each call.", "Review"],
  ["school", "Teach Ava more", "Add prices, more questions and your service area details.", "Open"],
  ["group_add", "Invite your team", "Nova includes 5 team members.", "Invite"],
];

export function SuWelcome() {
  return (
    <Outcome icon="celebration" tone="tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" title="You're live" lead={<p>Example Pipe Pros is approved. Ava is answering your calls now.</p>}>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:bg-primary tw:p-5 tw:text-primary-foreground">
        <span><span className="tw:block tw:text-sm tw:opacity-80">Your Zella Voice number</span><span className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold tw:tabular-nums">(512) 555 0188</span></span>
        <span className="tw:flex tw:items-center tw:gap-2 tw:text-sm"><span className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-live)]" />Ava is answering</span>
      </div>
      <div>
        <div className="tw:mb-2 tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">Finish setting up</span><span className="tw:text-sm tw:text-muted-foreground">0 of 4 done</span></div>
        <ul className="tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border">
          {FINISH.map(([icon, t, d, act]) => (
            <li key={t} className="tw:flex tw:items-center tw:gap-3 tw:px-4 tw:py-3">
              <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} size="sm" /></span>
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
              <Button variant="outline" className={TAP}>{act}</Button>
            </li>
          ))}
        </ul>
      </div>
      <Button size="lg" className={`tw:h-12 tw:w-full ${TAP}`}>Open my CRM<Icon name="arrow_forward" size="sm" /></Button>
    </Outcome>
  );
}

/* ---------------- The notes page for the owner (the only place notes appear) ---------------- */

const NOTES = [
  "Order and rules follow the Zella Voice architecture §10.21 (D-324, D-320, D-321, D-79, D-323, D-332), with the owner's changes of 21 Dec 2026.",
  "Sign-in is Google, Apple, or an emailed 6 digit code. No password. The bot check runs invisibly, so nothing is shown for it.",
  "The industry is a simple dropdown, A to Z. The six regulated industries are listed with \"Talk to Zella Voice\" and can't be chosen (BIZ-8).",
  "Teach your receptionist (new step 4): Zella Voice reads the website, the owner confirms each card (services and prices, hours, service area, common questions, emergencies, transfers, never say or promise), and tries Ava in a short chat. What is confirmed becomes what the receptionist answers from. If the website can't be read, the owner types the services in.",
  "Plans, prices, setup fees, add-ons, industries and voices are production's price list v11, read only. Everything about Example Pipe Pros is made up.",
  "Add-ons use the same compact list with switches approved on Renew plan. Packs aren't sold at signup.",
  "Payment follows the UI Kit checkout page, with the kit's Credit card tilt. The picture shows only the last four digits, and stays still on touch and with reduced motion. No trial; automatic payment on, with the approved words.",
  "Integrations are not a signup step. Connect your calendar and booking tools is the first Finish setting up card after go live.",
  "The number is held at signup and bought only when a Zella Voice owner approves (D-320). Keep my number is forwarding; moving the number comes later.",
  "Waiting says 5 to 10 minutes. The after hours wording and the review hours (9 AM to 6 PM Central) are placeholders for you to set. Declined: \"deleted after 30 days\" is a draft for you and counsel to confirm.",
];

export function SuNotes() {
  return (
    <SignupFrame step="notes" title="Notes for the owner" lead="Not part of the product. What each signup screen follows, and what is still yours to decide." back={false} next={null}>
      <ul className="tw:grid tw:gap-3 tw:text-sm">{NOTES.map((n) => <li key={n} className="tw:flex tw:gap-2"><Icon name="sticky_note_2" size="sm" className="tw:shrink-0 tw:text-[var(--zella-info)]" />{n}</li>)}</ul>
    </SignupFrame>
  );
}
