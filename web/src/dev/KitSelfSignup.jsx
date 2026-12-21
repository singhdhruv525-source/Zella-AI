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
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Tilt } from "@/components/zv/Tilt.jsx";
import { Icon } from "@/Icon";
import { ADDONS, EXAMPLE, INDUSTRIES, PLANS, money } from "./signup/signupData.js";
import { AuthSplit } from "./signup/AuthSplit.jsx";
import { PlanLabel, SignupFrame, TAP, TopBar } from "./signup/SignupParts.jsx";
import { VoiceSelect } from "../settings/VoiceSelect";
import { languagesOf } from "../settings/voiceChoices";
import "../settings/settings.css";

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
    <AuthSplit eyebrow="Step 1 of 9" title={code ? "Check your email" : "Let's get Ava answering for you"}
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
    <SignupFrame step="consent" title="How Ava handles your calls" lead="Four things to know before we start." back={false} next={["Agree and continue", "arrow_forward"]}>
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
export function SuBusiness({ open = false, saved = "saved" }) {
  const [several, setSeveral] = useState("one");
  const [industry, setIndustry] = useState(open ? undefined : "Plumbing");
  return (
    <SignupFrame step="business" title="First, the basics" lead="Tell us where you work and what you do." saved={saved}>
      <FieldGroup>
        <Field><FieldLabel htmlFor="biz-web">Your website</FieldLabel><Input id="biz-web" defaultValue={EXAMPLE.website} inputMode="url" className="tw:h-11" /><FieldDescription>Optional. Ava reads it in the next step. No website? You can add one later.</FieldDescription></Field>
        <Field><FieldLabel htmlFor="biz-name">Business name</FieldLabel><Input id="biz-name" defaultValue={EXAMPLE.business} className="tw:h-11" /><FieldDescription>Filled in from your website.</FieldDescription></Field>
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
        <Field><FieldLabel htmlFor="biz-addr">Address</FieldLabel><Input id="biz-addr" defaultValue="100 Example Street, Austin, TX 78701" className="tw:h-11" /><FieldDescription>Time zone: {EXAMPLE.zone}, from your address.</FieldDescription></Field>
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
function KnowCard({ icon, title, description, confirmed, suggested, add, children, empty, later }) {
  return (
    <Card className="tw:gap-3 tw:shadow-none">
      <CardHeader>
        <CardTitle className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><Icon name={icon} size="sm" />{title}{confirmed ? <StatusBadge tone="success">That's right</StatusBadge> : suggested ? <StatusBadge tone="info">Suggested for plumbing</StatusBadge> : null}</CardTitle>
        {description || later ? <CardDescription>{description}{later ? <span className="tw:block tw:text-xs">You can do this later.</span> : null}</CardDescription> : null}
        <CardAction><Button variant="ghost" className={TAP}><Icon name="edit" size="sm" />Edit</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">{empty ?? children}</CardContent>
      <CardFooter className="tw:justify-between tw:gap-2 tw:border-t tw:pt-3">
        {add ? <Button variant="ghost" className={`tw:px-2 ${TAP}`}><Icon name="add" size="sm" />{add}</Button> : <span />}
        {confirmed ? <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Confirmed</span> : <Button variant="outline" className={TAP} disabled={Boolean(empty)}><Icon name="check" size="sm" />That's right</Button>}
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
      <CardHeader><CardTitle>Try it</CardTitle><CardDescription>Ask Ava anything a caller would. She answers only from what's on this page.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2">
        {disabled ? <p className="tw:text-sm tw:text-muted-foreground">Once Ava knows your services, try her here.</p> : CHAT.map(([who, t], i) => (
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
          <InputGroupInput placeholder="Try: Do you come out on Sundays?" aria-label="Ask Ava something" disabled={disabled} />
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
    <SignupFrame step="teach" title="Show Ava the ropes" lead="Ava learns from your website in about a minute. You check her homework." wide aside={<TryIt disabled={importing || failed} />} hint={failed ? "Add at least one service to continue." : importing ? "Ava is still reading…" : undefined} saved={state === "done" ? "saved" : undefined}>
      <div className="tw:grid tw:gap-4">
        <Card className="tw:gap-3 tw:shadow-none">
          <CardHeader><CardTitle>Ava reads your website</CardTitle><CardDescription>Services, prices, hours and common questions. You check everything below.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3">
            <div className="tw:flex tw:gap-2"><Input defaultValue={EXAMPLE.website} inputMode="url" aria-label="Website" className="tw:h-11" /><Button className="tw:h-11" variant={failed ? "default" : "outline"} disabled={importing}>{failed ? <><Icon name="refresh" size="sm" />Try again</> : <><Icon name="download" size="sm" />Import again</>}</Button></div>
            {importing ? (
              <div className="tw:grid tw:gap-2" role="status">
                <div className="tw:flex tw:justify-between tw:text-sm"><span className="tw:font-medium">Reading examplepipepros.com…</span><span className="tw:tabular-nums tw:text-muted-foreground">3 of 5 pages</span></div>
                <Progress value={60} aria-label="Reading your website, 3 of 5 pages" />
                <ul className="tw:grid tw:gap-1 tw:text-sm">
                  <li className="tw:flex tw:items-center tw:gap-2 tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Found your services.</li>
                  <li className="tw:flex tw:items-center tw:gap-2 tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Found your hours.</li>
                  <li className="tw:flex tw:items-center tw:gap-2 tw:text-muted-foreground"><Spinner />Looking for common questions.</li>
                </ul>
              </div>
            ) : failed ? (
              <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]"><Icon name="error" size="sm" /><AlertTitle>We couldn't read your website, but no problem.</AlertTitle><AlertDescription>Tell Ava in your own words below. You can try the website again any time.</AlertDescription></Alert>
            ) : (
              <div className="tw:grid tw:gap-2"><p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-medium"><Icon name="school" size="sm" />Ava knows 5 of 7 things. The more she knows, the fewer calls she passes to you.</p><Progress value={71} aria-label="Ava knows 5 of 7 things" /></div>
            )}
          </CardContent>
        </Card>
        <div className="tw:grid tw:items-start tw:gap-4 tw:xl:grid-cols-2">
          <KnowCard icon="home_repair_service" title="What you do and what it costs" confirmed={state === "done"} add="Add a service"
            empty={importing ? sk : failed ? <NoneYet text="No services yet." add="Add a service" /> : undefined}><Rows rows={SERVICES} remove /></KnowCard>
          <KnowCard icon="schedule" title="When you're open" confirmed={state === "done"} suggested={failed}
            empty={importing ? sk : undefined}><Rows rows={HOURS} /></KnowCard>
          <KnowCard icon="map" title="Where you work" add="Add a place" later suggested={failed}
            empty={importing ? sk : undefined}><p>Austin, Texas, and 25 miles around.</p><div className="tw:flex tw:flex-wrap tw:gap-2">{["Round Rock", "Cedar Park", "Pflugerville", "Georgetown"].map((c) => <span key={c} className="tw:inline-flex tw:min-h-[32px] tw:items-center tw:rounded-full tw:border tw:border-border tw:px-3">{c}</span>)}</div></KnowCard>
          <KnowCard icon="quiz" title="What callers ask" description="And what Ava says back." add="Add a question"
            empty={importing ? sk : failed ? <NoneYet text="No questions yet." add="Add a question" /> : undefined}><Rows rows={QUESTIONS} remove /></KnowCard>
          <KnowCard icon="emergency" title="When it's an emergency" description="What counts as urgent, and what Ava does." suggested add="Add an emergency"
            empty={importing ? sk : undefined}><div className="tw:flex tw:flex-wrap tw:gap-2">{EMERGENCY.map((c) => <span key={c} className="tw:inline-flex tw:min-h-[32px] tw:items-center tw:rounded-full tw:bg-[var(--zella-danger-bg)] tw:px-3 tw:text-[var(--zella-danger)]">{c}</span>)}</div><p><span className="tw:font-medium">Then:</span> put the caller through to the plumber on call. If no one answers in 30 seconds, take a message and text you.</p></KnowCard>
          <KnowCard icon="phone_forwarded" title="Who Ava passes calls to" description="And when." add="Add a person"
            empty={importing ? sk : undefined}><Rows rows={TRANSFERS} remove /></KnowCard>
          <KnowCard icon="block" title="Things Ava never says" description="Whatever the caller asks." suggested add="Add a rule" later
            empty={importing ? sk : undefined}><ul className="tw:grid tw:gap-1.5">{NEVER.map((n) => <li key={n} className="tw:flex tw:gap-2"><Icon name="do_not_disturb_on" size="sm" className="tw:text-[var(--zella-danger)]" />{n}</li>)}</ul></KnowCard>
        </div>
        <div className="tw:lg:hidden"><TryIt disabled={importing || failed} /></div>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 5. Give Ava a voice: the same voice carousel as Create Business and Settings > Voice ---------------- */

// owner, 21 Dec 2026: the voice is chosen with the carousel the admin's Create Business wizard and Settings > Voice
// already use (VoiceSelect), with its own cards and play buttons. In the build the list is the approved voices and a
// sample plays through the voice samples feature; here the voices are made up in the same shape (id, name, provider,
// language, gender) and nothing is saved.
// mock-up only: never calls the voice-sample function; play answers "not available" in words
const inertSample = async () => ({ data: { ok: false, state: "not_available" }, error: null });

const MOCK_VOICES = [
  { id: "a0e99841-438c-4a64-b679-ae501e7d6091", name: "Marissa", provider: "cartesia", language: "en", gender: "female" },
  { id: "b7d50908-b17c-442d-ad8d-810c63997ed9", name: "Burt", provider: "cartesia", language: "en", gender: "male" },
  { id: "c2ac25f9-ecc4-4f56-9095-651354df60c0", name: "Andrea", provider: "cartesia", language: "en", gender: "female" },
  { id: "d46abd1d-2d02-43e8-819f-51fb652c1c61", name: "Steve", provider: "cartesia", language: "en", gender: "male" },
  { id: "e3c8ba4e-8d3f-4d0b-9f1c-2b7a6c1e5f10", name: "Lucía", provider: "cartesia", language: "es", gender: "female" },
  { id: "f5a1d2c3-6b7e-4f80-9a1b-2c3d4e5f6a7b", name: "Mateo", provider: "cartesia", language: "es", gender: "male" },
];
const LANGS = [["en", "English"], ["es", "Spanish"], ["en+es", "English and Spanish"]];
// the carousel's own colour names, mapped to the Zella Voice tokens (settings.css reads --zs-*)
const ZS = { "--zs-surface": "var(--zella-card)", "--zs-subtle": "var(--zella-alt)", "--zs-border": "var(--zella-border)", "--zs-border-strong": "var(--zella-border-strong)",
  "--zs-text": "var(--zella-text)", "--zs-text-2": "var(--zella-text-2)", "--zs-muted": "var(--zella-text-faint)", "--zs-accent": "var(--zella-primary)",
  "--zs-accent-hover": "var(--zella-primary-hover)", "--zs-accent-soft": "var(--zella-primary-soft)", "--zs-success": "var(--zella-success)",
  "--zs-success-bg": "var(--zella-success-bg)", "--zs-warning": "var(--zella-warning)", "--zs-warning-bg": "var(--zella-warning-bg)",
  "--zs-danger": "var(--zella-danger)", "--zs-danger-bg": "var(--zella-danger-bg)", "--zs-radius": "var(--zella-radius-card)", "--zs-radius-sm": "var(--zella-radius-sm)" };

export function SuReceptionist({ lang: l0 = "en", voice: v0 = MOCK_VOICES[0].id }) {
  const [lang, setLang] = useState(l0);
  const [voice, setVoice] = useState(v0);
  const labelId = "rc-voice-label";
  return (
    <SignupFrame step="receptionist" title="Give Ava a voice" lead="Pick the one that sounds like your front desk." saved="saved">
      <FieldGroup>
        <div className="tw:grid tw:gap-5 tw:sm:grid-cols-2">
          <Field><FieldLabel htmlFor="rc-name">Her name</FieldLabel><Input id="rc-name" defaultValue="Ava" className="tw:h-11" /></Field>
          <Field>
            <FieldLabel htmlFor="rc-lang">Languages</FieldLabel>
            <NativeSelect id="rc-lang" value={lang} onChange={(e) => setLang(e.target.value)} className="tw:w-full">
              {LANGS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
            </NativeSelect>
            <FieldDescription>Included in every plan.</FieldDescription>
          </Field>
        </div>
        <Field>
          <FieldLabel id={labelId}>Voice</FieldLabel>
          <div className="zs" style={ZS}>
            <VoiceSelect value={voice} onChange={(e) => setVoice(e.target.value)} choices={MOCK_VOICES} languages={languagesOf(lang)} defaultName="Marissa" defaultId={MOCK_VOICES[0].id} labelledBy={labelId} loadSample={inertSample} />
          </div>
          <FieldDescription>Press play to hear a sample. Voices in your languages come first. You can change it later in Settings.</FieldDescription>
        </Field>
        <Field><FieldLabel htmlFor="rc-greet">How she answers</FieldLabel><Textarea id="rc-greet" rows={2} defaultValue="Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?" /></Field>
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

// each plan's tint and ink tokens, named in full so every token the page reads is a defined one
const TINTS = {
  core: { background: "var(--zella-plan-core-tint)", color: "var(--zella-plan-core-ink)" },
  nova: { background: "var(--zella-plan-nova-tint)", color: "var(--zella-plan-nova-ink)" },
  apex: { background: "var(--zella-plan-apex-tint)", color: "var(--zella-plan-apex-ink)" },
  custom: { background: "var(--zella-plan-custom-tint)", color: "var(--zella-plan-custom-ink)" },
};
const tint = (k) => TINTS[k] ?? TINTS.custom;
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
    <SignupFrame step="plan" title="Choose how much Ava does" lead="Change it any time from your CRM. Every plan includes Ava and your CRM; prices are plus applicable sales tax." wide saved="saved">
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

export function SuReview({ busy = false }) {
  return (
    <SignupFrame step="review" title="One last look" lead="Check everything before you pay. Edit any part and come back here." next={["Continue to payment", "arrow_forward"]} busy={busy} wide aside={<TotalCard />}>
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

// What the card picture can show (Stripe's Payment Element, checked in Stripe's docs on 21 Dec 2026): the card number,
// expiry and security code live inside Stripe's secure frames, so Zella Voice never sees them. Stripe's change event only
// tells the page the card brand and whether the form is complete. So the picture shows the brand once it is known, the
// name on the card (our own field), "•••• •••• •••• ••••" always, and the last four digits only after payment, when the
// server sends them back.
const BRAND = { visa: "VISA", mastercard: "Mastercard", amex: "AMEX" };

function CardPicture({ name, brand, last4 }) {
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
        <p className="tw:font-[family-name:var(--zella-font-mono)] tw:text-lg tw:tracking-widest" aria-label={last4 ? `Card ending ${last4}` : "Card number, hidden"}>•••• •••• •••• {last4 ?? "••••"}</p>
        <div className="tw:flex tw:items-end tw:justify-between tw:gap-3 tw:text-xs tw:uppercase">
          <span className="tw:opacity-80">{name || "Name on card"}</span>
          {brand ? <span className="tw:text-base tw:font-bold tw:italic tw:tracking-wide">{BRAND[brand]}</span> : <span className="tw:opacity-50">Card</span>}
        </div>
      </div>
    </Tilt>
  );
}

// Stripe's Express Checkout Element: the wallet buttons above the card form, as Stripe shows them
function ExpressCheckout() {
  const wallet = "tw:flex tw:h-12 tw:items-center tw:justify-center tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-primary)] tw:text-base tw:font-semibold tw:text-[var(--zella-on-primary)]";
  return (
    <div className="tw:grid tw:gap-3">
      <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2">
        <button type="button" aria-label="Pay with Apple Pay" className={wallet}><Icon name="ios" size="sm" />Pay</button>
        <button type="button" aria-label="Pay with Google Pay" className={wallet}><span className="tw:font-bold">G</span>Pay</button>
      </div>
      <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or pay by card<Separator className="tw:flex-1" /></div>
    </div>
  );
}

// Stripe's Payment Element, layout "tabs" with Card first, styled with Stripe's Appearance API to our tokens (Geist,
// midnight text, coral focus, our radius). Everything inside the dashed frame is Stripe's: a picture here, a secure frame
// in the build.
// the payment method choice: a real radio group (arrow keys, Space), as Stripe's own tabs behave
function PayMethods() {
  const [method, setMethod] = useState("card");
  const opt = "tw:flex tw:min-h-[56px] tw:cursor-pointer tw:flex-col tw:justify-center tw:gap-0.5 tw:rounded-[var(--zella-radius-control)] tw:bg-card tw:px-3 tw:text-sm tw:has-[:focus-visible]:shadow-[var(--zella-focus)]";
  return (
    <RadioGroup value={method} onValueChange={setMethod} aria-label="Payment method" className="tw:grid tw:grid-cols-2 tw:gap-2">
      {[["card", "credit_card", "Card"], ["bank", "account_balance", "US bank account"]].map(([v, icon, label]) => (
        <label key={v} className={`${opt} ${method === v ? "tw:border-2 tw:border-[var(--zella-live)] tw:font-semibold" : "tw:border tw:border-border tw:text-muted-foreground"}`}>
          <RadioGroupItem value={v} className="tw:sr-only" />
          <Icon name={icon} size="sm" />{label}
        </label>
      ))}
    </RadioGroup>
  );
}

function PaymentElement({ declined }) {
  const field = "tw:flex tw:h-11 tw:items-center tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-card tw:px-3 tw:text-sm tw:text-muted-foreground";
  return (
    <div className="tw:grid tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-4">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><span className="tw:flex tw:items-center tw:gap-1.5 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider tw:text-muted-foreground"><Icon name="lock" size="sm" />Stripe's secure form</span><span className="tw:text-xs tw:text-muted-foreground">Zella Voice never sees these details</span></div>
      <PayMethods />
      <div className="tw:grid tw:gap-1.5"><span className="tw:text-sm">Card number</span><div className={`${field} tw:justify-between ${declined ? "tw:border-[var(--zella-danger)]" : "tw:border-[var(--zella-live)] tw:ring-2 tw:ring-[var(--zella-primary-ring)]"}`}><span>4242 4242 4242 4242</span><span className="tw:rounded tw:border tw:px-1.5 tw:text-[11px] tw:font-bold tw:italic tw:text-foreground">VISA</span></div>
        {declined ? <span className="tw:text-sm tw:text-[var(--zella-danger)]">Your card has insufficient funds.</span> : null}</div>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3">
        <div className="tw:grid tw:gap-1.5"><span className="tw:text-sm">Expiration date</span><div className={`${field} tw:border-border`}>09 / 29</div></div>
        <div className="tw:grid tw:gap-1.5"><span className="tw:text-sm">Security code</span><div className={`${field} tw:border-border`}>•••</div></div>
      </div>
      <div className="tw:grid tw:grid-cols-2 tw:gap-3">
        <div className="tw:grid tw:gap-1.5"><span className="tw:text-sm">Country</span><div className={`${field} tw:justify-between tw:border-border`}>United States<Icon name="expand_more" size="sm" /></div></div>
        <div className="tw:grid tw:gap-1.5"><span className="tw:text-sm">ZIP</span><div className={`${field} tw:border-border`}>78701</div></div>
      </div>
    </div>
  );
}

// a check that bursts once after payment (the celebration moment); still with reduced motion
function PaidBurst() {
  return (
    <div className="tw:flex tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:p-4" role="status">
      <span className="tw:relative tw:grid tw:size-12 tw:place-items-center">
        <span className="tw:absolute tw:inset-0 tw:rounded-full tw:bg-[var(--zella-success)] tw:opacity-30 tw:motion-safe:animate-ping" aria-hidden="true" />
        <span className="tw:relative tw:grid tw:size-12 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success)] tw:text-[var(--zella-on-success)]"><Icon name="check" /></span>
      </span>
      <span><span className="tw:block tw:font-semibold">Paid. Thank you.</span><span className="tw:text-sm tw:text-[var(--zella-text-2)]">{money(TOTAL)} on the card ending 4242. A receipt is on its way to your email.</span></span>
    </div>
  );
}

// declined: Stripe declined the card; paid: the server sent back the last four digits
export function SuPayment({ declined = false, paid = false }) {
  const [name, setName] = useState("Alex Rivera");
  const pay = <><Button size="lg" className={`tw:h-12 tw:w-full ${TAP}`}><Icon name="lock" size="sm" />Pay {money(TOTAL)}</Button><p className="tw:flex tw:items-center tw:justify-center tw:gap-1 tw:text-center tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" />Paid securely with Stripe, the payment service.</p></>;
  const bar = (
    <div className="tw:mx-auto tw:flex tw:items-center tw:justify-between tw:gap-3 tw:lg:hidden">
      <span><span className="tw:block tw:text-xs tw:text-muted-foreground">Total today, plus tax</span><span className="tw:text-lg tw:font-semibold">{money(TOTAL)}</span></span>
      <Button className={TAP}><Icon name="lock" size="sm" />Pay</Button>
    </div>
  );
  return (
    <SignupFrame step="payment" title="Pay and start setup" lead="Pay for your plan and setup. Nothing goes live until Zella Voice approves your business." wide footer={bar} aside={<TotalCard action={paid ? null : pay} />}>
      <div className="tw:grid tw:gap-6">
        {paid ? <PaidBurst /> : null}
        {declined ? (
          <Alert className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
            <Icon name="error" size="sm" />
            <AlertTitle>Your card was declined. You weren't charged.</AlertTitle>
            <AlertDescription><p>Your bank said the card has insufficient funds. Try another card, or try again later.</p><Button className={`tw:mt-3 ${TAP}`}><Icon name="refresh" size="sm" />Try again</Button></AlertDescription>
          </Alert>
        ) : null}
        <Card className="tw:shadow-none">
          <CardHeader><CardTitle>Payment details</CardTitle><CardDescription>Stripe, the payment service, holds your card. Card details never reach Zella Voice.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:items-start tw:gap-6 tw:md:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
            <div className="tw:flex tw:justify-center tw:md:order-2 tw:md:pt-14"><CardPicture name={name} brand="visa" last4={paid ? "4242" : undefined} /></div>
            <div className="tw:grid tw:gap-4">
              <ExpressCheckout />
              <Field><FieldLabel htmlFor="card-name">Name on card</FieldLabel><Input id="card-name" value={name} onChange={(e) => setName(e.target.value)} autoComplete="cc-name" className="tw:h-11" /></Field>
              <PaymentElement declined={declined} />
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
    ["Call Ava yourself (recommended)", stage === "call" ? "Ava is on the line." : stage === "ready" ? "1 call, 1:12." : "One call of up to 2 minutes from your own phone.", stage === "call" ? "now" : stage === "ready" ? "done" : "next", "Call Ava", "call", RECOMMENDED],
  ];
}

function TestCall() {
  return (
    <Panel title="Call Ava yourself" description="One call of up to 2 minutes. Call (512) 555 0100 from your own phone and talk to Ava like a customer would.">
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
    <SignupFrame step="setup" title="Almost there" lead="A few quick things before we go live. Your answers save as you go." back={false} next={["Submit for approval", "send"]} hint={ready ? undefined : "Opens when your ID, phone and notifications are done."}>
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
function Outcome({ icon, tone, badge, title, lead, children, burst }) {
  return (
    <SignupFrame step="waiting" bare>
      <Card className="tw:shadow-none">
        <CardContent className="tw:grid tw:gap-6 tw:py-4">
          <div className="tw:grid tw:justify-items-center tw:gap-2 tw:text-center">
            <span className="tw:relative tw:grid tw:size-12 tw:place-items-center">{burst ? <span className="tw:absolute tw:inset-0 tw:rounded-full tw:bg-[var(--zella-success)] tw:opacity-30 tw:motion-safe:animate-ping" aria-hidden="true" /> : null}<span className={`tw:relative tw:grid tw:size-12 tw:place-items-center tw:rounded-full ${tone}`}><Icon name={icon} /></span></span>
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
    <Outcome icon={afterHours ? "bedtime" : "hourglass_top"} tone="tw:bg-[var(--zella-primary-soft)]" title="We're looking over your business"
      lead={afterHours ? <><p>We review signups from 9 AM to 6 PM Central. We'll start yours at 9 AM, and email you at {EXAMPLE.email} as soon as it's done.</p><span className="tw:mt-2 tw:inline-block tw:rounded-full tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:px-2 tw:py-0.5 tw:text-xs">Placeholder hours for the owner to set</span></> : <p>This usually takes 5 to 10 minutes. We'll email you at {EXAMPLE.email} the moment you're approved.</p>}>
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

/* ---------------- 10b. Almost ready, then two step sign in, optional (D-336; owner 21 Dec 2026, replacing D-334's "required") ---------------- */

const READY = [["call", "Number", "done", "(512) 555 0188 is yours"], ["support_agent", "Receptionist", "now", "Ava is learning your business"], ["sms", "Texting", "next", "Your texting profile"], ["fact_check", "Final checks", "next", "Test calls on your new line"]];

export function SuAlmostReady() {
  return (
    <Outcome icon="rocket_launch" tone="tw:bg-[var(--zella-primary-soft)]" badge={<StatusBadge tone="success">Approved</StatusBadge>} title="Almost ready"
      lead={<p>Ava is getting ready. We're setting up your number and your receptionist. This usually takes a few minutes, and we'll email you when she's live.</p>}>
      <ol className="tw:grid tw:gap-2 tw:sm:grid-cols-4">
        {READY.map(([icon, t, s, d], i) => (
          <li key={t} className={`tw:grid tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:p-4 ${s === "now" ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
            <span className={`tw:grid tw:size-9 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : s === "now" ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}>{s === "now" ? <Spinner /> : <Icon name={s === "done" ? "check" : icon} size="sm" />}</span>
            <span className="tw:text-xs tw:tabular-nums tw:text-muted-foreground">{i + 1} of 4</span>
            <span className="tw:font-semibold">{t}</span>
            <span className="tw:text-sm tw:text-muted-foreground">{s === "done" ? d : s === "now" ? d : "Next"}</span>
          </li>
        ))}
      </ol>
      <p className="tw:text-center tw:text-sm tw:text-muted-foreground">You can close this page. Nothing you set up is lost.</p>
    </Outcome>
  );
}

// a made up QR picture (a pattern, not a real code)
function QrPicture() {
  const cells = Array.from({ length: 21 * 21 }, (_, i) => {
    const x = i % 21, y = Math.floor(i / 21);
    const finder = (a, b) => x >= a && x < a + 7 && y >= b && y < b + 7 && (x === a || x === a + 6 || y === b || y === b + 6 || (x > a + 1 && x < a + 5 && y > b + 1 && y < b + 5));
    if (finder(0, 0) || finder(14, 0) || finder(0, 14)) return true;
    if ((x < 8 && y < 8) || (x > 12 && y < 8) || (x < 8 && y > 12)) return false;
    return ((x * 7 + y * 13 + x * y) % 5) < 2;
  });
  return (
    <div className="tw:mx-auto tw:grid tw:size-44 tw:grid-cols-[repeat(21,minmax(0,1fr))] tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-[var(--zella-on-primary)] tw:p-2" role="img" aria-label="QR code for your authenticator app">
      {cells.map((on, i) => <span key={i} className={on ? "tw:bg-[var(--zella-primary)]" : ""} />)}
    </div>
  );
}

export function SuTwoStep() {
  return (
    <AuthSplit eyebrow="One last thing" title="Protect your account" lead="Add two step sign in to keep your calls and customers safe. It's optional and takes a minute.">
      <ol className="tw:grid tw:gap-4 tw:text-sm">
        <li className="tw:grid tw:gap-3"><span><span className="tw:font-semibold">1. Scan this with your authenticator app.</span> Google Authenticator, Microsoft Authenticator or 1Password all work.</span><QrPicture /><span className="tw:text-center tw:text-muted-foreground">Can't scan it? <a href="#key" className="tw:font-semibold tw:text-foreground tw:underline">Show the setup key</a></span></li>
        <li className="tw:grid tw:gap-3"><span className="tw:font-semibold">2. Type the 6 digit code it shows.</span>
          <div className="tw:flex tw:justify-center tw:gap-2" role="group" aria-label="Authenticator code">
            {["7", "3", "0", "", "", ""].map((d, i) => (
              <span key={i} className={`tw:grid tw:h-14 tw:w-12 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:border tw:bg-card tw:text-2xl tw:font-semibold ${i === 3 ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-[var(--zella-border-strong)]"}`}>{d}</span>
            ))}
          </div>
        </li>
      </ol>
      <div className="tw:grid tw:gap-2">
        <Button className={`tw:w-full ${TAP}`} disabled>Turn on and open my CRM</Button>
        <Button variant="outline" className={`tw:w-full ${TAP}`}>Skip for now</Button>
      </div>
      <p className="tw:text-center tw:text-sm tw:text-muted-foreground">You can turn this on any time in Settings, Security. When it's on, you enter a code from the app when you sign in on a new device.</p>
    </AuthSplit>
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
    <Outcome icon="celebration" tone="tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" burst title="Ava is live." lead={<p>Your phone is in good hands. Example Pipe Pros is approved, and Ava is answering your calls now.</p>}>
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
