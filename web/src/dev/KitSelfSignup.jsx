// Development only: the self sign-up mock-ups for the owner's approval (/dev/mockups/sua-*), in the order the owner
// approved on 20 Dec 2026 (D-324, updating D-323), the same on the app and the website (D-319). Phone first (390 wide,
// the app); steps 1, 3, 5 and 7 also at desktop width:
//   0 Welcome (see how it works: the demo workspace and its guided tour)
//   1 account (Apple, Google, or email with a one time code; no password on the first screen)
//   2 "What Zella Voice does with your calls" (one calm consent screen; replaces the tick box)
//   3 your business (location and time zone from the device)   4 the AI receptionist, quick (name, voice, hours, services)
//   5 plan   6 review   7 payment with add ons
//   8 the setup checklist: verify ID (D-321), the phone (the four options, one question per screen, a big keypad, the
//     transfer tracker; D-322), one 2 minute test call, the Zella Voice review (D-320)
//   then the welcome after approval, and the app's home with "Finish setting up" cards (messaging, integrations, common
//   questions and service area), each with sensible defaults.
// Built from the owner's shadcn UI Kit (auth, onboarding, pricing and checkout patterns), following the sign-up
// patterns the owner named. The app screens follow UXKIN references (decision 325), with the owner's Stitch file as
// their own reference; the desktop versions stay on the owner's shadcn UI Kit:
//   account     1Password sign up  https://uxkin.com/apps/a_wwwgkMLlSx-E?platform=ios&screen=s_tYRYIfC7au1Q
//               Around sign up     https://uxkin.com/apps/a_kqcFHUuQDYCW?platform=ios&screen=s_5j_IKEoFruJ4
//               DailyArt signing up https://uxkin.com/apps/a_1iREufVGR7zX?platform=ios&journey=j_aX8QfHQHtRXB
//   consent     Kin welcome         https://uxkin.com/apps/a_zHmg6Gz6TKTD?platform=ios&screen=s_EyIw0jJUHUyb
//   voice       Gemini voice picker https://uxkin.com/apps/a_M1F-KUaZfWNG?platform=ios&journey=j_XWmP5a3eDKOV
//   plan        1Password plans     https://uxkin.com/apps/a_wwwgkMLlSx-E?platform=ios&journey=j_9BG8B03MymqE
//   payment     Revolut add a card  https://uxkin.com/apps/a_lPGm_qNq1W5o?platform=ios&journey=j_AQUkeZpa5t_g
//   checklist   Andante account setup https://uxkin.com/apps/a_0aiWivNZX2Rj?platform=ios&screen=s_9C2nM5SK-65i
//   phone       Mozi verify a phone number https://uxkin.com/apps/a_K7-gFEJejDOV?platform=ios&journey=j_XKRRKbbMMwys
// Plans, add-ons,
// industries and voices are production's (read only); the example business and the demo are made up and live only in
// the web app and the app (BIZ-9). Nothing is saved.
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
import { Separator } from "@/components/ui/separator";
import { Switch } from "@/components/ui/switch";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { ADDONS, EXAMPLE, INDUSTRIES, PLANS, VOICES, money } from "./signup/signupData.js";
import { OwnerNote, PlanLabel, SectionLabel, SignupFrame, TAP } from "./signup/SignupParts.jsx";
import { Textarea } from "@/components/ui/textarea";

const EMPTY = "\u2013";   // an empty value (decision 317)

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
      <OwnerNote>The demo uses made up sample data inside the web app and the app only; no demo data ever goes into production (BIZ-9). The tour has four stops: Today, a call and what the AI did, the calendar, and urgent calls. Its last stop ends with Get started, which opens step 1.</OwnerNote>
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
              <Button className={`tw:w-full ${TAP}`}><Icon name="ios" size="sm" />Continue with Apple</Button>
              <Button variant="outline" className={`tw:w-full ${TAP}`}><Icon name="mail" size="sm" />Continue with Google</Button>
            </div>
            <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or<Separator className="tw:flex-1" /></div>
            <FieldGroup>
              <Field><FieldLabel htmlFor="su-email">Work email</FieldLabel><Input id="su-email" type="email" defaultValue={EXAMPLE.email} autoComplete="email" className="tw:h-12" /><FieldDescription>We email you a 6 digit code. No password needed.</FieldDescription></Field>
            </FieldGroup>
            <Button variant="outline" className={`tw:w-full ${TAP}`}>Continue with email</Button>
            <p className="tw:text-center tw:text-sm tw:text-muted-foreground">Already have an account? <a href="#signin" className="tw:font-semibold tw:text-foreground tw:underline">Sign in</a></p>
          </>
        )}
      </div>
    </SignupFrame>
  );
}

/* ---------------- 2. What Zella Voice does with your calls (Gemini pattern) ---------------- */

const CONSENT = [
  ["support_agent", "Your AI receptionist answers for you", "It listens to each caller, answers from what you tell it, books or takes a message, and writes you a short summary."],
  ["mic", "What is recorded and kept", "Recordings and transcripts only if your plan includes them: kept 30 days on Nova and 90 days on Apex, then deleted. Call summaries stay while your account is open."],
  ["campaign", "Callers hear a notice", "Before anything is recorded, every caller hears a short notice that the call may be recorded."],
  ["lock", "Your data stays yours", "We never sell it or use it to advertise. You can download it or delete your account at any time."],
];

export function SuConsent() {
  return (
    <SignupFrame step="consent" back={false} next={null}>
      <div className="tw:mx-auto tw:grid tw:max-w-[520px] tw:gap-5">
        <div>
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">What Zella Voice does with your calls</h1>
          <p className="tw:mt-2 tw:text-muted-foreground">A quick look before we set things up.</p>
        </div>
        {CONSENT.map(([icon, t, d]) => (
          <div key={t} className="tw:flex tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4">
            <span className="tw:grid tw:size-10 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} size="sm" /></span>
            <span><span className="tw:block tw:font-semibold">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
          </div>
        ))}
        <p className="tw:text-sm tw:text-muted-foreground">By continuing you agree to the Zella Voice <a href="#terms" className="tw:font-semibold tw:text-foreground tw:underline">Terms of Service</a> and <a href="#privacy" className="tw:font-semibold tw:text-foreground tw:underline">Privacy Policy</a>.</p>
        <div className="tw:grid tw:gap-2"><Button className={`tw:w-full ${TAP}`}>Agree and continue</Button><Button variant="ghost" className={`tw:w-full ${TAP}`}>Not now</Button></div>
      </div>
      <OwnerNote>Replaces the tick box on the account screen (decision 324). "Not now" saves the account and signs out; nothing is set up until they agree. Blocker: Terms (0.1) and Privacy (0.2) are drafts on production, and the recording notice wording is empty and not legally reviewed, so this screen can't go live until both are published.</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 3. Your business ---------------- */

// the most common industries as tiles (production's names); the rest, and the six not yet open, in "More industries"
const TILES = [["Plumbing", "plumbing"], ["HVAC", "mode_fan"], ["Electrical", "electrical_services"], ["Home Services", "home_repair_service"],
  ["Beauty & Salon", "content_cut"], ["Spa & Wellness", "spa"], ["Automotive", "directions_car"], ["Cleaning Services", "cleaning_services"]];
const GREETING = { Plumbing: "Thanks for calling Example Pipe Pros. Is this a plumbing emergency, or can I help you book a visit?" };

export function SuBusiness() {
  const [several, setSeveral] = useState("one");
  const [industry, setIndustry] = useState("Plumbing");
  return (
    <SignupFrame step="business" title="Tell us about your business" lead="We use this to personalize your Zella Voice workspace.">
      <div className="tw:grid tw:gap-5">
        <Card className="tw:gap-3 tw:rounded-[var(--zella-radius-panel)]">
          <CardContent className="tw:grid tw:gap-3">
            <SectionLabel>Import from your website</SectionLabel>
            <p className="tw:text-sm tw:text-muted-foreground">We fill in your name, services and hours from your site. Optional.</p>
            <div className="tw:flex tw:gap-2"><Input defaultValue={EXAMPLE.website} inputMode="url" aria-label="Website" className="tw:h-12" /><Button className="tw:h-12"><Icon name="download" size="sm" />Fetch</Button></div>
            <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Found your name, 5 services and your hours.</p>
          </CardContent>
        </Card>
        <div>
          <SectionLabel>Business name</SectionLabel>
          <Input defaultValue={EXAMPLE.business} aria-label="Business name" className="tw:h-12" />
        </div>
        <div>
          <SectionLabel>Industry</SectionLabel>
          <div className="tw:grid tw:grid-cols-2 tw:gap-3 tw:lg:grid-cols-4" role="radiogroup" aria-label="Industry">
            {TILES.map(([name, icon]) => (
              <button key={name} type="button" role="radio" aria-checked={industry === name} onClick={() => setIndustry(name)}
                className={`tw:flex tw:min-h-[88px] tw:flex-col tw:items-start tw:justify-between tw:gap-2 tw:rounded-[var(--zella-radius-panel)] tw:border tw:bg-card tw:p-3 tw:text-left ${industry === name ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
                <Icon name={icon} /><span className="tw:text-sm tw:font-semibold">{name}</span>
              </button>
            ))}
          </div>
          <NativeSelect defaultValue="" className="tw:mt-3 tw:w-full" aria-label="More industries">
            <NativeSelectOption value="">More industries</NativeSelectOption>
            {INDUSTRIES.filter((i) => !TILES.some(([t]) => t === i.name)).map((i) => <NativeSelectOption key={i.name} value={i.name} disabled={i.regulated}>{i.regulated ? `${i.name} (opening after legal review)` : i.name}</NativeSelectOption>)}
          </NativeSelect>
          <div className="tw:mt-3 tw:rounded-[var(--zella-radius-panel)] tw:bg-[var(--zella-primary-soft)] tw:p-4">
            <div className="tw:mb-1 tw:flex tw:items-center tw:gap-2 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider"><Icon name="graphic_eq" size="sm" />Live greeting preview</div>
            <p className="tw:text-sm">"{GREETING[industry] ?? `Thanks for calling Example Pipe Pros. How can I help with your ${industry.toLowerCase()} needs today?`}"</p>
          </div>
        </div>
        <div>
          <SectionLabel>Location and time zone</SectionLabel>
          <div className="tw:flex tw:min-h-[var(--zella-tap-primary)] tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-[var(--zella-alt)] tw:px-3">
            <span className="tw:flex tw:items-center tw:gap-2"><Icon name="near_me" size="sm" />{EXAMPLE.city}, {EXAMPLE.zone}</span>
            <Button variant="link" className={`tw:px-0 ${TAP}`}>Change</Button>
          </div>
          <p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">Filled in from your device.</p>
        </div>
        <div>
          <SectionLabel>Locations</SectionLabel>
          <RadioGroup value={several} onValueChange={setSeveral} className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            <Choice id="loc-one" value="one" title="One location" checked={several === "one"}>Everything runs from one place.</Choice>
            <Choice id="loc-many" value="many" title="Several locations" checked={several === "many"} badge={<PlanLabel>Included in Apex</PlanLabel>}>Each location gets its own number and hours.</Choice>
          </RadioGroup>
        </div>
      </div>
      <OwnerNote>Ideas from your Stitch reference: industry tiles with a live greeting preview, and Import from your website with Fetch. The six regulated industries (Healthcare, Dental, Legal, Financial Services, Insurance, Childcare) are listed under More industries but can't be chosen until their legal review (BIZ-8). The business phone number is asked later, in phone setup on the checklist (decision 324).</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 4. Your AI receptionist, quick ---------------- */

const TONES = [["Professional", "workspace_premium", "Polite, clear and formal."], ["Friendly", "sentiment_satisfied", "Warm, natural and helpful."],
  ["Warm", "favorite", "Caring, patient and reassuring."], ["Casual", "chat", "Relaxed and direct."], ["Premium", "diamond", "Poised and polished."]];

export function SuReceptionist() {
  const [voice, setVoice] = useState("Marissa");
  const [tone, setTone] = useState("Friendly");
  return (
    <SignupFrame step="receptionist" title="Your AI receptionist" lead="The basics now. Common questions and your service area come after you're live.">
      <div className="tw:grid tw:gap-5">
        <div>
          <SectionLabel>Name</SectionLabel>
          <Input defaultValue="Ava" aria-label="Receptionist's name" className="tw:h-12" />
        </div>
        <div>
          <SectionLabel>Tone</SectionLabel>
          <RadioGroup value={tone} onValueChange={setTone} className="tw:grid tw:gap-2">
            {TONES.map(([t, icon, d]) => (
              <label key={t} htmlFor={`tone-${t}`} className={`tw:flex tw:min-h-[var(--zella-tap-primary)] tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-panel)] tw:border tw:bg-card tw:px-3 tw:py-2 ${tone === t ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
                <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span>
                <span className="tw:flex-1"><span className="tw:flex tw:items-center tw:gap-2 tw:font-semibold">{t}{t === "Friendly" ? <StatusBadge tone="info">Suggested for plumbing</StatusBadge> : null}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
                <RadioGroupItem id={`tone-${t}`} value={t} />
              </label>
            ))}
          </RadioGroup>
        </div>
        <div>
          <SectionLabel>Voice</SectionLabel>
          {/* one voice at a time with arrows and dots, as Google Gemini's voice picker */}
          <div className="tw:rounded-[var(--zella-radius-panel)] tw:bg-primary tw:px-4 tw:pb-4 tw:pt-6 tw:text-center tw:text-primary-foreground">
            {(() => { const i = VOICES.findIndex(([n]) => n === voice); const [name, feel] = VOICES[i]; const go = (d) => setVoice(VOICES[(i + d + VOICES.length) % VOICES.length][0]); return (
              <>
                <div className="tw:text-[length:var(--zella-text-kpi)] tw:font-semibold">{name}</div>
                <div className="tw:text-sm tw:opacity-80">{feel}{i >= 2 ? ", Nova and up" : ""}</div>
                <div className="tw:mt-4 tw:flex tw:items-center tw:justify-between">
                  <Button variant="ghost" size="icon" aria-label="Previous voice" onClick={() => go(-1)} className="tw:text-primary-foreground"><Icon name="chevron_left" /></Button>
                  <span className="tw:flex tw:gap-1.5" aria-hidden="true">{VOICES.map(([n]) => <span key={n} className={`tw:h-1.5 tw:rounded-full ${n === voice ? "tw:w-5 tw:bg-[var(--zella-live)]" : "tw:w-1.5 tw:bg-[var(--zella-on-primary)] tw:opacity-40"}`} />)}</span>
                  <Button variant="ghost" size="icon" aria-label="Next voice" onClick={() => go(1)} className="tw:text-primary-foreground"><Icon name="chevron_right" /></Button>
                </div>
              </>
            ); })()}
          </div>
          <div className="tw:mt-3 tw:rounded-[var(--zella-radius-panel)] tw:bg-[var(--zella-primary-soft)] tw:p-4">
            <div className="tw:mb-2 tw:flex tw:items-center tw:justify-between tw:gap-2"><span className="tw:flex tw:items-center tw:gap-2 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider"><span className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-live)]" />Live sample</span><StatusBadge tone="neutral">{voice}, {tone}</StatusBadge></div>
            <p className="tw:text-sm">"Thanks for calling Example Pipe Pros, this is Ava. How can I help today?"</p>
            <div className="tw:mt-3 tw:flex tw:items-center tw:gap-3">
              <Button size="icon" aria-label="Play the sample" className="tw:rounded-full"><Icon name="play_arrow" size="sm" /></Button>
              <Progress value={30} aria-label="Sample played" className="tw:flex-1" /><span className="tw:text-xs tw:text-muted-foreground">0:04</span>
            </div>
          </div>
          <p className="tw:mt-2 tw:text-sm tw:text-muted-foreground">Core includes 2 voices, Nova 6, Apex 12.</p>
        </div>
        <div>
          <SectionLabel>Custom instructions, optional</SectionLabel>
          <Textarea rows={3} placeholder="For example: always offer the earliest visit, and never quote a price." aria-label="Custom instructions" />
          <p className="tw:mt-1 tw:text-right tw:text-xs tw:text-muted-foreground">0 of 500 characters</p>
        </div>
        <Card className="tw:gap-3 tw:rounded-[var(--zella-radius-panel)]">
          <CardHeader><SectionLabel>Hours, suggested for plumbing</SectionLabel><CardAction><Button variant="ghost" className={TAP}><Icon name="edit" size="sm" />Edit</Button></CardAction></CardHeader>
          <CardContent className="tw:grid tw:gap-1 tw:text-sm">
            {[["Monday to Friday", "8:00 AM to 6:00 PM"], ["Saturday", "9:00 AM to 1:00 PM"], ["Sunday", "Closed"], ["Urgent calls after hours", "To the person on call"]].map(([d, h]) => <div key={d} className="tw:flex tw:justify-between tw:gap-3"><span className="tw:text-muted-foreground">{d}</span><span>{h}</span></div>)}
          </CardContent>
        </Card>
        <div>
          <SectionLabel>Services, from your website</SectionLabel>
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            {["Drain cleaning", "Water heater repair", "Leak detection", "Toilet repair", "Emergency plumbing"].map((x) => (
              <span key={x} className="tw:inline-flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-1 tw:rounded-full tw:border tw:border-border tw:bg-card tw:pl-3 tw:pr-1 tw:text-sm">{x}<Button variant="ghost" size="icon-sm" aria-label={`Remove ${x}`}><Icon name="close" size="sm" /></Button></span>
            ))}
            <Button variant="outline" className={`tw:rounded-full ${TAP}`}><Icon name="add" size="sm" />Add</Button>
          </div>
        </div>
      </div>
      <OwnerNote>Ideas from your Stitch reference: the five tones with a live sample and optional custom instructions. Voices past a plan's count say "Nova and up" (decision 323).</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 8b. Phone setup, on the checklist (one question per screen) ---------------- */

const PHONE = [
  ["new", "add_call", "Get a new number", "A local number in your area code. Calls to it go straight to your AI receptionist."],
  ["forward", "phone_forwarded", "Keep my number and forward calls", "Your number stays with your phone company. You turn on forwarding there; we show you how."],
  ["transfer", "swap_horiz", "Transfer my number to Zella Voice", "Your number moves to Zella Voice for good. We file it for you; about 1 to 3 weeks."],
  ["help", "help", "I'm not sure, help me choose", "Two quick questions and we'll suggest one."],
];

export function SuPhone() {
  const [pick, setPick] = useState("forward");
  return (
    <SignupFrame step="setup" back next={["Continue", "arrow_forward"]}>
      <div className="tw:mx-auto tw:grid tw:max-w-[520px] tw:gap-5">
        <div><SectionLabel>Phone setup, 1 of 2</SectionLabel><h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">How should callers reach your AI receptionist?</h1></div>
        <Card className="tw:gap-4 tw:rounded-[var(--zella-radius-panel)]">
          <CardHeader className="tw:flex tw:items-center tw:gap-3">
            <span className="tw:grid tw:size-8 tw:place-items-center tw:rounded-full tw:bg-primary tw:text-sm tw:font-semibold tw:text-primary-foreground">1</span>
            <span><CardTitle>Choose your phone setup</CardTitle><CardDescription>You can change it later.</CardDescription></span>
          </CardHeader>
          <CardContent>
            <RadioGroup value={pick} onValueChange={setPick} className="tw:grid tw:gap-3">
              {PHONE.map(([v, icon, t, d]) => <Choice key={v} id={`ph-${v}`} value={v} icon={icon} title={t} checked={pick === v} badge={v === "forward" ? <StatusBadge tone="info">Most chosen</StatusBadge> : null}>{d}</Choice>)}
            </RadioGroup>
          </CardContent>
        </Card>
        <Card className="tw:gap-3 tw:rounded-[var(--zella-radius-panel)]">
          <CardHeader className="tw:flex tw:items-center tw:gap-3">
            <span className="tw:grid tw:size-8 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)] tw:text-sm tw:font-semibold">?</span>
            <CardTitle>Forwarding or transferring?</CardTitle>
          </CardHeader>
          <CardContent className="tw:grid tw:gap-3 tw:text-sm tw:text-muted-foreground">
            <p><span className="tw:font-semibold tw:text-foreground">Forwarding:</span> your number stays with your phone company and calls are passed on. Quick, easy to undo, and you keep paying them.</p>
            <p><span className="tw:font-semibold tw:text-foreground">Transferring:</span> your number leaves your phone company and Zella Voice looks after it, through Telnyx, the phone carrier. Takes 1 to 3 weeks; your old line and its bill end.</p>
          </CardContent>
        </Card>
      </div>
      <OwnerNote>Card layout from your Stitch telephony screen, with our four options, inside the checklist after payment (decision 324). Transfer is offered at launch and done by hand (decision 322); nothing is bought, forwarded or transferred until a Zella Voice owner approves (decision 320).</OwnerNote>
    </SignupFrame>
  );
}

// the Mozi style number entry: a large number and a big keypad
export function SuPhoneNumber() {
  const keys = [["1", ""], ["2", "ABC"], ["3", "DEF"], ["4", "GHI"], ["5", "JKL"], ["6", "MNO"], ["7", "PQRS"], ["8", "TUV"], ["9", "WXYZ"], ["", ""], ["0", "+"], ["back", ""]];
  return (
    <SignupFrame step="setup" back next={["Continue", "arrow_forward"]}>
      <div className="tw:mx-auto tw:grid tw:max-w-[420px] tw:gap-6">
        <div><SectionLabel>Phone setup, 2 of 2</SectionLabel><h1 className="tw:mt-1 tw:text-[length:var(--zella-text-page)] tw:font-semibold">What's your business number?</h1><p className="tw:mt-1 tw:text-muted-foreground">The number your customers call today.</p></div>
        <div className="tw:text-center tw:text-[length:var(--zella-text-kpi)] tw:font-semibold tw:tracking-wide" aria-live="polite">(512) 555 01<span className="tw:animate-pulse tw:text-[var(--zella-live)]">|</span></div>
        <div className="tw:-mx-4 tw:grid tw:grid-cols-3 tw:gap-2 tw:bg-[var(--zella-subtle)] tw:p-2 tw:sm:mx-0 tw:sm:rounded-[var(--zella-radius-panel)]">
          {keys.map(([k, l], i) => k === "" ? <span key={i} /> : (
            <button key={i} type="button" aria-label={k === "back" ? "Delete" : k} className={`tw:grid tw:h-14 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:text-2xl tw:font-semibold ${k === "back" ? "" : "tw:bg-card tw:shadow-[var(--zella-shadow-sm)]"} tw:active:bg-[var(--zella-border)]`}>
              {k === "back" ? <Icon name="backspace" /> : <span className="tw:flex tw:flex-col tw:items-center tw:leading-none">{k}{l ? <span className="tw:mt-1 tw:text-[10px] tw:font-medium tw:tracking-widest tw:text-muted-foreground">{l}</span> : null}</span>}
            </button>
          ))}
        </div>
        <p className="tw:text-center tw:text-sm tw:text-muted-foreground">We'll show the forwarding steps for your phone company after approval.</p>
      </div>
    </SignupFrame>
  );
}

const PHONE_STATES = [["Submitted", "Dec 20, 2:14 PM", "done"], ["Under review", "Our team is checking it with your phone company", "now"], ["Action needed", EMPTY, "next"], ["Completed", EMPTY, "next"]];

export function SuPhoneStatus() {
  return (
    <SignupFrame step="setup" back={false} next={["Back to setup", null]}>
      <div className="tw:mx-auto tw:grid tw:max-w-[520px] tw:gap-5">
        <div><h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">Your number transfer</h1><p className="tw:mt-1 tw:text-muted-foreground">We'll email you at each step. Setup carries on meanwhile.</p></div>
        <Card>
          <CardHeader><CardTitle>(512) 555 0142</CardTitle><CardDescription>Moving to Zella Voice. Calls keep working the whole time.</CardDescription><CardAction><StatusBadge tone="info">Under review</StatusBadge></CardAction></CardHeader>
          <CardContent>
            <ol className="tw:grid tw:gap-0">
              {PHONE_STATES.map(([t, d, s], i) => (
                <li key={t} className="tw:flex tw:gap-3">
                  <span className="tw:flex tw:flex-col tw:items-center">
                    <span className={`tw:grid tw:size-7 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success)] tw:text-[var(--zella-on-success)]" : s === "now" ? "tw:bg-[var(--zella-live)] tw:text-[var(--zella-on-primary)]" : "tw:border tw:border-border tw:text-muted-foreground"}`}>{s === "done" ? <Icon name="check" size="sm" /> : i + 1}</span>
                    {i < PHONE_STATES.length - 1 ? <span aria-hidden="true" className="tw:my-1 tw:w-px tw:flex-1 tw:bg-border" /> : null}
                  </span>
                  <span className="tw:pb-5"><span className={`tw:block ${s === "now" ? "tw:font-semibold" : ""}`}>{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
                </li>
              ))}
            </ol>
            <Alert className="tw:mt-2"><Icon name="info" size="sm" /><AlertTitle>If we need something from you</AlertTitle><AlertDescription>The status changes to Action needed and we tell you what is missing, for example the account number on your phone bill.</AlertDescription></Alert>
          </CardContent>
        </Card>
      </div>
    </SignupFrame>
  );
}

/* ---------------- 5. Choose a plan ---------------- */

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

export function SuPlan() {
  const [yearly, setYearly] = useState(false);
  const [plan, setPlan] = useState("nova");
  return (
    <SignupFrame step="plan" title="Choose your plan" lead="Every plan includes your AI receptionist and your CRM. Prices are plus applicable sales tax." wide>
      <div className="tw:mb-6"><Interval yearly={yearly} setYearly={setYearly} /></div>
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-2 tw:xl:grid-cols-4">
        {PLANS.map((p) => (
          <Card key={p.key} className={`tw:relative tw:gap-4 ${plan === p.key ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : ""}`}>
            <CardHeader>
              <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><span className="tw:w-fit tw:rounded-full tw:px-2 tw:py-0.5 tw:text-xs tw:font-semibold" style={tint(p.tint)}>{p.name}</span>{p.popular ? <StatusBadge tone="info">Most chosen</StatusBadge> : null}</span>
              <CardTitle className="tw:mt-2 tw:text-[length:var(--zella-text-kpi)]">{money(yearly ? p.yearly : p.monthly)}<span className="tw:text-base tw:font-normal tw:text-muted-foreground"> a {yearly ? "year" : "month"}</span></CardTitle>
              <CardDescription>{yearly ? `${money(p.monthly * 12 - p.yearly)} less than paying monthly. ` : ""}One time setup {money(p.setup)}. {p.pitch}</CardDescription>
            </CardHeader>
            <CardContent className="tw:grid tw:gap-4">
              <div><div className="tw:mb-2 tw:text-sm tw:font-semibold">Includes</div><ul className="tw:grid tw:gap-1.5 tw:text-sm">{p.includes.map((x) => <li key={x} className="tw:flex tw:gap-2"><Icon name="check" size="sm" className="tw:text-[var(--zella-success)]" />{x}</li>)}</ul></div>
              {p.lacks.length ? <div><div className="tw:mb-2 tw:text-sm tw:font-semibold">Not included</div><ul className="tw:grid tw:gap-1.5 tw:text-sm tw:text-muted-foreground">{p.lacks.map((x) => <li key={x} className="tw:flex tw:gap-2"><Icon name="remove" size="sm" />{x}</li>)}</ul></div> : null}
            </CardContent>
            <CardFooter className="tw:mt-auto"><Button className={`tw:w-full ${TAP}`} variant={plan === p.key ? "default" : "outline"} onClick={() => setPlan(p.key)}>{plan === p.key ? "Selected" : `Choose ${p.name}`}</Button></CardFooter>
          </Card>
        ))}
        <Card className="tw:gap-4" style={{ background: "var(--zella-plan-custom-tint)" }}>
          <CardHeader>
            <span className="tw:w-fit tw:rounded-full tw:border tw:border-[var(--zella-plan-custom-deep)] tw:bg-card tw:px-2 tw:py-0.5 tw:text-xs tw:font-semibold tw:text-[var(--zella-plan-custom-ink)]">Enterprise</span>
            <CardTitle className="tw:mt-2 tw:text-[length:var(--zella-text-xl)]">For enterprise needs, contact Zella Voice</CardTitle>
            <CardDescription>Many locations, high call volumes or your own integrations. We build a plan with you.</CardDescription>
          </CardHeader>
          <CardFooter className="tw:mt-auto"><Button variant="outline" className={`tw:w-full ${TAP}`}><Icon name="support_agent" size="sm" />Contact Zella Voice</Button></CardFooter>
        </Card>
      </div>
      <p className="tw:mt-6 tw:text-sm tw:text-muted-foreground">No free trial. You pay after reviewing your setup, and nothing goes live until our team has checked it.</p>
      <OwnerNote>
        <p>Prices, setup fees and allowances are production's price list v11. Yearly is production's yearly price (two months free).</p>
        <p>The relayed notes said "Custom from $2,499". Your newer answer (20 Dec) removed it: Custom shows no price and no starting amount, only "For enterprise needs, contact Zella Voice" (decision 318, drafted with the renewal checkout).</p>
      </OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 6. Review (no call before payment) ---------------- */

const REVIEW = [["Your business", [["Name", EXAMPLE.business], ["Industry", EXAMPLE.industry], ["Location", `${EXAMPLE.city}, ${EXAMPLE.zone}`], ["Website", EXAMPLE.website]]],
  ["AI receptionist", [["Name and voice", "Ava, Marissa's voice"], ["Hours", "Mon to Fri 8 AM to 6 PM, Sat 9 AM to 1 PM"], ["Services", "5, from your website"], ["Urgent calls", "To the person on call"]]],
  ["Plan", [["Plan", "Nova, monthly"], ["Price", "$499 a month plus $349 one time setup"]]],
  ["After payment", [["Phone", "Set up on the checklist"], ["Test call", "One call, up to 2 minutes"], ["Messaging and integrations", "Finish once you're live"]]]];

export function SuReview() {
  return (
    <SignupFrame step="review" title="Review your setup" lead="Check everything before you pay. You can test your receptionist with a call right after payment." next={["Continue to payment", "arrow_forward"]}>
      <div className="tw:grid tw:gap-4">
        {REVIEW.map(([t, rows]) => (
          <Card key={t} className="tw:gap-3">
            <CardHeader><CardTitle>{t}</CardTitle>{t === "After payment" ? null : <CardAction><Button variant="ghost" className={TAP}><Icon name="edit" size="sm" />Edit</Button></CardAction>}</CardHeader>
            <CardContent><dl className="tw:grid tw:gap-2 tw:text-sm">{rows.map(([k, v]) => <div key={k} className="tw:grid tw:grid-cols-[150px_minmax(0,1fr)] tw:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}</dl></CardContent>
          </Card>
        ))}
      </div>
      <OwnerNote>No call costs money before payment (decisions 323 and 324): phone setup and the test call are on the checklist after payment.</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 7. Payment, with add-ons ---------------- */

export function SuPayment() {
  const [yearly, setYearly] = useState(false);
  const [on, setOn] = useState({ texting: true, recordings: true });
  const plan = PLANS[1];
  const planPrice = yearly ? plan.yearly : plan.monthly;
  const addons = ADDONS.filter((a) => on[a.key]);
  const addonTotal = addons.reduce((s, a) => s + (a.per === "month" && yearly ? a.price * 12 : a.price), 0);
  const total = planPrice + plan.setup + addonTotal;
  const summary = (
    <Card className="tw:gap-4 tw:lg:sticky tw:lg:top-24">
      <CardHeader><CardTitle>Summary</CardTitle><CardDescription>Paid today. Renews {yearly ? "Dec 20, 2027" : "Jan 20, 2027"}.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        <div className="tw:flex tw:justify-between"><span>Nova, {yearly ? "yearly" : "monthly"}</span><span>{money(planPrice)}</span></div>
        <div className="tw:flex tw:justify-between"><span>One time setup</span><span>{money(plan.setup)}</span></div>
        {addons.map((a) => <div key={a.key} className="tw:flex tw:justify-between"><span>{a.name}</span><span>{money(a.per === "month" && yearly ? a.price * 12 : a.price)}</span></div>)}
        <Separator className="tw:my-1" />
        <div className="tw:flex tw:justify-between tw:text-base tw:font-semibold"><span>Total today</span><span>{money(total)}</span></div>
        <div className="tw:text-muted-foreground">Plus applicable sales tax.</div>
      </CardContent>
      <CardFooter className="tw:flex-col tw:gap-2"><Button className={`tw:w-full ${TAP}`}><Icon name="lock" size="sm" />Pay {money(total)}</Button><span className="tw:text-center tw:text-xs tw:text-muted-foreground">Nothing goes live until our team approves your setup.</span></CardFooter>
    </Card>
  );
  const bar = (
    <div className="tw:mx-auto tw:flex tw:items-center tw:justify-between tw:gap-3 tw:lg:hidden">
      <span><span className="tw:block tw:text-xs tw:text-muted-foreground">Total today, plus tax</span><span className="tw:text-lg tw:font-semibold">{money(total)}</span></span>
      <Button className={TAP}><Icon name="lock" size="sm" />Pay</Button>
    </div>
  );
  return (
    <SignupFrame step="payment" title="Payment" lead="Your plan, any add ons, and your card." wide aside={summary} footer={bar} back>
      <div className="tw:grid tw:gap-6">
        <Card>
          <CardHeader><CardTitle>Your plan</CardTitle><CardAction><Button variant="ghost" className={TAP}>Change plan</Button></CardAction></CardHeader>
          <CardContent className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4">
            <span><span className="tw:rounded-full tw:px-2 tw:py-0.5 tw:text-xs tw:font-semibold" style={tint("nova")}>Nova</span><span className="tw:ml-2 tw:font-semibold">{money(planPrice)} a {yearly ? "year" : "month"}</span></span>
            <Interval yearly={yearly} setYearly={setYearly} />
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Add ons</CardTitle><CardDescription>Optional. Add or remove them any time from Billing.</CardDescription></CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">
            {ADDONS.map((a) => (
              <label key={a.key} htmlFor={`ad-${a.key}`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3 tw:py-3">
                <Checkbox id={`ad-${a.key}`} checked={Boolean(on[a.key])} onCheckedChange={(v) => setOn({ ...on, [a.key]: Boolean(v) })} />
                <span className="tw:flex-1"><span className="tw:font-medium">{a.name}</span>{a.popular ? <span className="tw:ml-2"><StatusBadge tone="info">Popular</StatusBadge></span> : null}{a.note ? <span className="tw:block tw:text-sm tw:text-muted-foreground">{a.note}</span> : null}</span>
                <span className="tw:text-sm">{money(a.price)} {a.per === "month" ? "a month" : "once"}</span>
              </label>
            ))}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Card</CardTitle><CardDescription>Paid securely through Stripe, the payment service. Zella Voice never sees your full card number.</CardDescription></CardHeader>
          <CardContent>
            <FieldGroup>
              <Field><FieldLabel htmlFor="card-no">Card number</FieldLabel><Input id="card-no" placeholder="1234 1234 1234 1234" inputMode="numeric" autoComplete="cc-number" /></Field>
              <div className="tw:grid tw:grid-cols-2 tw:gap-4"><Field><FieldLabel htmlFor="card-exp">Expiry</FieldLabel><Input id="card-exp" placeholder="MM / YY" autoComplete="cc-exp" /></Field><Field><FieldLabel htmlFor="card-cvc">Security code</FieldLabel><Input id="card-cvc" placeholder="123" inputMode="numeric" autoComplete="cc-csc" /></Field></div>
              <Field orientation="horizontal"><Switch id="autopay" defaultChecked /><FieldLabel htmlFor="autopay" className="tw:font-normal">Pay automatically each {yearly ? "year" : "month"}</FieldLabel></Field>
            </FieldGroup>
          </CardContent>
        </Card>
        <div className="tw:lg:hidden">{summary}</div>
      </div>
      <OwnerNote>Same layout as the planned renewal checkout: one page, plan and add ons on the left, the summary on the right, a total bar at the bottom on a phone. No trial is ever started here.</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 8. The setup checklist: ID, phone, a test call, then the review (decisions 323, 324) ---------------- */

const CHECKS = [
  ["Payment received", "$886 paid. A receipt is in your email.", "done", null, "check"],
  ["Verify your identity", "A photo of your driver's license or passport. Needed before we can approve.", "action", "Verify now", "badge"],
  ["Set up your phone", "Choose how callers reach your AI receptionist.", "next", "Set up", "call_split"],
  ["Test your AI receptionist", "One test call of up to 2 minutes to your own phone. You can test more once you're live.", "next", "Call me", "call"],
  ["Zella Voice review", "A Zella Voice owner checks your setup and approves it. Usually the same business day.", "wait", null, "schedule"],
];

function TestCall() {
  return (
    <Card className="tw:mt-6">
      <CardHeader><CardTitle>Test your AI receptionist</CardTitle><CardDescription>One call of up to 2 minutes to your own phone. You can test more once you're live.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-3">
        <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-primary-soft)] tw:p-3">
          <span className="tw:relative tw:flex tw:size-3"><span className="tw:absolute tw:inline-flex tw:size-full tw:animate-ping tw:rounded-full tw:bg-[var(--zella-live)] tw:opacity-60" /><span className="tw:relative tw:inline-flex tw:size-3 tw:rounded-full tw:bg-[var(--zella-live)]" /></span>
          <span className="tw:flex-1"><span className="tw:block tw:font-semibold">Ava is on the line</span><span className="tw:text-sm tw:text-muted-foreground">Calling {EXAMPLE.phone}, 0:42 of 2:00</span></span>
        </div>
        <Progress value={35} aria-label="Call time used" />
        <div className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3 tw:text-sm">
          <div className="tw:mb-1 tw:text-xs tw:font-semibold tw:text-muted-foreground">Live transcript</div>
          <p><span className="tw:font-semibold">Ava:</span> Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?</p>
          <p className="tw:mt-1"><span className="tw:font-semibold">You:</span> My kitchen sink is blocked.</p>
        </div>
      </CardContent>
      <CardFooter className="tw:justify-end"><Button variant="outline" className={TAP}><Icon name="call_end" size="sm" />End call</Button></CardFooter>
    </Card>
  );
}

// id: the photo ID panel is open; call: the ID is sent and the test call is running
export function SuChecklist({ id = false, call = false }) {
  const rows = CHECKS.map(([t, d, s, act, icon]) => {
    if (call && t === "Verify your identity") return [t, "Sent. A Zella Voice team member checks it by hand.", "done", null, "check"];
    if (call && t === "Set up your phone") return [t, "Keep my number and forward calls, (512) 555 0142.", "done", null, "check"];
    if (call && t === "Test your AI receptionist") return [t, d, "now", null, icon];
    return [t, d, s, act, icon];
  });
  const done = rows.filter((r) => r[2] === "done").length;
  return (
    <SignupFrame step="setup" title="Setting up Example Pipe Pros" lead="This takes about 5 to 10 minutes. You can close this page; we email you when it is ready." back={false} next={null}>
      <Card>
        <CardHeader><CardTitle>Setup progress</CardTitle><CardDescription>{done} of {rows.length} done</CardDescription><CardAction>{call ? <StatusBadge tone="info">Testing</StatusBadge> : <StatusBadge tone="warning">Action needed</StatusBadge>}</CardAction></CardHeader>
        <CardContent>
          <Progress value={(done / rows.length) * 100} aria-label="Setup progress" className="tw:mb-4" />
          <ol className="tw:divide-y tw:divide-border">
            {rows.map(([t, d, s, act, icon]) => (
              <li key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:gap-3 tw:py-3">
                <span className={`tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : s === "action" ? "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" : s === "now" ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}>
                  <Icon name={s === "done" ? "check" : icon} size="sm" />
                </span>
                <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
                {act ? <Button className={TAP} variant={s === "action" ? "default" : "outline"} disabled={s === "next"}>{act}</Button>
                  : s === "now" ? <StatusBadge tone="info">In progress</StatusBadge> : s === "wait" ? <StatusBadge tone="neutral">Waiting</StatusBadge> : <StatusBadge tone="success">Done</StatusBadge>}
              </li>
            ))}
          </ol>
        </CardContent>
      </Card>
      {id ? (
        <Card className="tw:mt-6">
          <CardHeader><CardTitle>Verify your identity</CardTitle><CardDescription>A Zella Voice team member checks it by hand. It is stored securely and only used to confirm who owns the business.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            {[["Front of your ID", "photo_camera"], ["Back of your ID", "photo_camera"]].map(([t, icon]) => (
              <button key={t} type="button" className="tw:flex tw:min-h-[160px] tw:flex-col tw:items-center tw:justify-center tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-[var(--zella-alt)] tw:p-4 tw:text-sm">
                <Icon name={icon} /><span className="tw:font-semibold">{t}</span><span className="tw:text-muted-foreground">Take a photo or upload a file</span>
              </button>
            ))}
            <p className="tw:text-sm tw:text-muted-foreground tw:sm:col-span-2">A driver's license, state ID or passport. JPG, PNG or PDF, up to 10 MB.</p>
          </CardContent>
          <CardFooter className="tw:justify-end"><Button className={TAP} disabled>Send for review</Button></CardFooter>
        </Card>
      ) : null}
      {call ? <TestCall /> : null}
      <OwnerNote>Order after payment (decision 324): verify identity (decision 321), set up the phone (decision 322), one test call of up to 2 minutes, then the Zella Voice review (decision 320). Each step opens once the one before is done. The business sees the welcome screen only after a Zella Voice owner approves.</OwnerNote>
    </SignupFrame>
  );
}

const FINISH = [
  ["sms", "Messaging", "Callbacks on and a text summary to you after each call. Two way AI texting is off.", "Review"],
  ["hub", "Integrations", "Connect Google Calendar to book jobs straight into it.", "Connect"],
  ["quiz", "Common questions and service area", "5 suggested answers for plumbing, and Austin plus 25 miles.", "Review"],
  ["group_add", "Invite your team", "Nova includes 5 team members.", "Invite"],
];

function FinishCards() {
  return (
    <div className="tw:grid tw:gap-3">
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
    <SignupFrame step="welcome" back={false} next={null}>
      <div className="tw:mx-auto tw:grid tw:max-w-[560px] tw:gap-5">
        <div className="tw:text-center">
          <span className="tw:mx-auto tw:grid tw:size-14 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"><Icon name="celebration" /></span>
          <h1 className="tw:mt-3 tw:text-[length:var(--zella-text-page)] tw:font-semibold">Welcome to Zella Voice</h1>
          <p className="tw:mt-1 tw:text-muted-foreground">Example Pipe Pros is approved. Ava is answering your calls now.</p>
        </div>
        <div><div className="tw:mb-2 tw:font-semibold">Finish setting up</div><FinishCards /></div>
        <Button className={`tw:w-full ${TAP}`}>Go to my home<Icon name="arrow_forward" size="sm" /></Button>
      </div>
    </SignupFrame>
  );
}

// the app's home screen after approval, with the "Finish setting up" cards (decision 324)
export function SuHome() {
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <header className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:border-b tw:border-border tw:bg-card tw:px-4 tw:py-3">
        <span><span className="tw:block tw:text-sm tw:text-muted-foreground">Good morning, Alex</span><span className="tw:font-semibold">Example Pipe Pros</span></span>
        <Button variant="ghost" size="icon" aria-label="Notifications"><Icon name="notifications" size="sm" /></Button>
      </header>
      <main className="tw:mx-auto tw:grid tw:max-w-[560px] tw:gap-5 tw:px-4 tw:pb-28 tw:pt-5">
        <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:bg-primary tw:p-4 tw:text-primary-foreground">
          <span className="tw:relative tw:flex tw:size-3"><span className="tw:relative tw:inline-flex tw:size-3 tw:rounded-full tw:bg-[var(--zella-live)]" /></span>
          <span className="tw:flex-1"><span className="tw:block tw:font-semibold">Ava is answering</span><span className="tw:text-sm tw:opacity-80">Forwarding from (512) 555 0142</span></span>
        </div>
        <div className="tw:grid tw:grid-cols-3 tw:gap-3">
          {[["Calls today", "0"], ["Booked", "0"], ["To call back", "0"]].map(([l, v]) => (
            <Card key={l} className="tw:gap-1 tw:py-3"><CardContent className="tw:px-3"><div className="tw:text-xs tw:text-muted-foreground">{l}</div><div className="tw:text-2xl tw:font-semibold">{v}</div></CardContent></Card>
          ))}
        </div>
        <div>
          <div className="tw:mb-2 tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">Finish setting up</span><span className="tw:text-sm tw:text-muted-foreground">0 of 4 done</span></div>
          <Progress value={0} aria-label="Finish setting up, 0 of 4 done" className="tw:mb-3" />
          <FinishCards />
        </div>
      </main>
      <nav aria-label="App menu" className="tw:fixed tw:inset-x-0 tw:bottom-0 tw:grid tw:grid-cols-4 tw:border-t tw:border-border tw:bg-card">
        {[["home", "Home", true], ["call", "Calls"], ["calendar_month", "Calendar"], ["menu", "More"]].map(([icon, l, on]) => (
          <span key={l} className={`tw:flex tw:min-h-[56px] tw:flex-col tw:items-center tw:justify-center tw:gap-0.5 tw:text-xs ${on ? "tw:font-semibold" : "tw:text-muted-foreground"}`}><Icon name={icon} size="sm" />{l}</span>
        ))}
      </nav>
    </div>
  );
}
