// Mock-up: Create a business, AI receptionist (step 4 in the rail), from the owner's shadcn UI Kit: Form Layout 1 (titled
// sections, each with its own card), Form Layout 16 (tabs), a summary list with a side panel, radio cards, checkbox groups, Input Group, Item rows and Alert. Owner, 15 Dec
// 2026: every business keeps every voice ("everyone have every voice"); the texting tick goes, and texting replies are
// set on the Automations step. Not part of the app: shown at /dev/mockups/create-receptionist.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldError, FieldGroup, FieldLabel, FieldLegend, FieldSeparator, FieldSet } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput, InputGroupText } from "@/components/ui/input-group";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Spinner } from "@/components/ui/spinner";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const TONES = [["professional", "Professional", "Clear, efficient and polite"], ["friendly", "Friendly", "Upbeat and approachable"], ["warm", "Warm", "Caring and reassuring"],
  ["casual", "Casual", "Relaxed and conversational"], ["premium", "Premium", "Polished, like a concierge"]];
const CAN = [["Answer customer questions", true], ["Answer phone calls", true], ["Send emails", false], ["Book appointments", true], ["Reschedule appointments", true],
  ["Cancel appointments", false], ["Collect customer details", true], ["Follow up with leads", false], ["Take messages for the team", true]];
const HAND = [["Caller asks for a person", true], ["The AI receptionist doesn't know the answer", true], ["Caller is upset", true], ["Emergency", true],
  ["Sensitive issue", false], ["Complex request", false], ["Billing question", false]];
const VOICES = [["default", "Zella Voice default", "Uses Ava"], ["ava", "Ava", "Cartesia, English, female"], ["marcus", "Marcus", "Cartesia, English, male"], ["lucia", "Lucia", "Cartesia, Spanish, female"]];
const STATES = [["ready", "Usual"], ["voices", "Voices didn't load"], ["saving", "Saving"], ["refused", "Language not in plan"], ["saved", "Saved"]];

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, t]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} onClick={() => onChange(k)}>{t}</Button>)}
    </div>
  );
}

// a titled section (Form Layout 1): its name and what it is for on the left, its card on the right
function Section({ title, text, children }) {
  return (
    <section className="tw:grid tw:gap-4 tw:lg:grid-cols-[240px_minmax(0,1fr)] tw:lg:gap-8">
      <div className="tw:flex tw:flex-col tw:gap-1">
        <h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{text}</p>
      </div>
      <Card><CardContent className="tw:flex tw:flex-col tw:gap-6">{children}</CardContent></Card>
    </section>
  );
}

// radio cards: one choice from a few, each with a line about it
function RadioCards({ value, onChange, items, label, cols = "tw:sm:grid-cols-2" }) {
  return (
    <RadioGroup value={value} onValueChange={onChange} aria-label={label} className={`tw:grid tw:gap-3 ${cols}`}>
      {items.map(([k, name, line]) => (
        <Label key={k} htmlFor={`${label}-${k}`} className="tw:flex tw:min-h-[56px] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:p-3 tw:font-normal tw:leading-normal tw:has-[[data-state=checked]]:border-[var(--zella-live)] tw:has-[[data-state=checked]]:bg-[var(--zella-primary-soft)]">
          <RadioGroupItem value={k} id={`${label}-${k}`} className="tw:mt-0.5" />
          <span className="tw:flex tw:min-w-0 tw:flex-col"><span className="tw:text-sm tw:font-medium">{name}</span><span className="tw:text-[13px] tw:text-muted-foreground">{line}</span></span>
        </Label>
      ))}
    </RadioGroup>
  );
}

function Checks({ items, legend, text }) {
  return (
    <FieldSet>
      <FieldLegend variant="label">{legend}</FieldLegend>
      {text && <FieldDescription>{text}</FieldDescription>}
      <FieldGroup data-slot="checkbox-group" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {items.map(([name, on]) => (
          <Field key={name} orientation="horizontal" className="tw:min-h-[44px] tw:items-center">
            <Checkbox id={`c-${name}`} defaultChecked={on} /><FieldLabel htmlFor={`c-${name}`} className="tw:font-normal">{name}</FieldLabel>
          </Field>
        ))}
      </FieldGroup>
    </FieldSet>
  );
}

// the three layouts the owner compares: A sections on one page (Form Layout 1), B tabs with a dot on the part that
// needs attention (Form Layout 16), C a summary row for each part with Edit opening a side panel (as the Team step)
function Layout({ layout, parts, problem }) {
  const [tab, setTab] = useState(parts[0].key);
  const [open, setOpen] = useState(null);
  if (layout === "tabs") {
    const part = parts.find((x) => x.key === tab) ?? parts[0];
    return (
      <div className="tw:flex tw:flex-col tw:gap-4">
        <Tabs value={tab} onValueChange={setTab}>
          <div className="tw:overflow-x-auto">
            <TabsList variant="line" className="tw:h-auto">
              {parts.map((x) => <TabsTrigger key={x.key} value={x.key} className="tw:min-h-[44px]">{x.title}{problem === x.key && <span aria-label="Needs attention" className="tw:size-2 tw:rounded-full tw:bg-destructive" />}</TabsTrigger>)}
            </TabsList>
          </div>
        </Tabs>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{part.text}</p>
        <Card><CardContent className="tw:flex tw:flex-col tw:gap-6">{part.body}</CardContent></Card>
      </div>
    );
  }
  if (layout === "summary") {
    const part = parts.find((x) => x.key === open);
    return (
      <>
        <Card>
          <CardContent>
            <ItemGroup className="tw:gap-0">
              {parts.map((x) => (
                <Item key={x.key} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-4 tw:last:border-b-0">
                  <ItemContent className="tw:min-w-0">
                    <ItemTitle className="tw:flex-wrap">{x.title}{problem === x.key && <StatusBadge tone="danger">Needs attention</StatusBadge>}</ItemTitle>
                    <ItemDescription className="tw:line-clamp-none">{x.summary}</ItemDescription>
                  </ItemContent>
                  <ItemActions><Button variant="outline" size="sm" onClick={() => setOpen(x.key)}>Edit</Button></ItemActions>
                </Item>
              ))}
            </ItemGroup>
          </CardContent>
        </Card>
        <Sheet open={Boolean(part)} onOpenChange={(o) => { if (!o) setOpen(null); }}>
          <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-xl">
            {part && (<>
              <SheetHeader><SheetTitle>{part.title}</SheetTitle><SheetDescription>{part.text}</SheetDescription></SheetHeader>
              <div className="tw:flex tw:flex-col tw:gap-6 tw:px-4">{part.body}</div>
              <SheetFooter><Button variant="outline" onClick={() => setOpen(null)}>Cancel</Button><Button onClick={() => setOpen(null)}>Keep changes</Button></SheetFooter>
            </>)}
          </SheetContent>
        </Sheet>
      </>
    );
  }
  return <>{parts.map((x) => <Section key={x.key} title={x.title} text={x.text}>{x.body}</Section>)}</>;
}

export function KitReceptionistStep() {
  const [state, setState] = useState("ready");
  const [tone, setTone] = useState("professional");
  const [voice, setVoice] = useState("default");
  const [model, setModel] = useState("default");
  const busy = state === "saving";
  const [layout, setLayout] = useState("sections");
  const parts = [
    { key: "voice", title: "Identity and voice", text: "The receptionist's name, language, voice and greeting. The owner can change the voice later in Settings.", summary: "Ava, English, the Zella Voice default voice, the approved greeting", body: (<>
        <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          <Field><FieldLabel htmlFor="r-name">Name</FieldLabel><Input id="r-name" defaultValue="Ava" /><FieldDescription>Callers hear it in the greeting.</FieldDescription></Field>
          <Field data-invalid={state === "refused" || undefined}>
            <FieldLabel htmlFor="r-lang">Language</FieldLabel>
            <NativeSelect id="r-lang" defaultValue={state === "refused" ? "es" : "en"} aria-invalid={state === "refused" || undefined}>
              <NativeSelectOption value="en">English</NativeSelectOption><NativeSelectOption value="es">Spanish</NativeSelectOption><NativeSelectOption value="both">English and Spanish</NativeSelectOption>
            </NativeSelect>
            {state === "refused" ? <FieldError>This plan includes 1 language.</FieldError> : <FieldDescription>Within the business's plan.</FieldDescription>}
          </Field>
        </FieldGroup>
        <FieldSeparator />
        <Field>
          <FieldLabel>Voice</FieldLabel>
          {state === "voices"
            ? <Alert><Icon name="info" /><AlertTitle>The voices didn't load</AlertTitle><AlertDescription><p className="tw:m-0">The saved voice is kept. Nothing is changed.</p><Button variant="outline" size="sm" className="tw:mt-2">Try again</Button></AlertDescription></Alert>
            : (<>
                <FieldDescription>Every approved voice, on every plan. Voices in the chosen language come first. Press play to hear one.</FieldDescription>
                <RadioGroup value={voice} onValueChange={setVoice} aria-label="Voice" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
                  {VOICES.map(([k, name, line]) => (
                    <Label key={k} htmlFor={`v-${k}`} className="tw:flex tw:min-h-[56px] tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:p-3 tw:font-normal tw:leading-normal tw:has-[[data-state=checked]]:border-[var(--zella-live)] tw:has-[[data-state=checked]]:bg-[var(--zella-primary-soft)]">
                      <RadioGroupItem value={k} id={`v-${k}`} />
                      <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col"><span className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-medium">{name}{k === "default" && <StatusBadge>Default</StatusBadge>}</span><span className="tw:text-[13px] tw:text-muted-foreground">{line}</span></span>
                      {k !== "default" && <Button variant="outline" size="icon" aria-label={`Play ${name}`}><Icon name="play_arrow" /></Button>}
                    </Label>
                  ))}
                </RadioGroup>
                <Button variant="link" className="tw:h-auto tw:self-start tw:p-0">Show all 21 voices</Button>
              </>)}
        </Field>
        <FieldSeparator />
        <Field>
          <FieldLabel htmlFor="r-greet">Greeting</FieldLabel>
          <Textarea id="r-greet" rows={3} placeholder="Leave empty to use the approved greeting" />
          <FieldDescription>The recording sentence is said only while recording is on.</FieldDescription>
          <p className="tw:m-0 tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm"><span className="tw:font-medium">Callers hear now: </span>Thanks for calling Example Salon. This is Ava, an AI receptionist. How can I help you today?</p>
        </Field>
    </>) },
    { key: "talk", title: "Conversation style", text: "The tone it uses with callers, and the AI model it runs on.", summary: "Professional, the platform default AI model", body: (<>
        <Field><FieldLabel>Tone</FieldLabel><RadioCards value={tone} onChange={setTone} items={TONES} label="Tone" cols="tw:sm:grid-cols-2 tw:xl:grid-cols-3" /></Field>
        <FieldSeparator />
        <Field>
          <FieldLabel>AI model</FieldLabel>
          <FieldDescription>Only models whose latest test calls passed. A change needs a reason, recorded in Activity, and is saved with its own button.</FieldDescription>
          <RadioCards value={model} onChange={setModel} items={[["default", "Platform default", "Follows the platform default, now and if it changes later"], ["other", "No other models yet", "Add one and run its test calls under AI and phone"]]} label="Model" />
        </Field>
    </>) },
    { key: "can", title: "Allowed actions", text: "The AI receptionist only takes the actions selected here.", summary: "6 of 9: answers questions and calls, books and reschedules, collects details, takes messages", body: (<>
        <Checks items={CAN} legend="Permitted actions" />
        <Item variant="muted" size="sm">
          <ItemContent><ItemTitle>Text message replies</ItemTitle><ItemDescription>Two way AI texting is set on the Automations step, by the business's plan.</ItemDescription></ItemContent>
          <ItemActions><Button variant="outline" size="sm">Open Automations</Button></ItemActions>
        </Item>
    </>) },
    { key: "hand", title: "Call transfer and escalation", text: "When a call goes to a person, who receives it, and what the receptionist must never say. If nobody answers, it takes a message.", summary: "4 reasons, to the business owner. 0 things it must never say", body: (<>
        <Checks items={HAND} legend="Transfer the call when" />
        <FieldSeparator />
        <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          <Field><FieldLabel htmlFor="h-to">Transfer to</FieldLabel>
            <NativeSelect id="h-to" defaultValue="owner"><NativeSelectOption value="owner">Business owner</NativeSelectOption><NativeSelectOption value="manager">Manager</NativeSelectOption><NativeSelectOption value="team_member">Specific team member</NativeSelectOption><NativeSelectOption value="phone_number">A phone number</NativeSelectOption></NativeSelect></Field>
          <Field><FieldLabel htmlFor="h-name">Name</FieldLabel><Input id="h-name" placeholder="Daniel Rivera" /></Field>
          <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="h-phone">Phone number</FieldLabel>
            <InputGroup><InputGroupAddon><InputGroupText>+1</InputGroupText></InputGroupAddon><InputGroupInput id="h-phone" placeholder="(555) 555-0170" inputMode="tel" /></InputGroup>
            <FieldDescription>A US number.</FieldDescription></Field>
        </FieldGroup>
        <FieldSeparator />
        <Field><FieldLabel htmlFor="h-never">Never say or do</FieldLabel>
          <Textarea id="h-never" rows={3} placeholder={"Never give medical advice\nNever promise a same day appointment"} /><FieldDescription>One per line.</FieldDescription></Field>
    </>) },
    { key: "faqs", title: "FAQs and policies", text: "Optional now. The business's own answers to common questions; the owner can add more later.", summary: "1 FAQ, no policies yet. Optional", body: (<>
        <Field>
          <FieldLabel>FAQs</FieldLabel>
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
            <span className="tw:text-[13px] tw:text-muted-foreground">Often asked:</span>
            {["Do you take walk ins?", "How much is a haircut?", "Is there parking?"].map((q) => <Button key={q} variant="outline" size="sm"><Icon name="add" size="sm" />{q}</Button>)}
          </div>
          <ItemGroup className="tw:gap-2">
            <Item variant="outline" size="sm">
              <ItemContent><ItemTitle>What are your opening hours?</ItemTitle><ItemDescription>Tuesday to Saturday, 9:00 AM to 7:00 PM.</ItemDescription></ItemContent>
              <ItemActions><Button variant="ghost" size="sm">Edit</Button><Button variant="ghost" size="icon" aria-label="Remove"><Icon name="delete" /></Button></ItemActions>
            </Item>
          </ItemGroup>
          <Button variant="outline" className="tw:self-start"><Icon name="add" />Add FAQ</Button>
        </Field>
        <FieldSeparator />
        <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          {["Cancellation policy", "Refund policy", "Payment policy", "Emergency policy", "Appointment policy", "Other information"].map((p) => (
            <Field key={p}><FieldLabel htmlFor={`p-${p}`}>{p}</FieldLabel><Textarea id={`p-${p}`} rows={2} /></Field>
          ))}
        </FieldGroup>
        <FieldSeparator />
        <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          <Field><FieldLabel htmlFor="n-1">Extra instructions</FieldLabel><Textarea id="n-1" rows={2} placeholder="For example, always confirm the caller's name before ending the call." /></Field>
          <Field><FieldLabel htmlFor="n-2">Appointment booking notes</FieldLabel><Textarea id="n-2" rows={2} placeholder="For example, new customers need a 60 minute slot." /></Field>
        </FieldGroup>
    </>) },
  ];
  return (
    <div className="tw:flex tw:flex-col tw:gap-8">
      <div className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-xs tw:text-muted-foreground">Mockup controls (not part of the screen)</span>
        <Switcher value={layout} onChange={setLayout} options={[["sections", "A. Sections"], ["tabs", "B. Tabs"], ["summary", "C. Summary rows"]]} label="Layout" />
        <Switcher value={state} onChange={setState} options={STATES} label="State" />
      </div>

      <div>
        <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Step 6 of 12</p>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-[-0.025em]">AI receptionist</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">The AI receptionist's identity and voice, conversation style, allowed actions and call transfers.</p>
      </div>

      {state === "refused" && (
        <Alert variant="destructive" role="alert" className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
          <Icon name="error" /><AlertTitle>Nothing was saved</AlertTitle>
          <AlertDescription>This plan includes 1 language. Move the business to a plan with Spanish first, or choose English.</AlertDescription>
        </Alert>
      )}

      <Layout layout={layout} parts={parts} problem={state === "refused" ? "voice" : ""} />

      <div className="tw:sticky tw:bottom-0 tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:bg-[var(--zella-bg)] tw:py-3">
        <p role="status" className="tw:m-0 tw:flex tw:items-center tw:gap-1.5 tw:text-[13px] tw:text-muted-foreground">
          {state === "saved" && <span className="tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" /></span>}
          {busy ? "Saving the AI receptionist" : state === "saved" ? "Saved just now. Callers hear the new greeting from the next call." : state === "refused" ? "Not saved" : "Changes not saved yet"}
        </p>
        <div className="tw:flex tw:gap-2">
          <Button variant="outline" disabled={busy}>Back</Button>
          <Button disabled={busy}>{busy && <Spinner label="Saving" />}{busy ? "Saving" : "Save and continue"}</Button>
        </div>
      </div>
    </div>
  );
}
