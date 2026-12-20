// Development only: the self sign-up mock-ups for the owner's approval (/dev/mockups/su-*), from the owner's handwritten
// flow of 20 Dec 2026, relayed by the PR session: 0 Get ready, 1 account, 2 business, 3 AI receptionist, 4 phone,
// 5 messaging and integrations, 6 plan, 7 review, 8 payment with add-ons, 9 the setup checklist (photo ID, one test
// call, the Zella Voice review), then the welcome screen once a Zella Voice owner approves. The same steps on the website and in the
// app (owner answer a). The test call moved after payment, on the checklist (decision 323). Built from the owner's shadcn UI Kit: the auth and onboarding pattern (a top bar, a step
// tracker, one card per section, Field rows), pricing cards, and the checkout layout planned for the renewal checkout
// (one page, a summary aside, a total bar on phones). Plans, add-ons, industries and voices are production's (read
// only); the example business and the demo CRM are made up and live only in the web app (BIZ-9). Nothing is saved.
// Decisions recorded with it: D-319 (one flow, website and app), D-320 (every self sign-up waits for an owner's
// approval), D-321 (the photo ID check right after payment), D-322 (Transfer my number at launch, done by hand),
// D-323 (no call before payment: the order of steps 7 to 9; plan labels; a declined signup is refunded in full).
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
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { ADDONS, EXAMPLE, INDUSTRIES, PLANS, VOICES, money } from "./signup/signupData.js";
import { OwnerNote, PlanLabel, SignupFrame, TAP } from "./signup/SignupParts.jsx";

const EMPTY = "\u2013";   // an empty value (decision 317)

function Row({ label, hint, children }) {
  return (
    <Field className="tw:grid tw:gap-2 tw:sm:grid-cols-[200px_minmax(0,1fr)] tw:sm:items-start">
      <div><FieldLabel>{label}</FieldLabel>{hint ? <FieldDescription>{hint}</FieldDescription> : null}</div>
      <div className="tw:min-w-0">{children}</div>
    </Field>
  );
}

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

/* ---------------- 0. Get ready: the demo CRM with a guided tour ---------------- */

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

/* ---------------- 1. Create your account ---------------- */

export function SuAccount() {
  return (
    <SignupFrame step="account" back={false} next={["Create account", "arrow_forward"]}>
      <Card className="tw:mx-auto tw:max-w-[460px]">
        <CardHeader className="tw:text-center">
          <CardTitle className="tw:text-[length:var(--zella-text-xl)]">Create your Zella Voice account</CardTitle>
          <CardDescription>About 15 minutes to set up. You can stop and come back; we save as you go.</CardDescription>
        </CardHeader>
        <CardContent>
          <div className="tw:grid tw:gap-2">
            <Button variant="outline" className={TAP}><Icon name="ios" size="sm" />Continue with Apple</Button>
            <Button variant="outline" className={TAP}><Icon name="mail" size="sm" />Continue with Google</Button>
          </div>
          <div className="tw:my-4 tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or with your email<Separator className="tw:flex-1" /></div>
          <FieldGroup>
            <Field><FieldLabel htmlFor="su-name">Full name</FieldLabel><Input id="su-name" defaultValue={EXAMPLE.person} autoComplete="name" /></Field>
            <Field><FieldLabel htmlFor="su-email">Email</FieldLabel><Input id="su-email" type="email" defaultValue={EXAMPLE.email} autoComplete="email" /><FieldDescription>We send a link to confirm it.</FieldDescription></Field>
            <Field><FieldLabel htmlFor="su-pass">Password</FieldLabel><Input id="su-pass" type="password" defaultValue="examplepassword" autoComplete="new-password" /><FieldDescription>At least 8 characters, with upper and lower case letters and a number.</FieldDescription></Field>
            <Field orientation="horizontal" className="tw:items-start">
              <Checkbox id="su-terms" defaultChecked className="tw:mt-1" />
              <FieldLabel htmlFor="su-terms" className="tw:font-normal tw:leading-relaxed">I agree to the Zella Voice <a href="#terms" className="tw:font-semibold tw:underline">Terms of Service</a> and <a href="#privacy" className="tw:font-semibold tw:underline">Privacy Policy</a>.</FieldLabel>
            </Field>
          </FieldGroup>
        </CardContent>
        <CardFooter className="tw:justify-center tw:text-sm tw:text-muted-foreground">Already have an account?&nbsp;<a href="#signin" className="tw:font-semibold tw:text-foreground tw:underline">Sign in</a></CardFooter>
      </Card>
      <OwnerNote>Terms and Privacy are still drafts on production (Terms 0.1, Privacy 0.2). Self signup can't open until both are published.</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 2. Tell us about your business ---------------- */

export function SuBusiness() {
  const [several, setSeveral] = useState("one");
  return (
    <SignupFrame step="business" title="Tell us about your business" lead="We use this to personalize your Zella Voice workspace.">
      <Card>
        <CardContent>
          <FieldGroup>
            <Row label="Business name"><Input defaultValue={EXAMPLE.business} /></Row>
            <Row label="Industry" hint="Shapes the questions that follow.">
              <NativeSelect defaultValue={EXAMPLE.industry} className="tw:w-full">
                {INDUSTRIES.map((i) => <NativeSelectOption key={i.name} value={i.name} disabled={i.regulated}>{i.regulated ? `${i.name} (opening after legal review)` : i.name}</NativeSelectOption>)}
              </NativeSelect>
              <Alert className="tw:mt-3">
                <Icon name="tune" size="sm" />
                <AlertTitle>Setup tailored to Plumbing</AlertTitle>
                <AlertDescription>The next steps ask about your services, how you book jobs and what counts as an urgent call. A dental practice and a plumbing business need different questions, so the industry you pick changes them.</AlertDescription>
              </Alert>
            </Row>
            <Row label="Business phone number" hint="If you already have one. Optional."><Input defaultValue={EXAMPLE.phone} inputMode="tel" /></Row>
            <Row label="Location"><Input defaultValue={EXAMPLE.city} /></Row>
            <Row label="Time zone" hint="Your hours and bookings use it."><NativeSelect defaultValue="Central Time" className="tw:w-full">{["Eastern Time", "Central Time", "Mountain Time", "Arizona Time", "Pacific Time", "Alaska Time", "Hawaii Time"].map((z) => <NativeSelectOption key={z} value={z}>{z}</NativeSelectOption>)}</NativeSelect></Row>
            <Row label="Website" hint="Optional. We can read it to suggest answers."><Input defaultValue={EXAMPLE.website} inputMode="url" /></Row>
            <Row label="Locations">
              <RadioGroup value={several} onValueChange={setSeveral} className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
                <Choice id="loc-one" value="one" title="One location" checked={several === "one"}>Everything runs from one place.</Choice>
                <Choice id="loc-many" value="many" title="Several locations" checked={several === "many"} badge={<PlanLabel>Included in Apex</PlanLabel>}>Each location gets its own number and hours.</Choice>
              </RadioGroup>
            </Row>
          </FieldGroup>
        </CardContent>
      </Card>
      <OwnerNote>The six regulated industries (Healthcare, Dental, Legal, Financial Services, Insurance, Childcare) are shown but can't be chosen until their legal review (BIZ-8); those businesses are created by the team meanwhile.</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 3. Set up your AI receptionist ---------------- */

const HOURS = [["Monday", "8:00 AM", "6:00 PM"], ["Tuesday", "8:00 AM", "6:00 PM"], ["Wednesday", "8:00 AM", "6:00 PM"], ["Thursday", "8:00 AM", "6:00 PM"],
  ["Friday", "8:00 AM", "5:00 PM"], ["Saturday", "9:00 AM", "1:00 PM"], ["Sunday", null, null]];

export function SuReceptionist() {
  return (
    <SignupFrame step="receptionist" title="Set up your AI receptionist" lead="What it tells callers, and how it answers. You can change all of this later.">
      <div className="tw:grid tw:gap-6">
        <Card>
          <CardHeader><CardTitle>Business information</CardTitle><CardDescription>Your receptionist only says what you write here.</CardDescription></CardHeader>
          <CardContent>
            <FieldGroup>
              <Row label="Business hours">
                <div className="tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border">
                  {HOURS.map(([d, a, b]) => (
                    <div key={d} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-3 tw:px-3">
                      <span className="tw:w-28 tw:font-medium">{d}</span>
                      <span className="tw:flex-1 tw:text-sm">{a ? `${a} to ${b}` : "Closed"}</span>
                      <Switch defaultChecked={Boolean(a)} aria-label={`Open on ${d}`} />
                    </div>
                  ))}
                </div>
              </Row>
              <Row label="Holiday hours" hint="Days you are closed or open shorter."><div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone="neutral">Dec 25, closed</StatusBadge><StatusBadge tone="neutral">Jan 1, closed</StatusBadge><Button variant="outline" size="sm" className={TAP}><Icon name="add" size="sm" />Add a day</Button></div></Row>
              <Row label="Services offered">
                <div className="tw:grid tw:gap-2">
                  {[["Drain cleaning", "$149"], ["Water heater repair", "$189 and up"], ["Leak detection", "$129"]].map(([s, p]) => (
                    <div key={s} className="tw:grid tw:grid-cols-[minmax(0,1fr)_140px] tw:gap-2"><Input defaultValue={s} aria-label="Service" /><Input defaultValue={p} aria-label={`Price for ${s}`} /></div>
                  ))}
                  <Button variant="outline" className={`tw:justify-self-start ${TAP}`}><Icon name="add" size="sm" />Add a service</Button>
                </div>
              </Row>
              <Row label="Share prices with callers" hint="Only if you want them said on calls.">
                <div className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3"><Switch id="share-prices" /><label htmlFor="share-prices" className="tw:text-sm">Off: the receptionist says a team member will give a price.</label></div>
              </Row>
              <Row label="Common questions" hint="Questions callers ask, with your answers.">
                <div className="tw:grid tw:gap-2">
                  <Input defaultValue="Do you charge for an estimate?" aria-label="Question" />
                  <Textarea defaultValue="Estimates are free for jobs in Austin. We confirm the price before any work starts." aria-label="Answer" />
                  <Button variant="outline" className={`tw:justify-self-start ${TAP}`}><Icon name="add" size="sm" />Add a question</Button>
                </div>
              </Row>
              <Row label="Location and service area"><Input defaultValue="Austin and 25 miles around it" /></Row>
            </FieldGroup>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Call handling</CardTitle><CardDescription>How your receptionist greets callers.</CardDescription></CardHeader>
          <CardContent>
            <FieldGroup>
              <Row label="Receptionist's name" hint="The name it gives callers."><Input defaultValue="Ava" /></Row>
              <Row label="Greeting">
                <div className="tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)] tw:p-4 tw:text-sm">
                  <div className="tw:mb-1 tw:text-xs tw:font-semibold tw:text-muted-foreground">Example greeting</div>
                  "Thanks for calling Example Pipe Pros, this is Ava. Is this an emergency, or can I help you book a visit?"
                </div>
                <Button variant="link" className={`tw:mt-1 tw:px-0 ${TAP}`}><Icon name="add" size="sm" />Add a question to ask every caller</Button>
              </Row>
              <Row label="Urgent calls" hint="Plumbing: burst pipes, flooding, no water.">
                <NativeSelect defaultValue="oncall" className="tw:w-full"><NativeSelectOption value="oncall">Send to the person on call, then text me</NativeSelectOption><NativeSelectOption value="message">Take a message and text me at once</NativeSelectOption></NativeSelect>
              </Row>
              <Row label="Voice"><div className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3"><span><span className="tw:font-semibold">Marissa</span><span className="tw:text-sm tw:text-muted-foreground">, warm and calm</span></span><Button variant="outline" className={TAP}>Choose a voice</Button></div></Row>
            </FieldGroup>
          </CardContent>
        </Card>
      </div>
    </SignupFrame>
  );
}

export function SuVoice() {
  const [voice, setVoice] = useState("Marissa");
  return (
    <SignupFrame step="receptionist" title="Choose a voice" lead="Listen first. The sample reads your own greeting.">
      <RadioGroup value={voice} onValueChange={setVoice} className="tw:grid tw:gap-3 tw:sm:grid-cols-2 tw:lg:grid-cols-3">
        {VOICES.map(([name, feel], i) => (
          <label key={name} htmlFor={`v-${name}`} className={`tw:flex tw:cursor-pointer tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-4 ${voice === name ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
            <span className="tw:flex tw:items-center tw:gap-3">
              <RadioGroupItem id={`v-${name}`} value={name} />
              <span className="tw:flex-1"><span className="tw:block tw:font-semibold">{name}</span><span className="tw:text-sm tw:text-muted-foreground">{feel}</span></span>
              {i >= 2 ? <PlanLabel>Nova and up</PlanLabel> : null}
            </span>
            <Button variant="outline" className={TAP} aria-label={`Play ${name}`}><Icon name={i === 0 ? "pause" : "play_arrow"} size="sm" />{i === 0 ? "Playing" : "Listen"}</Button>
            {i === 0 ? <Progress value={45} aria-label="Playing Marissa" /> : null}
          </label>
        ))}
      </RadioGroup>
      <OwnerNote>Voice names are production's. Core includes 2 voices, Nova 6, Apex 12; voices past a plan's count carry a small plan label instead of being hidden, because the plan is chosen at step 6. Flagged for you: show and label, or hide until a plan is chosen?</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 4. Phone setup ---------------- */

const PHONE = [
  ["new", "add_call", "Get a new number", "Zella Voice gets you a local number in your area code. Put it on your website and cards; calls to it go straight to your AI receptionist. Ready once your signup is approved."],
  ["forward", "phone_forwarded", "Keep my number and forward calls", "Your number stays with your phone company. You turn on call forwarding there (we show you how for your carrier), so your calls reach your AI receptionist. You can turn it off any time."],
  ["transfer", "swap_horiz", "Transfer my number to Zella Voice", "Your number moves from your phone company to Zella Voice for good. We file the transfer for you; it usually takes 1 to 3 weeks, and calls keep working the whole time."],
  ["help", "help", "I'm not sure, help me choose", "Answer two quick questions, or ask us to call you. We'll suggest the right option."],
];

export function SuPhone() {
  const [pick, setPick] = useState("forward");
  return (
    <SignupFrame step="phone" title="Set up your phone" lead="How callers will reach your AI receptionist.">
      <RadioGroup value={pick} onValueChange={setPick} className="tw:grid tw:gap-3">
        {PHONE.map(([v, icon, t, d]) => <Choice key={v} id={`ph-${v}`} value={v} icon={icon} title={t} checked={pick === v}>{d}</Choice>)}
      </RadioGroup>
      <Card className="tw:mt-6">
        <CardHeader><CardTitle>Forwarding and transferring are different</CardTitle></CardHeader>
        <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          <div className="tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)] tw:p-4"><div className="tw:font-semibold">Forwarding</div><p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">Your number stays yours with your phone company. Calls are passed on to Zella Voice. Quick to set up, easy to undo, and you keep paying your phone company.</p></div>
          <div className="tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)] tw:p-4"><div className="tw:font-semibold">Transferring</div><p className="tw:mt-1 tw:text-sm tw:text-muted-foreground">Your number leaves your phone company and Zella Voice looks after it. Takes 1 to 3 weeks. Your old phone line and its bill end when it is done.</p></div>
        </CardContent>
      </Card>
      <OwnerNote>Transfer is offered at launch, and the team does each transfer by hand (owner answer d, decision 322). No number is bought, forwarded or transferred until a Zella Voice owner approves the signup (decision 320).</OwnerNote>
    </SignupFrame>
  );
}

const PHONE_STATES = [["Submitted", "Dec 20, 2:14 PM", "done"], ["Under review", "Our team is checking it with your phone company", "now"], ["Action needed", EMPTY, "next"], ["Completed", EMPTY, "next"]];

export function SuPhoneStatus() {
  return (
    <SignupFrame step="phone" title="Your number transfer" lead="We'll email you at each step. You can keep going with setup meanwhile.">
      <Card>
        <CardHeader>
          <CardTitle>(512) 555 0142</CardTitle>
          <CardDescription>Moving from your phone company to Zella Voice. Calls keep working the whole time.</CardDescription>
          <CardAction><StatusBadge tone="info">Under review</StatusBadge></CardAction>
        </CardHeader>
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
    </SignupFrame>
  );
}

/* ---------------- 5. Messaging and integrations ---------------- */

export function SuMessaging() {
  return (
    <SignupFrame step="messaging" title="Messaging and integrations" lead="What your receptionist does besides answering the phone.">
      <div className="tw:grid tw:gap-6">
        <Card>
          <CardHeader><CardTitle>On every call</CardTitle></CardHeader>
          <CardContent className="tw:divide-y tw:divide-border">
            {[["Answer common questions", "Uses the answers you gave in step 3.", true], ["Take callback requests", "Writes down who to call back and why, and tells you.", true],
              ["Text the caller a summary", "A short text after the call with what was agreed.", false]].map(([t, d, on]) => (
              <div key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:justify-between tw:gap-4 tw:py-3">
                <span><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span><Switch defaultChecked={on} aria-label={t} />
              </div>
            ))}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Text messaging</CardTitle><CardDescription>Texts to customers need a carrier registration. We file it for you with the details below.</CardDescription></CardHeader>
          <CardContent>
            <FieldGroup>
              <Row label="Legal business name"><Input defaultValue="Example Pipe Pros LLC" /></Row>
              <Row label="What you text customers"><NativeSelect defaultValue="service" className="tw:w-full"><NativeSelectOption value="service">Appointment reminders and service updates</NativeSelectOption><NativeSelectOption value="both">Service updates and replies to customers</NativeSelectOption></NativeSelect></Row>
              <Row label="Two way AI texting" hint="Customers text you; your receptionist replies.">
                <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3"><Switch id="tw-texting" defaultChecked /><label htmlFor="tw-texting" className="tw:text-sm">On</label><PlanLabel>Included in Apex, $19 a month on Core and Nova</PlanLabel></div>
              </Row>
            </FieldGroup>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><CardTitle>Integrations</CardTitle><CardDescription>Connect these now or later from Settings.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            {[["calendar_month", "Google Calendar", "Book jobs into your calendar", null], ["language", "Website and Google leads", "New leads are called back", "Add on, $19 a month"],
              ["thumb_up", "Facebook and Instagram leads", "Messages and lead forms", "Add on, $39 a month"], ["mail", "Business email", "Replies from your own address", null]].map(([icon, t, d, label]) => (
              <div key={t} className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3">
                <Icon name={icon} /><span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span>{label ? <span className="tw:mt-1 tw:block"><PlanLabel>{label}</PlanLabel></span> : null}</span>
                <Button variant="outline" className={TAP}>Connect</Button>
              </div>
            ))}
          </CardContent>
        </Card>
      </div>
      <OwnerNote>Two way AI texting follows decision 313: Apex includes it; Core and Nova add it for $19 a month. The relayed notes said "Apex only, $19 as an add on"; the mockup follows decision 313 until you say otherwise.</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 6. Choose a plan ---------------- */

function Interval({ yearly, setYearly }) {
  return (
    <div role="radiogroup" aria-label="Billing period" className="tw:inline-flex tw:rounded-full tw:border tw:border-border tw:bg-card tw:p-1">
      {[["Monthly", false], ["Yearly, 2 months free", true]].map(([l, v]) => (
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

/* ---------------- 7. Review (no call before payment, decision 323) ---------------- */

const REVIEW = [["Your business", [["Name", EXAMPLE.business], ["Industry", EXAMPLE.industry], ["Location", `${EXAMPLE.city}, ${EXAMPLE.zone}`], ["Website", EXAMPLE.website]]],
  ["AI receptionist", [["Name and voice", "Ava, Marissa's voice"], ["Hours", "Mon to Fri 8 AM to 6 PM, Sat 9 AM to 1 PM"], ["Services", "3 services, prices not shared"], ["Urgent calls", "To the person on call, then a text"]]],
  ["Phone", [["Option", "Keep my number and forward calls"], ["Number", EXAMPLE.phone]]],
  ["Messaging", [["Callbacks", "On"], ["Two way AI texting", "On, $19 a month on Nova"], ["Integrations", EMPTY]]],
  ["Plan", [["Plan", "Nova, monthly"], ["Price", "$499 a month plus $349 one time setup"]]]];

export function SuReview() {
  return (
    <SignupFrame step="review" title="Review your setup" lead="Check everything before you pay. You can test your receptionist with a call right after payment." next={["Continue to payment", "arrow_forward"]}>
      <div className="tw:grid tw:gap-4">
        {REVIEW.map(([t, rows]) => (
          <Card key={t} className="tw:gap-3">
            <CardHeader><CardTitle>{t}</CardTitle><CardAction><Button variant="ghost" className={TAP}><Icon name="edit" size="sm" />Edit</Button></CardAction></CardHeader>
            <CardContent><dl className="tw:grid tw:gap-2 tw:text-sm">{rows.map(([k, v]) => <div key={k} className="tw:grid tw:grid-cols-[150px_minmax(0,1fr)] tw:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}</dl></CardContent>
          </Card>
        ))}
      </div>
      <OwnerNote>No call costs money before payment (owner, 20 Dec 2026, decision 323): the test call moved to the setup checklist, right after payment and the photo ID check.</OwnerNote>
    </SignupFrame>
  );
}

/* ---------------- 8. Payment, with add-ons ---------------- */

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

/* ---------------- 9. The setup checklist: ID, a test call, then the review (decision 323) ---------------- */

const CHECKS = [
  ["Payment received", "$886 paid. A receipt is in your email.", "done", null],
  ["Verify your identity", "A photo of your driver's license or passport. Needed before we can approve.", "action", "Verify now"],
  ["Test your AI receptionist", "One test call of up to 2 minutes to your own phone. You can test more once you're live.", "next", "Call me"],
  ["Zella Voice review", "A Zella Voice owner checks your setup and approves it. Usually the same business day.", "wait", null],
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
  const rows = CHECKS.map(([t, d, s, act]) => {
    if (call && t === "Verify your identity") return [t, "Sent. A Zella Voice team member checks it by hand.", "done", null];
    if (call && t === "Test your AI receptionist") return [t, d, "now", null];
    return [t, d, s, act];
  });
  const done = rows.filter((r) => r[2] === "done").length;
  return (
    <SignupFrame step="setup" title="Setting up Example Pipe Pros" lead="This takes about 5 to 10 minutes. You can close this page; we email you when it is ready." back={false} next={null}>
      <Card>
        <CardHeader><CardTitle>Setup progress</CardTitle><CardDescription>{done} of {rows.length} done</CardDescription><CardAction>{call ? <StatusBadge tone="info">Testing</StatusBadge> : <StatusBadge tone="warning">Action needed</StatusBadge>}</CardAction></CardHeader>
        <CardContent>
          <Progress value={(done / rows.length) * 100} aria-label="Setup progress" className="tw:mb-4" />
          <ol className="tw:divide-y tw:divide-border">
            {rows.map(([t, d, s, act]) => (
              <li key={t} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:gap-3 tw:py-3">
                <span className={`tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full ${s === "done" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : s === "action" ? "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" : s === "now" ? "tw:bg-[var(--zella-primary-soft)]" : "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground"}`}>
                  <Icon name={s === "done" ? "check" : s === "action" ? "badge" : s === "now" ? "call" : t.startsWith("Test") ? "call" : "schedule"} size="sm" />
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
      <OwnerNote>Order after payment (owner, 20 Dec 2026, decision 323): verify identity (decision 321), then one test call of up to 2 minutes, then the Zella Voice review (decision 320). The test call opens once the ID is sent. The business sees the welcome screen only after a Zella Voice owner approves.</OwnerNote>
    </SignupFrame>
  );
}

export function SuWelcome() {
  return (
    <SignupFrame step="welcome" back={false} next={null}>
      <Card className="tw:mx-auto tw:max-w-[560px] tw:text-center">
        <CardHeader className="tw:items-center">
          <span className="tw:mx-auto tw:grid tw:size-14 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"><Icon name="celebration" /></span>
          <CardTitle className="tw:mt-3 tw:text-[length:var(--zella-text-page)]">Welcome to Zella Voice</CardTitle>
          <CardDescription>Example Pipe Pros is approved. Ava is ready to answer your calls.</CardDescription>
        </CardHeader>
        <CardContent className="tw:grid tw:gap-3 tw:text-left">
          {[["phone_forwarded", "Turn on call forwarding", "Two minutes, with steps for your carrier."], ["call", "Make a test call", "Hear Ava answer your own number."], ["group_add", "Invite your team", "They get their own sign in."]].map(([icon, t, d]) => (
            <div key={t} className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3"><Icon name={icon} /><span className="tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span><Icon name="chevron_right" size="sm" /></div>
          ))}
        </CardContent>
        <CardFooter className="tw:justify-center"><Button className={TAP}>Open my workspace<Icon name="arrow_forward" size="sm" /></Button></CardFooter>
      </Card>
    </SignupFrame>
  );
}
