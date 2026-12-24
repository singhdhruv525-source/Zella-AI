// Create a business, the AI receptionist step (owner approved mock-up create-receptionist, layout C, 16 Dec 2026: "go
// with summary rows", "i need voice crousel", "yes build it"). Built from the owner's shadcn UI Kit: Form Layout 1's
// titled section for Identity and voice (with the same voice carousel as Settings > Voice, and its play buttons), then a
// summary row for each other part (Conversation style, Allowed actions, Call transfer and escalation, FAQs and
// policies) whose Edit opens a side panel (Sheet), as the Team step. The panels change the step's own values; the
// wizard's Save and continue saves the step (the AI model keeps its own Save model, with a reason). Replies to texts
// are set on the Automations step (owner, 15 Dec 2026), so this step doesn't offer that tick.
import { useCallback, useId, useRef, useState } from "react";
import { UsPhone } from "./UsPhone.jsx";
import { Icon } from "../BusinessUI";
import { VoiceSelect } from "../settings/VoiceSelect";
import { defaultVoiceName, languagesOf, unusedVoiceNote, voiceLabel } from "../settings/voiceChoices";
import { ESCALATION_TRIGGERS, LANGUAGES, PERSONALITIES, POLICIES, TRANSFER_TYPES } from "./options";
import { termFor } from "./setupData";
import { ModelCard } from "../business/ModelCard";
import { validatePhone } from "../formValidation";
import { SHOWN_CAPABILITIES, actionsSummary, knowledgeSummary, panelCloseBlock, problemParts, styleSummary, transferSummary } from "./receptionistSummary.js";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field as KitFieldRow, FieldDescription, FieldGroup, FieldLabel, FieldLegend, FieldSeparator, FieldSet } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

// a field with its label, from the kit (the old label-left row is kept only for the voice's own hint, below)
function Field({ label, hint, labelId, children, htmlFor }) {
  return (
    <KitFieldRow>
      {label && <FieldLabel id={labelId} htmlFor={htmlFor}>{label}</FieldLabel>}
      {children}
      {hint && <FieldDescription>{hint}</FieldDescription>}
    </KitFieldRow>
  );
}

// The receptionist's voice in the wizard: the same approved list and carousel as Settings > Voice (VoiceSelect), voices
// in the chosen language first. Saved with the step; it becomes the business's voice (zella_setup_voice_apply).
function VoiceField({ value, onChange, voice, businessId }) {
  const labelId = useId();
  if (!voice || voice.state === "loading") {
    return <Field label="Voice" labelId={labelId} hint="Loading the approved voices…"><VoiceSelect value="" choices={[]} disabled labelledBy={labelId} /></Field>;
  }
  if (voice.state === "error") {
    // unavailable, not the default: a saved voice stays as it is and isn't sent again while the list can't be read
    return (
      <Field label="Voice" hint={`The voices didn't load. ${value.voiceId ? "The saved voice is kept" : "Nothing is changed"}; open this step again to choose.`}>
        <p className="tw:m-0 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-dashed tw:border-border tw:p-3 tw:text-sm tw:text-muted-foreground">{value.voiceId ? "Saved voice, list unavailable" : "Voice list unavailable"}</p>
      </Field>
    );
  }
  const data = voice.data ?? {};
  const choices = data.choices ?? [];
  const chosen = choices.find((c) => c.id === value.voiceId);
  const defaultName = defaultVoiceName(data);
  const note = unusedVoiceNote(chosen, data.provider);
  return (
    <Field label="Voice" labelId={labelId} hint={note ?? (chosen ? `${voiceLabel(chosen)}. Every approved voice, on every plan. The owner can change it later in Settings.` : "Every approved voice, on every plan. Press play to hear a sample. Voices in the chosen language come first. The owner can change it later.")}>
      <VoiceSelect showProvider value={value.voiceId} onChange={(e) => onChange({ ...value, voiceId: e.target.value })} choices={choices}
        languages={languagesOf(value.language)} defaultName={defaultName} defaultId={data.default_voice_id} labelledBy={labelId} businessId={businessId} />
    </Field>
  );
}


// a titled section (Form Layout 1): its name and what it is for on the left, its card on the right
function Section({ title, text, children }) {
  return (
    <section className="tw:grid tw:gap-4 tw:lg:grid-cols-[220px_minmax(0,1fr)] tw:lg:gap-8" aria-label={title}>
      <div className="tw:flex tw:flex-col tw:gap-1">
        <h3 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h3>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{text}</p>
      </div>
      <Card><CardContent className="tw:flex tw:flex-col tw:gap-6">{children}</CardContent></Card>
    </section>
  );
}

// a group of tick boxes from the kit, two columns when there is room
function Checks({ legend, items, chosen, onToggle, idPrefix }) {
  return (
    <FieldSet>
      <FieldLegend variant="label">{legend}</FieldLegend>
      <FieldGroup data-slot="checkbox-group" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {items.map(([key, label]) => (
          <KitFieldRow key={key} orientation="horizontal" className="tw:min-h-[44px] tw:items-center">
            <Checkbox id={`${idPrefix}-${key}`} checked={chosen.includes(key)} onCheckedChange={(on) => onToggle(key, on === true)} />
            <FieldLabel htmlFor={`${idPrefix}-${key}`} className="tw:font-normal">{label}</FieldLabel>
          </KitFieldRow>
        ))}
      </FieldGroup>
    </FieldSet>
  );
}

const PARTS = [
  ["style", "Conversation style", "The tone it uses with callers, and the AI model it runs on."],
  ["actions", "Allowed actions", "The AI receptionist only takes the actions selected here."],
  ["transfer", "Call transfer and escalation", "When a call goes to a person, who receives it, and what the receptionist must never say. If nobody answers, it takes a message."],
  ["knowledge", "FAQs and policies", "Optional now. The business's own answers to common questions; the owner can add more later."],
];

export function ReceptionistStep({ value, onChange, terminology, showErrors, faqPrompts = [], voice, businessId, callerGreeting, greetingStale = false, onModelDirty, onGoTo }) {
  const [open, setOpen] = useState(null);
  const [modelDirty, setModelDirty] = useState(false);
  const [closeNote, setCloseNote] = useState(null);
  const modelChanged = useCallback((d) => { setModelDirty(Boolean(d)); onModelDirty?.(d); if (!d) setCloseNote(null); }, [onModelDirty]);
  const before = useRef(null);
  const set = (key) => (event) => onChange({ ...value, [key]: event.target.value });
  const asked = new Set(value.faqs.map((f) => f.question.trim().toLowerCase()));
  const prompts = faqPrompts.filter((q) => !asked.has(q.toLowerCase()));
  const setTransfer = (patch) => onChange({ ...value, escalation: { ...value.escalation, transferTo: { ...value.escalation.transferTo, ...patch } } });
  const toggleCap = (key, on) => onChange({ ...value, capabilities: on ? [...value.capabilities, key] : value.capabilities.filter((c) => c !== key) });
  const toggleTrigger = (key, on) => onChange({ ...value, escalation: { ...value.escalation, triggers: on ? [...value.escalation.triggers, key] : value.escalation.triggers.filter((t) => t !== key) } });
  const setFaq = (i, patch) => onChange({ ...value, faqs: value.faqs.map((f, j) => (j === i ? { ...f, ...patch } : f)) });
  const problems = showErrors || modelDirty ? problemParts(value, { modelDirty, phoneProblem: (p) => validatePhone(p) }) : new Set();
  const summary = { style: styleSummary(value), actions: actionsSummary(value), transfer: transferSummary(value), knowledge: knowledgeSummary(value) };
  const appt = termFor(terminology, "appointment");
  // Edit keeps what the part held, so Cancel puts it back; Keep changes closes the panel (the step saves them). An AI
  // model chosen but not saved keeps the panel open (closing it would drop the choice): Save model, or its own Cancel.
  const closeBlocked = () => { const note = panelCloseBlock({ modelDirty }); setCloseNote(note); return Boolean(note); };
  const edit = (key) => { before.current = value; setCloseNote(null); setOpen(key); };
  const cancel = () => { if (closeBlocked()) return; if (before.current) onChange(before.current); before.current = null; setOpen(null); };
  const keep = () => { if (closeBlocked()) return false; before.current = null; setOpen(null); return true; };
  const part = PARTS.find(([key]) => key === open);

  return (
    <div className="tw:flex tw:flex-col tw:gap-8">
      <Section title="Identity and voice" text="The receptionist's name, language, voice and greeting. The owner can change the voice later in Settings.">
        <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          <Field label="Name" htmlFor="rec-name" hint="Callers hear it in the greeting."><Input id="rec-name" value={value.name} onChange={set("name")} /></Field>
          <Field label="Language" htmlFor="rec-lang" hint="Within the business's plan. Voices in a newly chosen language appear once this step is saved.">
            <NativeSelect id="rec-lang" value={value.language} onChange={set("language")}>
              {LANGUAGES.map(([code, label]) => <NativeSelectOption key={code} value={code}>{label}</NativeSelectOption>)}
            </NativeSelect>
          </Field>
        </FieldGroup>
        <FieldSeparator />
        <VoiceField value={value} onChange={onChange} voice={voice} businessId={businessId} />
        <FieldSeparator />
        <Field label="Greeting" htmlFor="rec-greeting" hint="The first thing callers hear. Leave it empty to use the approved greeting; the recording sentence is said only while recording is on.">
          <Textarea id="rec-greeting" value={value.greeting} onChange={set("greeting")} rows={3} placeholder="Leave empty to use the approved greeting" />
        </Field>
        {/* what callers hear now, built by the call path itself (zella_call_greeting via setup_load), so the two can't
            drift apart; it changes once this step is saved */}
        {businessId && (
          <p className="tw:m-0 tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:p-3 tw:text-sm">
            <span className="tw:font-medium">Callers hear now: </span>
            {greetingStale ? "Saved. Callers hear the new greeting from the next call." : callerGreeting ?? "The greeting can't be shown right now. It is still used on calls."}
          </p>
        )}
      </Section>

      <Card>
        <CardContent>
          <ItemGroup className="tw:gap-0">
            {PARTS.map(([key, title]) => (
              <Item key={key} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-4 tw:last:border-b-0">
                <ItemContent className="tw:min-w-0">
                  <ItemTitle className="tw:flex-wrap">{title}{problems.has(key) && <StatusBadge tone="danger">Needs attention</StatusBadge>}</ItemTitle>
                  <ItemDescription className="tw:line-clamp-none">{summary[key]}</ItemDescription>
                </ItemContent>
                <ItemActions><Button type="button" variant="outline" size="sm" onClick={() => edit(key)} aria-label={`Edit ${title.toLowerCase()}`}>Edit</Button></ItemActions>
              </Item>
            ))}
          </ItemGroup>
        </CardContent>
      </Card>

      <Sheet open={Boolean(part)} onOpenChange={(o) => { if (!o) cancel(); }}>
        <SheetContent className="wiz-sheet tw:w-full tw:overflow-y-auto tw:sm:max-w-xl">
          {part && (<>
            <SheetHeader><SheetTitle>{part[1]}</SheetTitle><SheetDescription>{part[2]}</SheetDescription></SheetHeader>
            <div className="tw:flex tw:flex-col tw:gap-6 tw:px-4">
              {open === "style" && (<>
                <Field label="Tone">
                  <RadioGroup value={value.personality} onValueChange={(personality) => onChange({ ...value, personality })} aria-label="Tone" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
                    {PERSONALITIES.map(([key, label, description]) => (
                      <Label key={key} htmlFor={`tone-${key}`} className="tw:flex tw:min-h-[56px] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:p-3 tw:font-normal tw:leading-normal tw:has-[[data-state=checked]]:border-[var(--zella-live)] tw:has-[[data-state=checked]]:bg-[var(--zella-primary-soft)]">
                        <RadioGroupItem value={key} id={`tone-${key}`} className="tw:mt-0.5" />
                        <span className="tw:flex tw:min-w-0 tw:flex-col"><span className="tw:text-sm tw:font-medium">{label}</span><span className="tw:text-[13px] tw:text-muted-foreground">{description}</span></span>
                      </Label>
                    ))}
                  </RadioGroup>
                </Field>
                <FieldSeparator />
                <Field label="AI model" hint="Only models whose latest test calls passed. A change needs a reason, recorded in Activity, and is saved with its own Save model button.">
                  {businessId ? <ModelCard businessId={businessId} bare onDirty={modelChanged} /> : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Shown once the business is saved.</p>}
                </Field>
              </>)}
              {open === "actions" && (<>
                <Checks legend="Permitted actions" items={SHOWN_CAPABILITIES} chosen={value.capabilities} onToggle={toggleCap} idPrefix="cap" />
                <Item variant="muted" size="sm">
                  <ItemContent><ItemTitle>Text message replies</ItemTitle><ItemDescription>Two way AI texting is set on the Automations step, by the business's plan.</ItemDescription></ItemContent>
                  {onGoTo && <ItemActions><Button type="button" variant="outline" size="sm" onClick={() => { if (keep()) onGoTo("automations"); }}>Open Automations</Button></ItemActions>}
                </Item>
              </>)}
              {open === "transfer" && (<>
                <Checks legend="Transfer the call when" items={ESCALATION_TRIGGERS} chosen={value.escalation.triggers} onToggle={toggleTrigger} idPrefix="hand" />
                <FieldSeparator />
                <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
                  <Field label="Transfer to" htmlFor="hand-to">
                    <NativeSelect id="hand-to" value={value.escalation.transferTo.type} onChange={(e) => setTransfer({ type: e.target.value })}>
                      {TRANSFER_TYPES.map(([key, label]) => <NativeSelectOption key={key} value={key}>{label}</NativeSelectOption>)}
                    </NativeSelect>
                  </Field>
                  <Field label="Name" htmlFor="hand-name"><Input id="hand-name" placeholder="Name of the person" value={value.escalation.transferTo.name} onChange={(e) => setTransfer({ name: e.target.value })} /></Field>
                </FieldGroup>
                <UsPhone label="Transfer phone number" placeholder="(555) 555-0170" value={value.escalation.transferTo.phone} showErrors={showErrors} onChange={(phone) => setTransfer({ phone })} />
                <FieldSeparator />
                <Field label="Never say or do" htmlFor="rec-never" hint="One per line.">
                  <Textarea id="rec-never" value={value.restrictions} onChange={set("restrictions")} rows={4} placeholder={"Never give medical advice\nNever promise a same day appointment"} />
                </Field>
              </>)}
              {open === "knowledge" && (<>
                <FieldSet>
                  <FieldLegend variant="label">FAQs</FieldLegend>
                  <FieldDescription>Questions customers often ask, with the business's real answers.</FieldDescription>
                  {prompts.length > 0 && (
                    <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
                      <span className="tw:text-[13px] tw:text-muted-foreground">Often asked:</span>
                      {prompts.map((q) => <Button key={q} type="button" variant="outline" size="sm" onClick={() => onChange({ ...value, faqs: [...value.faqs, { question: q, answer: "" }] })}><Icon name="add" size="sm" />{q}</Button>)}
                    </div>
                  )}
                  {value.faqs.length === 0 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No FAQs yet. Add the questions callers ask most, with the business's own answers.</p>}
                  {value.faqs.map((f, i) => {
                    const missing = showErrors && f.question.trim() && !f.answer.trim();
                    return (
                      <div key={i} className="tw:flex tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:p-3">
                        <div className="tw:flex tw:items-center tw:gap-2">
                          <Input aria-label={`Question ${i + 1}`} placeholder="Question" value={f.question} onChange={(e) => setFaq(i, { question: e.target.value })} />
                          <Button type="button" variant="ghost" size="icon" aria-label={`Remove question ${i + 1}`} onClick={() => onChange({ ...value, faqs: value.faqs.filter((_, j) => j !== i) })}><Icon name="delete" /></Button>
                        </div>
                        <Textarea aria-label={`Answer ${i + 1}`} placeholder="Answer" rows={2} value={f.answer} aria-invalid={missing || undefined} onChange={(e) => setFaq(i, { answer: e.target.value })} />
                        {missing && <p className="tw:m-0 tw:text-[13px] tw:text-destructive">Add the answer, or remove this question.</p>}
                      </div>
                    );
                  })}
                  <Button type="button" variant="outline" className="tw:self-start" onClick={() => onChange({ ...value, faqs: [...value.faqs, { question: "", answer: "" }] })}><Icon name="add" />Add FAQ</Button>
                </FieldSet>
                <FieldSeparator />
                <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
                  {POLICIES.map(([key, label]) => (
                    <Field key={key} label={label} htmlFor={`pol-${key}`}>
                      <Textarea id={`pol-${key}`} rows={2} value={value.policies[key] || ""} onChange={(e) => onChange({ ...value, policies: { ...value.policies, [key]: e.target.value } })} />
                    </Field>
                  ))}
                </FieldGroup>
                <FieldSeparator />
                <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
                  <Field label="Extra instructions" htmlFor="rec-instr"><Textarea id="rec-instr" rows={2} value={value.instructions} onChange={set("instructions")} placeholder="For example, always confirm the caller's name before ending the call." /></Field>
                  <Field label={`${appt} booking notes`} htmlFor="rec-booking"><Textarea id="rec-booking" rows={2} value={value.bookingNotes} onChange={set("bookingNotes")} placeholder="For example, new customers need a 60 minute slot." /></Field>
                </FieldGroup>
              </>)}
            </div>
            <SheetFooter>
              {closeNote && <Alert variant="destructive" role="alert"><AlertTitle className="tw:line-clamp-none">{closeNote}</AlertTitle></Alert>}
              <Button type="button" variant="outline" onClick={cancel}>Cancel</Button>
              <Button type="button" onClick={keep}>Keep changes</Button>
            </SheetFooter>
          </>)}
        </SheetContent>
      </Sheet>
    </div>
  );
}
