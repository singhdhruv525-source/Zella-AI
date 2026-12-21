// Development only: the WEB self sign-up mock-ups for the owner's approval (/dev/mockups/su-*), matching the Zella Voice
// architecture §10.21 (D-324 order, D-320, D-321, D-79, D-323, D-332; owner answers of 21 Dec 2026). Built from the
// owner's shadcn UI Kit (auth, onboarding, pricing and checkout patterns) in the Zella Voice palette and Geist. Plans,
// add-ons, industries and voices are production's (read only); the example business is made up (BIZ-9). Nothing is
// saved and nothing calls a server. Notes for the owner live only on the notes page (su-notes).
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Separator } from "@/components/ui/separator";
import { Switch } from "@/components/ui/switch";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { ADDONS, EXAMPLE, INDUSTRIES, PLANS, VOICES, money } from "./signup/signupData.js";
import { PlanLabel, SectionLabel, SignupFrame, TAP } from "./signup/SignupParts.jsx";
import { Textarea } from "@/components/ui/textarea";


// a choice card: a whole card is the target, with a radio mark
function Choice({ id, value, title, icon, children, badge, checked }) {
  return (
    <label htmlFor={id} className={`tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-4 ${checked ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
      <RadioGroupItem id={id} value={value} className="tw:mt-1" />
      <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-1">
        <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">{icon ? <Icon name={icon} size="sm" /> : null}{title}{badge}</span>
        <span className="tw:text-sm tw:text-muted-foreground">{children}</span>
      </span>
    </label>
  );
}

/* ---------------- 0. Welcome: see how it works (the demo and its guided tour) ---------------- */

export function SuDemo() {
  const rows = [["Jamie Example", "Water heater, leaking", "Booked Tue 9:00 AM", "success", "Booked"],
    ["Taylor Example", "Quote for a bathroom", "Call back today", "warning", "Call back"],
    ["Morgan Example", "Clogged kitchen drain", "Urgent, sent to on call", "danger", "Urgent"]];
  return (
    <SignupFrame step="demo" back={false} next={null} wide>
      <div className="tw:mb-6 tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
        <div>
          <StatusBadge tone="info">Sample data</StatusBadge>
          <h1 className="tw:mt-2 tw:text-[length:var(--zella-text-page)] tw:font-semibold">See how Zella Voice works</h1>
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
              <Card key={l} className="tw:gap-1 tw:py-4"><CardContent><div className="tw:text-sm tw:text-muted-foreground">{l}</div><div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{v}</div></CardContent></Card>
            ))}
          </div>
          <Card className="tw:relative">
            <CardHeader><CardTitle>Today's calls</CardTitle><CardDescription>Every call your AI receptionist answered, and what it did.</CardDescription></CardHeader>
            <CardContent className="tw:divide-y tw:divide-border">
              {rows.map(([who, what, did, tone, word]) => (
                <div key={who} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:py-3">
                  <div><div className="tw:font-medium">{who}</div><div className="tw:text-sm tw:text-muted-foreground">{what}</div></div>
                  <div className="tw:flex tw:items-center tw:gap-2"><span className="tw:text-sm">{did}</span><StatusBadge tone={tone}>{word}</StatusBadge></div>
                </div>
              ))}
            </CardContent>
            {/* the guided tour's step, pointing at the list */}
            <div role="dialog" aria-label="Tour, step 4 of 4" className="tw:absolute tw:right-4 tw:top-[-12px] tw:z-10 tw:w-[300px] tw:max-w-[calc(100%-2rem)] tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4 tw:shadow-[var(--zella-shadow-pop)]">
              <div className="tw:text-xs tw:text-muted-foreground">Tour, 4 of 4</div>
              <div className="tw:mt-1 tw:font-semibold">Urgent calls never wait</div>
              <p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">When a caller has an emergency, your AI receptionist sends it straight to the person on call and tells you.</p>
              <div className="tw:mt-3 tw:flex tw:justify-between tw:gap-2"><Button variant="ghost" className={TAP}>Back</Button><Button className={TAP}>Get started</Button></div>
            </div>
          </Card>
        </div>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 1. Create your account (1Password and Around pattern) ---------------- */

export function SuAccount({ code = false }) {
  return (
    <SignupFrame step="account" back={false} next={null}>
      <div className="tw:mx-auto tw:grid tw:max-w-[420px] tw:gap-6 tw:pt-4">
        <div className="tw:text-center">
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">{code ? "Check your email" : "Create your account"}</h1>
          <p className="tw:mt-2 tw:text-muted-foreground">{code ? <>We sent a 6 digit code to <span className="tw:font-semibold tw:text-foreground">{EXAMPLE.email}</span>.</> : "Your AI receptionist is about 10 minutes away."}</p>
        </div>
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
              <Button className={`tw:w-full ${TAP}`}><Icon name="ios" size="sm" />Continue with Apple</Button>
            </div>
            <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or<Separator className="tw:flex-1" /></div>
            <FieldGroup>
              <Field><FieldLabel htmlFor="su-email">Work email</FieldLabel><Input id="su-email" type="email" defaultValue={EXAMPLE.email} autoComplete="email" className="tw:h-12" /><FieldDescription>We email you a 6 digit code. No password needed.</FieldDescription></Field>
            </FieldGroup>
            <Button variant="outline" className={`tw:w-full ${TAP}`}>Continue with email</Button>
            <p className="tw:text-center tw:text-sm tw:text-muted-foreground">Already have an account? <a href="#signin" className="tw:font-semibold tw:text-foreground tw:underline">Sign in</a></p>
            <p className="tw:flex tw:items-center tw:justify-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="verified_user" size="sm" />Protected by a bot check</p>
          </>
        )}
      </div>
    </SignupFrame>
  );
}

/* ---------------- 2. Consent: Terms, Privacy, how calls are handled, product emails ---------------- */

const CONSENT = [
  ["support_agent", "Your AI receptionist answers for you", "It listens to each caller, answers from what you tell it, books or takes a message, and writes you a short summary."],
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
    <SignupFrame step="consent" title="What Zella Voice does with your calls" lead="A quick look before we set things up." next={["Agree and continue", "arrow_forward"]}>
      <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {CONSENT.map(([icon, t, d]) => (
          <div key={t} className="tw:flex tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4">
            <span className="tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} size="sm" /></span>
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
      <div className="tw:grid tw:gap-5">
        <div>
          <SectionLabel>Business name</SectionLabel>
          <Input defaultValue={EXAMPLE.business} aria-label="Business name" className="tw:h-12" />
        </div>
        <div>
          <SectionLabel>Industry</SectionLabel>
          <Select value={industry} onValueChange={setIndustry} defaultOpen={open}>
            <SelectTrigger aria-label="Industry" className="tw:h-12 tw:w-full tw:text-base"><SelectValue placeholder="Choose your industry" /></SelectTrigger>
            <SelectContent position="popper" className="tw:max-h-[360px]">
              {SORTED.map((i) => (
                <SelectItem key={i.name} value={i.name} disabled={i.regulated} className="tw:min-h-[var(--zella-tap-min)]">
                  {i.name}{i.regulated ? <span className="tw:ml-2 tw:text-xs tw:text-muted-foreground">Talk to Zella Voice</span> : null}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          <p className="tw:mt-2 tw:flex tw:flex-wrap tw:items-center tw:gap-x-1 tw:text-sm tw:text-muted-foreground">
            <Icon name="info" size="sm" />{REGULATED.join(", ")} need a few extra checks, so our team sets them up with you.
            <Button variant="link" className={`tw:h-auto tw:px-0 ${TAP}`}>Talk to Zella Voice</Button>
          </p>
        </div>
        <div className="tw:grid tw:gap-5 tw:sm:grid-cols-2">
          <div>
            <SectionLabel>Address</SectionLabel>
            <Input defaultValue="100 Example Street, Austin, TX 78701" aria-label="Address" className="tw:h-12" />
            <p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">Time zone: {EXAMPLE.zone}</p>
          </div>
          <div>
            <SectionLabel>Website, optional</SectionLabel>
            <Input defaultValue={EXAMPLE.website} inputMode="url" aria-label="Website" className="tw:h-12" />
          </div>
        </div>
        <div>
          <SectionLabel>Locations</SectionLabel>
          <RadioGroup value={several} onValueChange={setSeveral} className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <Choice id="loc-one" value="one" title="One location" checked={several === "one"}>Everything runs from one place.</Choice>
            <Choice id="loc-many" value="many" title="Several locations" checked={several === "many"} badge={<PlanLabel>Included in Apex</PlanLabel>}>Each location gets its own number and hours.</Choice>
          </RadioGroup>
        </div>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 4. Your AI receptionist ---------------- */

const LANGS = [["en", "English"], ["es", "Spanish"], ["both", "English and Spanish"]];
const QUESTIONS = [["Do you charge for a quote?", "No. Quotes are free for jobs in Austin and 25 miles around."], ["Do you handle emergencies at night?", "Yes. Urgent calls go straight to the plumber on call."], ["Which payment methods do you take?", "Card, cash and bank transfer."]];
const SERVICES = ["Drain cleaning", "Water heater repair", "Leak detection", "Toilet repair", "Emergency plumbing"];

export function SuReceptionist() {
  const [voice, setVoice] = useState("Marissa");
  const [lang, setLang] = useState("en");
  return (
    <SignupFrame step="receptionist" title="Your AI receptionist" lead="How it sounds and what it knows. You can change all of it later.">
      <div className="tw:grid tw:gap-5">
        <Card className="tw:gap-3 tw:rounded-[var(--zella-radius-panel)]">
          <CardContent className="tw:grid tw:gap-3">
            <SectionLabel>Import from your website</SectionLabel>
            <div className="tw:flex tw:gap-2"><Input defaultValue={EXAMPLE.website} inputMode="url" aria-label="Website" className="tw:h-12" /><Button className="tw:h-12"><Icon name="download" size="sm" />Import</Button></div>
            <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Found 5 services and 3 common questions. Check them below.</p>
          </CardContent>
        </Card>
        <div className="tw:grid tw:gap-5 tw:sm:grid-cols-2">
          <div><SectionLabel>Name</SectionLabel><Input defaultValue="Ava" aria-label="Receptionist's name" className="tw:h-12" /></div>
          <div>
            <SectionLabel>Languages</SectionLabel>
            <NativeSelect value={lang} onChange={(e) => setLang(e.target.value)} className="tw:w-full" aria-label="Languages">
              {LANGS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
            </NativeSelect>
            <p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">Included in every plan.</p>
          </div>
        </div>
        <div>
          <SectionLabel>Voice</SectionLabel>
          <div className="tw:grid tw:gap-2 tw:sm:grid-cols-3" role="radiogroup" aria-label="Voice">
            {VOICES.map(([n, feel], k) => (
              <button key={n} type="button" role="radio" aria-checked={voice === n} onClick={() => setVoice(n)}
                className={`tw:flex tw:min-h-[var(--zella-tap-primary)] tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-panel)] tw:border tw:bg-card tw:px-3 tw:py-2 tw:text-left ${voice === n ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
                <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name={voice === n ? "graphic_eq" : "play_arrow"} size="sm" /></span>
                <span className="tw:min-w-0"><span className="tw:block tw:font-semibold">{n}</span><span className="tw:text-sm tw:text-muted-foreground">{feel}</span>{k >= 2 ? <span className="tw:mt-1 tw:block"><PlanLabel>Nova and up</PlanLabel></span> : null}</span>
              </button>
            ))}
          </div>
          <p className="tw:mt-2 tw:text-sm tw:text-muted-foreground">Tap a voice to hear it. Core includes 2 voices, Nova 6, Apex 12.</p>
        </div>
        <div>
          <SectionLabel>Greeting</SectionLabel>
          <Textarea rows={2} defaultValue="Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?" aria-label="Greeting" />
        </div>
        <div>
          <SectionLabel>Services, from your website</SectionLabel>
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            {SERVICES.map((x) => (
              <span key={x} className="tw:inline-flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-1 tw:rounded-full tw:border tw:border-border tw:bg-card tw:pl-3 tw:pr-1 tw:text-sm">{x}<Button variant="ghost" size="icon-sm" aria-label={`Remove ${x}`}><Icon name="close" size="sm" /></Button></span>
            ))}
            <Button variant="outline" className={`tw:rounded-full ${TAP}`}><Icon name="add" size="sm" />Add</Button>
          </div>
        </div>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>Common questions</CardTitle><CardDescription>What callers ask most, and what Ava should say.</CardDescription><CardAction><Button variant="ghost" className={TAP}><Icon name="add" size="sm" />Add</Button></CardAction></CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">
            {QUESTIONS.map(([q, a]) => (
              <div key={q} className="tw:flex tw:items-start tw:justify-between tw:gap-3 tw:py-3">
                <span><span className="tw:block tw:font-medium">{q}</span><span className="tw:text-sm tw:text-muted-foreground">{a}</span></span>
                <Button variant="ghost" size="icon" aria-label={`Edit ${q}`}><Icon name="edit" size="sm" /></Button>
              </div>
            ))}
          </CardContent>
        </Card>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 5. Choose a plan, with add-ons as a compact list ---------------- */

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
      <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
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
          <Card key={p.key} className={`tw:relative tw:gap-4 ${plan === p.key ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : ""}`}>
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
        <Card className="tw:gap-4 tw:border-dashed" style={{ background: "var(--zella-plan-custom-tint)" }}>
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

/* ---------------- 6. Review ---------------- */

const NOVA = PLANS[1];
const CHOSEN_ADDONS = MONTHLY_ADDONS.filter((a) => CHOSEN[a.key]);
const ADDONS_MONTHLY = CHOSEN_ADDONS.reduce((n, a) => n + a.price, 0);
const TOTAL = NOVA.monthly + NOVA.setup + ADDONS_MONTHLY;

const REVIEW = [["Your business", [["Name", EXAMPLE.business], ["Industry", EXAMPLE.industry], ["Address", "100 Example Street, Austin, TX 78701"], ["Time zone", EXAMPLE.zone], ["Website", EXAMPLE.website]]],
  ["AI receptionist", [["Name and voice", "Ava, Marissa's voice"], ["Languages", "English"], ["Services", "5, from your website"], ["Common questions", "3 answers"]]],
  ["Plan and add-ons", [["Plan", `Nova, monthly, ${money(NOVA.monthly)}/mo`], ["Add-ons", CHOSEN_ADDONS.map((a) => a.name).join(", ")]]]];

function TotalCard() {
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Total today</CardTitle><CardDescription>Then {money(NOVA.monthly + ADDONS_MONTHLY)}/mo from Jan 21, 2027.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        <div className="tw:flex tw:justify-between"><span>Nova, monthly</span><span className="tw:tabular-nums">{money(NOVA.monthly)}</span></div>
        <div className="tw:flex tw:justify-between"><span>One time setup</span><span className="tw:tabular-nums">{money(NOVA.setup)}</span></div>
        {CHOSEN_ADDONS.map((a) => <div key={a.key} className="tw:flex tw:justify-between"><span>{a.name}</span><span className="tw:tabular-nums">+{money(a.price)}/mo</span></div>)}
        <Separator className="tw:my-1" />
        <div className="tw:flex tw:justify-between tw:text-base tw:font-semibold"><span>Total today</span><span className="tw:tabular-nums">{money(TOTAL)}</span></div>
        <div className="tw:text-muted-foreground">Plus applicable sales tax.</div>
      </CardContent>
    </Card>
  );
}

export function SuReview() {
  return (
    <SignupFrame step="review" title="Review your setup" lead="Check everything before you pay. Edit any part and come back here." next={["Continue to payment", "arrow_forward"]} wide aside={<div className="tw:sticky tw:top-24"><TotalCard /></div>}>
      <div className="tw:grid tw:gap-4">
        {REVIEW.map(([t, rows]) => (
          <Card key={t} className="tw:gap-3">
            <CardHeader><CardTitle>{t}</CardTitle><CardAction><Button variant="ghost" className={TAP}><Icon name="edit" size="sm" />Edit</Button></CardAction></CardHeader>
            <CardContent><dl className="tw:grid tw:gap-2 tw:text-sm">{rows.map(([k, v]) => <div key={k} className="tw:grid tw:grid-cols-[150px_minmax(0,1fr)] tw:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}</dl></CardContent>
          </Card>
        ))}
        <div className="tw:lg:hidden"><TotalCard /></div>
        <p className="tw:text-sm tw:text-muted-foreground">After payment: verify your ID, set up your phone, choose your notifications, and make one test call. Then Zella Voice reviews your business.</p>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 7. Payment ---------------- */

// the automatic payment words the owner approved on 21 Dec 2026 (D-329)
const AUTOPAY_WORDS = "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel.";

export function SuPayment({ declined = false }) {
  const bar = (
    <div className="tw:mx-auto tw:flex tw:items-center tw:justify-between tw:gap-3 tw:lg:hidden">
      <span><span className="tw:block tw:text-xs tw:text-muted-foreground">Total today, plus tax</span><span className="tw:text-lg tw:font-semibold">{money(TOTAL)}</span></span>
      <Button className={TAP}><Icon name="lock" size="sm" />Pay</Button>
    </div>
  );
  const aside = (
    <div className="tw:sticky tw:top-24 tw:grid tw:gap-3">
      <TotalCard />
      <Button className={`tw:h-12 tw:w-full ${TAP}`}><Icon name="lock" size="sm" />Pay {money(TOTAL)}</Button>
      <p className="tw:flex tw:items-center tw:justify-center tw:gap-1 tw:text-center tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" />Paid securely with Stripe, the payment service.</p>
    </div>
  );
  return (
    <SignupFrame step="payment" title="Payment" lead="Pay for your plan and setup. Nothing goes live until Zella Voice approves your business." wide footer={bar} aside={aside}>
      <div className="tw:grid tw:gap-6">
        {declined ? (
          <Alert className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
            <Icon name="error" size="sm" />
            <AlertTitle>Your card was declined. You weren't charged.</AlertTitle>
            <AlertDescription><p>Your bank didn't approve the payment. Try again, or use another card.</p><Button className={`tw:mt-3 ${TAP}`}><Icon name="refresh" size="sm" />Try again</Button></AlertDescription>
          </Alert>
        ) : null}
        <Card>
          <CardHeader><CardTitle>Card</CardTitle><CardDescription>Stripe, the payment service, holds your card. Card details never reach Zella Voice.</CardDescription></CardHeader>
          <CardContent>
            <div className="tw:grid tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-[var(--zella-alt)] tw:p-4">
              <span className="tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider tw:text-muted-foreground">Stripe card form</span>
              <FieldGroup>
                <Field><FieldLabel htmlFor="card-no">Card number</FieldLabel><Input id="card-no" placeholder="1234 1234 1234 1234" inputMode="numeric" autoComplete="cc-number" aria-invalid={declined || undefined} /></Field>
                <div className="tw:grid tw:grid-cols-2 tw:gap-4"><Field><FieldLabel htmlFor="card-exp">Expiry</FieldLabel><Input id="card-exp" placeholder="MM / YY" autoComplete="cc-exp" /></Field><Field><FieldLabel htmlFor="card-cvc">Security code</FieldLabel><Input id="card-cvc" placeholder="123" inputMode="numeric" autoComplete="cc-csc" /></Field></div>
              </FieldGroup>
            </div>
          </CardContent>
        </Card>
        <Card>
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

/* ---------------- 8. The setup checklist after payment ---------------- */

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
    <Card className="tw:mt-6">
      <CardHeader><CardTitle>Test your AI receptionist</CardTitle><CardDescription>One call of up to 2 minutes. Call (512) 555 0100 from your own phone and talk to Ava like a customer would.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-3">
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
      </CardContent>
    </Card>
  );
}

function IdPanel() {
  return (
    <Card className="tw:mt-6">
      <CardHeader><CardTitle>Verify your identity</CardTitle><CardDescription>Zella Voice checks it by hand. It is stored privately and only used to confirm who owns the business.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
        {["Front of your ID", "Back of your ID"].map((t) => (
          <button key={t} type="button" className="tw:flex tw:min-h-[160px] tw:flex-col tw:items-center tw:justify-center tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-[var(--zella-alt)] tw:p-4 tw:text-sm">
            <Icon name="photo_camera" /><span className="tw:font-semibold">{t}</span><span className="tw:text-muted-foreground">Take a photo or upload a file</span>
          </button>
        ))}
        <p className="tw:text-sm tw:text-muted-foreground tw:sm:col-span-2">A driver's license, state ID or passport. JPG, PNG or PDF, up to 10 MB.</p>
      </CardContent>
      <CardFooter className="tw:justify-end"><Button className={TAP} disabled>Send</Button></CardFooter>
    </Card>
  );
}

export function SuChecklist({ stage = "start" }) {
  const rows = checklistRows(stage);
  const done = rows.filter((r) => r[2] === "done").length;
  const ready = stage === "ready" || stage === "call";
  return (
    <SignupFrame step="setup" title="Finish setting up Example Pipe Pros" lead="A few steps, then Zella Voice reviews your business. Your answers save as you go." back={false} next={null}>
      <Card>
        <CardHeader><CardTitle>Setup</CardTitle><CardDescription>{done} of {rows.length} done</CardDescription><CardAction>{ready ? <StatusBadge tone="success">Ready to submit</StatusBadge> : <StatusBadge tone="warning">Action needed</StatusBadge>}</CardAction></CardHeader>
        <CardContent>
          <Progress value={(done / rows.length) * 100} aria-label="Setup progress" className="tw:mb-4" />
          <ol className="tw:divide-y tw:divide-border">
            {rows.map(([t, d, s, act, icon, badge]) => (
              <li key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:gap-3 tw:py-3">
                <span className={`tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : s === "action" ? "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" : s === "now" ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}>
                  <Icon name={s === "done" ? "check" : icon} size="sm" />
                </span>
                <span className="tw:min-w-0 tw:flex-1"><span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-medium">{t}{s !== "done" ? badge : null}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
                {s === "done" ? <StatusBadge tone="success">Done</StatusBadge> : s === "now" ? <StatusBadge tone="info">In progress</StatusBadge> : <Button className={TAP} variant={s === "action" ? "default" : "outline"}>{act}</Button>}
              </li>
            ))}
          </ol>
        </CardContent>
        <CardFooter className="tw:flex-col tw:items-stretch tw:gap-2 tw:border-t tw:pt-4">
          <Button className={`tw:h-12 ${TAP}`} disabled={!ready}><Icon name="send" size="sm" />Submit for approval</Button>
          <span className="tw:text-center tw:text-sm tw:text-muted-foreground">{ready ? "Zella Voice usually reviews a business in 5 to 10 minutes." : "Opens when your ID, phone and notifications are done. The test call is recommended."}</span>
        </CardFooter>
      </Card>
      {stage === "id" ? <IdPanel /> : null}
      {stage === "call" ? <TestCall /> : null}
    </SignupFrame>
  );
}

/* ---------------- 8b. Phone: a new local number, or keep my number by forwarding ---------------- */

export function SuPhone({ pick: initial = "new" }) {
  const [pick, setPick] = useState(initial);
  return (
    <SignupFrame step="setup" title="How should callers reach your AI receptionist?" lead="You can change this later." next={["Save", "check"]}>
      <RadioGroup value={pick} onValueChange={setPick} className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        <Choice id="ph-new" value="new" icon="add_call" title="Get a new local number" checked={pick === "new"}>We hold a number in your area code for you. It is bought when Zella Voice approves your business.</Choice>
        <Choice id="ph-keep" value="keep" icon="phone_forwarded" title="Keep my number" checked={pick === "keep"} badge={<StatusBadge tone="info">Most chosen</StatusBadge>}>Your number stays with your phone company and you forward calls to Zella Voice. Moving your number to Zella Voice comes later, from your CRM.</Choice>
      </RadioGroup>
      {pick === "new" ? (
        <Card className="tw:mt-6">
          <CardHeader><CardTitle>Choose your number</CardTitle><CardDescription>Area code 512, near Austin, Texas.</CardDescription><CardAction><NativeSelect defaultValue="512" aria-label="Area code"><NativeSelectOption value="512">512</NativeSelectOption><NativeSelectOption value="737">737</NativeSelectOption></NativeSelect></CardAction></CardHeader>
          <CardContent>
            <RadioGroup defaultValue="0188" className="tw:grid tw:gap-2 tw:sm:grid-cols-3">
              {["0188", "0137", "0164", "0121", "0175", "0199"].map((n) => (
                <label key={n} htmlFor={`num-${n}`} className="tw:flex tw:min-h-[var(--zella-tap-primary)] tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:px-3 tw:font-semibold tw:tabular-nums">
                  <RadioGroupItem id={`num-${n}`} value={n} />(512) 555 {n}
                </label>
              ))}
            </RadioGroup>
            <p className="tw:mt-3 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="schedule" size="sm" />Held for you while Zella Voice reviews your business. Nothing is charged for it now.</p>
          </CardContent>
        </Card>
      ) : (
        <Card className="tw:mt-6">
          <CardHeader><CardTitle>Your business number</CardTitle><CardDescription>The number your customers call today.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-4">
            <Input defaultValue={EXAMPLE.phone} inputMode="tel" autoComplete="tel" aria-label="Your business number" className="tw:h-12 tw:text-lg" />
            <Field><FieldLabel htmlFor="carrier">Your phone company</FieldLabel><NativeSelect id="carrier" defaultValue="att" className="tw:w-full"><NativeSelectOption value="att">AT&amp;T</NativeSelectOption><NativeSelectOption value="vz">Verizon</NativeSelectOption><NativeSelectOption value="sp">Spectrum</NativeSelectOption><NativeSelectOption value="other">Another company</NativeSelectOption></NativeSelect><FieldDescription>We show the forwarding steps for your phone company once your business is approved.</FieldDescription></Field>
          </CardContent>
        </Card>
      )}
    </SignupFrame>
  );
}

/* ---------------- 8c. Notifications ---------------- */

const WHERE = [["mail", "Email", EXAMPLE.email, true, false], ["notifications", "In the Zella Voice app and CRM", "On your phone and computer", true, false], ["sms", "Text messages to you", "Coming soon", false, true]];
const WHAT = [["New calls", "A summary after each call.", true], ["New bookings", "When Ava books a visit.", true], ["Urgent calls", "Right away, when a caller has an emergency.", true], ["Messages", "When a customer texts or emails back.", false]];

export function SuNotifications() {
  return (
    <SignupFrame step="setup" title="How should we tell you about calls?" lead="You can change this any time in Settings." next={["Save", "check"]}>
      <div className="tw:grid tw:gap-4">
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>Where</CardTitle></CardHeader>
          <CardContent className="tw:grid tw:gap-2">
            {WHERE.map(([icon, t, d, on, off]) => (
              <div key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3">
                <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span>
                <span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
                <Switch defaultChecked={on} disabled={off} aria-label={t} />
              </div>
            ))}
          </CardContent>
        </Card>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>What</CardTitle></CardHeader>
          <CardContent className="tw:grid tw:gap-2">
            {WHAT.map(([t, d, on]) => (
              <label key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3"><Checkbox defaultChecked={on} /><span><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span></label>
            ))}
          </CardContent>
        </Card>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 9. Waiting, changes requested, declined ---------------- */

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

export function SuWaiting({ afterHours = false }) {
  const rows = afterHours ? TRACK.map((r) => (r[0] === "Zella Voice review" ? [r[0], "Starts at 9 AM Central", "now"] : r)) : TRACK;
  return (
    <SignupFrame step="waiting" back={false} next={null}>
      <div className="tw:mx-auto tw:grid tw:max-w-[560px] tw:gap-6">
        <div className="tw:text-center">
          <span className="tw:mx-auto tw:grid tw:size-14 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={afterHours ? "bedtime" : "hourglass_top"} /></span>
          <h1 className="tw:mt-3 tw:text-[length:var(--zella-text-page)] tw:font-semibold">We're reviewing your business</h1>
          {afterHours ? (
            <>
              <p className="tw:mt-2 tw:text-muted-foreground">We review signups from 9 AM to 6 PM Central. We'll start yours at 9 AM, and email you at {EXAMPLE.email} as soon as it's done.</p>
              <span className="tw:mt-2 tw:inline-block tw:rounded-full tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:px-2 tw:py-0.5 tw:text-xs tw:text-muted-foreground">Placeholder hours for the owner to set</span>
            </>
          ) : <p className="tw:mt-2 tw:text-muted-foreground">This usually takes 5 to 10 minutes. We'll email you at {EXAMPLE.email} as soon as it's done.</p>}
        </div>
        <Card><CardContent><Track rows={rows} /></CardContent></Card>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>While you wait</CardTitle><CardDescription>You can still change how Ava answers. Changes are saved and checked with your review.</CardDescription></CardHeader>
          <CardFooter className="tw:flex-wrap tw:gap-2"><Button variant="outline" className={TAP}><Icon name="support_agent" size="sm" />Edit your receptionist</Button><Button variant="ghost" className={TAP}><Icon name="help" size="sm" />Help</Button></CardFooter>
        </Card>
      </div>
    </SignupFrame>
  );
}

const FIX = [["AI receptionist answers", "Add what Ava says about emergencies after 6 PM."], ["Your business", "Use the business name on your registration: Example Pipe Pros LLC."]];

export function SuChanges() {
  return (
    <SignupFrame step="waiting" back={false} next={null}>
      <div className="tw:mx-auto tw:grid tw:max-w-[600px] tw:gap-6">
        <div>
          <StatusBadge tone="warning">Changes asked</StatusBadge>
          <h1 className="tw:mt-2 tw:text-[length:var(--zella-text-page)] tw:font-semibold">A few changes, then we approve</h1>
          <p className="tw:mt-2 tw:text-muted-foreground">Zella Voice reviewed your business and needs two things. Nothing is charged again.</p>
        </div>
        <Alert><Icon name="chat" size="sm" /><AlertTitle>Message from Zella Voice</AlertTitle><AlertDescription>Thanks for signing up. Please add your after hours emergency answer and the legal name of your business, then send it back.</AlertDescription></Alert>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>What to fix</CardTitle><CardDescription>0 of {FIX.length} done</CardDescription></CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">
            {FIX.map(([t, d]) => (
              <div key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:py-3">
                <span className="tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]"><Icon name="edit" size="sm" /></span>
                <span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
                <Button variant="outline" className={TAP}>Fix</Button>
              </div>
            ))}
          </CardContent>
          <CardFooter className="tw:flex-col tw:items-stretch tw:gap-2 tw:border-t tw:pt-4"><Button className={`tw:h-12 ${TAP}`} disabled><Icon name="send" size="sm" />Send back for review</Button><span className="tw:text-center tw:text-sm tw:text-muted-foreground">Opens when both are fixed.</span></CardFooter>
        </Card>
      </div>
    </SignupFrame>
  );
}

export function SuDeclined() {
  return (
    <SignupFrame step="waiting" back={false} next={null}>
      <div className="tw:mx-auto tw:grid tw:max-w-[600px] tw:gap-6">
        <div>
          <StatusBadge tone="danger">Not approved</StatusBadge>
          <h1 className="tw:mt-2 tw:text-[length:var(--zella-text-page)] tw:font-semibold">We can't approve Example Pipe Pros</h1>
        </div>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>Why</CardTitle></CardHeader>
          <CardContent className="tw:text-sm">We couldn't confirm that the photo ID matches the business owner. You're welcome to sign up again with a matching ID.</CardContent>
        </Card>
        <Card className="tw:gap-3 tw:border-[var(--zella-success-border)]">
          <CardHeader><CardTitle>Your full refund has started</CardTitle><CardDescription>Everything you paid, the {money(NOVA.setup)} setup fee included.</CardDescription><CardAction><span className="tw:text-lg tw:font-semibold tw:tabular-nums">{money(TOTAL)}</span></CardAction></CardHeader>
          <CardContent className="tw:text-sm tw:text-muted-foreground">Back to your card ending 4242. It usually shows in 5 to 10 business days.</CardContent>
        </Card>
        <Card className="tw:gap-3">
          <CardHeader><CardTitle>Your information</CardTitle></CardHeader>
          <CardContent className="tw:grid tw:gap-2 tw:text-sm">
            <p>No phone number was bought and your receptionist was never turned on.</p>
            <p>Your ID photo and signup details are deleted after 30 days. You can ask us to delete them sooner.</p>
          </CardContent>
          <CardFooter className="tw:flex-wrap tw:gap-2"><Button variant="outline" className={TAP}><Icon name="mail" size="sm" />Contact Zella Voice</Button><Button variant="ghost" className={TAP}>Delete my information now</Button></CardFooter>
        </Card>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 10. Welcome after approval ---------------- */

const FINISH = [
  ["sms", "Messaging", "Callbacks on and a text summary to you after each call.", "Review"],
  ["hub", "Integrations", "Connect Google Calendar to book jobs straight into it.", "Connect"],
  ["quiz", "Common questions and service area", "5 suggested answers for plumbing, and Austin plus 25 miles.", "Review"],
  ["group_add", "Invite your team", "Nova includes 5 team members.", "Invite"],
];

function FinishCards() {
  return (
    <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
      {FINISH.map(([icon, t, d, act]) => (
        <div key={t} className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4">
          <span className="tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} size="sm" /></span>
          <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-semibold">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
          <Button variant="outline" className={TAP}>{act}</Button>
        </div>
      ))}
    </div>
  );
}

export function SuWelcome() {
  return (
    <SignupFrame step="welcome" back={false} next={null} wide>
      <div className="tw:mx-auto tw:grid tw:max-w-[760px] tw:gap-6">
        <div className="tw:text-center">
          <span className="tw:mx-auto tw:grid tw:size-14 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"><Icon name="celebration" /></span>
          <h1 className="tw:mt-3 tw:text-[length:var(--zella-text-page)] tw:font-semibold">You're live</h1>
          <p className="tw:mt-1 tw:text-muted-foreground">Example Pipe Pros is approved. Ava is answering your calls now.</p>
        </div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:bg-primary tw:p-5 tw:text-primary-foreground">
          <span><span className="tw:block tw:text-sm tw:opacity-80">Your Zella Voice number</span><span className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold tw:tabular-nums">(512) 555 0188</span></span>
          <span className="tw:flex tw:items-center tw:gap-2 tw:text-sm"><span className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-live)]" />Ava is answering</span>
        </div>
        <Button className={`tw:h-12 tw:w-full ${TAP}`}>Open my CRM<Icon name="arrow_forward" size="sm" /></Button>
        <div><div className="tw:mb-2 tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">Finish setting up</span><span className="tw:text-sm tw:text-muted-foreground">0 of 4 done</span></div><FinishCards /></div>
      </div>
    </SignupFrame>
  );
}

/* ---------------- The notes page for the owner (the only place notes appear) ---------------- */

const NOTES = [
  "Order and rules follow the Zella Voice architecture §10.21 (D-324, D-320, D-321, D-79, D-323, D-332).",
  "Sign-in is Google, Apple, or an emailed 6 digit code. No password. The code request has a bot check.",
  "The industry is a simple dropdown, A to Z (owner, 21 Dec 2026). The six regulated industries are listed with \"Talk to Zella Voice\" and can't be chosen (BIZ-8). A likely duplicate isn't blocked; it is flagged for the reviewer.",
  "Plans, prices, setup fees, add-ons, industries and voices are production's price list v11, read only. Everything about Example Pipe Pros is made up.",
  "Add-ons use the same compact list with switches you approved on Renew plan. Packs aren't sold at signup.",
  "Payment: no trial, automatic payment on, with the words you approved on 21 Dec 2026.",
  "The number is held at signup and bought only when a Zella Voice owner approves (D-320). Keep my number is forwarding; moving the number comes later.",
  "The test call is recommended, not required. Submit opens when ID, phone and notifications are done.",
  "Waiting says 5 to 10 minutes. The after hours wording and the review hours (9 AM to 6 PM Central) are placeholders for you to set.",
  "Declined: the refund wording and \"deleted after 30 days\" are drafts for you and counsel to confirm.",
];

export function SuNotes() {
  return (
    <SignupFrame step="notes" title="Notes for the owner" lead="Not part of the product. What each signup screen follows, and what is still yours to decide." back={false} next={null}>
      <Card><CardContent><ul className="tw:grid tw:gap-3 tw:text-sm">{NOTES.map((n) => <li key={n} className="tw:flex tw:gap-2"><Icon name="sticky_note_2" size="sm" className="tw:text-[var(--zella-info)]" />{n}</li>)}</ul></CardContent></Card>
    </SignupFrame>
  );
}
