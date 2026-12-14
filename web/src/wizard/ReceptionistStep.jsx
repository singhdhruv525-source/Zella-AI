// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { PhoneField } from "../formFields";
import { useEffect, useId, useState } from "react";
import { Icon } from "../BusinessUI";
import { VoiceSelect } from "../settings/VoiceSelect";
import { defaultVoiceName, languagesOf, unusedVoiceNote, voiceLabel } from "../settings/voiceChoices";
import { Badge, ListEditor, Section } from "./fields";
import { KitField as Field } from "./kitField";
import { CAPABILITIES, ESCALATION_TRIGGERS, LANGUAGES, PERSONALITIES, POLICIES, TRANSFER_TYPES } from "./options";
import { termFor } from "./setupData";
import { ModelCard } from "../business/ModelCard";
import { callOwnerFunction } from "./api";
import { openingPreview, recordingWords } from "./receptionistRows.js";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";

// one tick box with its words (shadcn Checkbox); later: a capability that isn't built yet, which can't be ticked
function Tick({ id, label, checked, onChange, later = "" }) {
  return (
    <label htmlFor={id} className={`wiz-tick ${checked ? "checked" : ""} ${later ? "is-later" : ""}`}>
      <Checkbox id={id} checked={checked} disabled={Boolean(later)} onCheckedChange={(on) => onChange(on === true)} />
      <span>{label}</span>
      {later && <Badge>{later}</Badge>}
    </label>
  );
}

// The receptionist's voice in the wizard: the same approved list and carousel as Settings > Voice (VoiceSelect), voices
// in the chosen language first. Saved with the step; it becomes the business's voice (zella_setup_voice_apply).
function VoiceField({ value, onChange, voice }) {
  const labelId = useId();
  if (!voice || voice.state === "loading") {
    return <Field label="Voice" full bare labelId={labelId} hint="Loading the approved voices…"><VoiceSelect value="" choices={[]} disabled labelledBy={labelId} /></Field>;
  }
  if (voice.state === "error") {
    // unavailable, not the default: a saved voice stays as it is and isn't sent again while the list can't be read
    return (
      <Field label="Voice" full bare hint={`The voices didn't load. ${value.voiceId ? "The saved voice is kept" : "Nothing is changed"}; open this step again to choose.`}>
        <div className="wiz-empty">{value.voiceId ? "Saved voice, list unavailable" : "Voice list unavailable"}</div>
      </Field>
    );
  }
  const data = voice.data ?? {};
  const choices = data.choices ?? [];
  const chosen = choices.find((c) => c.id === value.voiceId);
  const defaultName = defaultVoiceName(data);
  const note = unusedVoiceNote(chosen, data.provider);
  return (
    <Field label="Voice" full bare labelId={labelId} hint={note ?? (chosen ? `${voiceLabel(chosen)}. The owner can change it later in Settings.` : "Press play to hear a sample. Voices in the chosen language come first. The owner can change it later.")}>
      <VoiceSelect value={value.voiceId} onChange={(e) => onChange({ ...value, voiceId: e.target.value })} choices={choices}
        languages={languagesOf(value.language)} defaultName={defaultName} defaultId={data.default_voice_id} labelledBy={labelId} />
    </Field>
  );
}

// The business's call recording, as its plan sets it (zella_recording_status through owner-provision-business).
function RecordingRow({ businessId, onStatus }) {
  const [state, setState] = useState({ loading: true });
  useEffect(() => {
    if (!businessId) return undefined;
    let off = false;
    callOwnerFunction("recording_status", { businessId }).then(
      (d) => { if (!off) { setState({ data: d }); onStatus?.(d); } },
      (e) => { if (!off) setState({ error: e.message }); });
    return () => { off = true; };
  }, [businessId]); // eslint-disable-line react-hooks/exhaustive-deps
  if (!businessId) return <span className="op-muted">Shown once the business is saved.</span>;
  if (state.loading) return <span className="op-muted" role="status">Checking the plan…</span>;
  if (state.error) return <span className="op-error" role="alert">The recording status couldn't be checked: {state.error}</span>;
  const [tone, badge, words] = recordingWords(state.data);
  return (
    <div className="wiz-rec">
      <span className="wiz-rec-line"><Badge tone={tone}>{badge}</Badge><span>{words}</span></span>
      <small className="wiz-hint">Healthcare, dental and legal businesses start with it off.</small>
    </div>
  );
}

// Capabilities that can't be ticked yet: two-way AI texting isn't built (ARCHITECTURE §14.3). A business that already
// has it saved keeps it ticked, and can untick it.
const LATER = { handle_sms: "Coming later" };

export function ReceptionistStep({ value, onChange, terminology, showErrors, faqPrompts = [], voice, businessId, businessName }) {
  const set = (key) => (event) => onChange({ ...value, [key]: event.target.value });
  const asked = new Set(value.faqs.map((f) => f.question.trim().toLowerCase()));
  const prompts = faqPrompts.filter((q) => !asked.has(q.toLowerCase()));
  const [recording, setRecording] = useState(null);
  const setTransfer = (patch) => onChange({ ...value, escalation: { ...value.escalation, transferTo: { ...value.escalation.transferTo, ...patch } } });
  const toggleCap = (key, on) => onChange({ ...value, capabilities: on ? [...value.capabilities, key] : value.capabilities.filter((c) => c !== key) });
  const faqCount = value.faqs.length;
  const policyCount = POLICIES.filter(([key]) => String(value.policies[key] ?? "").trim()).length;

  return (
    <>
      <div className="owner-form-grid">
        <Field label="Name" hint="Callers hear it in the opening"><Input value={value.name} onChange={set("name")} /></Field>
        <Field label="Language" hint="Within the business's plan. Voices in a newly chosen language appear once this step is saved.">
          <NativeSelect value={value.language} onChange={set("language")}>
            {LANGUAGES.map(([code, label]) => <NativeSelectOption key={code} value={code}>{label}</NativeSelectOption>)}
          </NativeSelect>
        </Field>
        <VoiceField value={value} onChange={onChange} voice={voice} />
        <Field label="Opening" hint="The first thing callers hear. Leave it empty to use the approved opening shown; the recording sentence is said only while recording is on.">
          <Textarea value={value.greeting} onChange={set("greeting")} rows={3}
            placeholder={openingPreview(businessName, value.name, recording?.recording_on === true)} />
        </Field>
        <Field label="AI model" hint="Only models that passed this industry's test calls. The platform default unless one is chosen." bare>
          {businessId ? <ModelCard businessId={businessId} bare /> : <span className="op-muted">Shown once the business is saved.</span>}
        </Field>
        <Field label="Call recording" hint="Follows the plan" bare>
          <RecordingRow businessId={businessId} onStatus={setRecording} />
        </Field>
        <Field label="Tone" bare>
          <div className="wiz-choice-row wiz-choice-tones" role="radiogroup" aria-label="Tone">
            {PERSONALITIES.map(([key, label, description]) => (
              <button type="button" key={key} role="radio" aria-checked={value.personality === key}
                className={`wiz-choice ${value.personality === key ? "selected" : ""}`} onClick={() => onChange({ ...value, personality: key })}>
                <strong>{label}</strong>
                <span>{description}</span>
              </button>
            ))}
          </div>
        </Field>
        <Field label="What it can do" hint="The server refuses anything not ticked here" bare>
          <div className="wiz-ticks">
            {CAPABILITIES.map(([key, label]) => {
              const on = value.capabilities.includes(key);
              return <Tick key={key} id={`cap-${key}`} label={label} checked={on} later={LATER[key] && !on ? LATER[key] : ""} onChange={(v) => toggleCap(key, v)} />;
            })}
          </div>
        </Field>
        <Field label="Hand over to a person" hint="When the AI receptionist transfers the call, or takes a message if nobody answers" bare>
          <div className="wiz-handover">
            <div className="wiz-ticks">
              {ESCALATION_TRIGGERS.map(([key, label]) => {
                const on = value.escalation.triggers.includes(key);
                const triggers = (v) => (v ? [...value.escalation.triggers, key] : value.escalation.triggers.filter((t) => t !== key));
                return <Tick key={key} id={`hand-${key}`} label={label} checked={on} onChange={(v) => onChange({ ...value, escalation: { ...value.escalation, triggers: triggers(v) } })} />;
              })}
            </div>
            <div className="tw:grid tw:gap-2 tw:sm:grid-cols-2">
              <NativeSelect aria-label="Transfer to" value={value.escalation.transferTo.type} onChange={(e) => setTransfer({ type: e.target.value })}>
                {TRANSFER_TYPES.map(([key, label]) => <NativeSelectOption key={key} value={key}>{label}</NativeSelectOption>)}
              </NativeSelect>
              <Input aria-label="Name of the person" placeholder="Name" value={value.escalation.transferTo.name} onChange={(e) => setTransfer({ name: e.target.value })} />
            </div>
            <PhoneField value={value.escalation.transferTo.phone} showErrors={showErrors} label="Transfer phone number" usOnly
              onChange={(phone) => setTransfer({ phone })} />
          </div>
        </Field>
        <Field label="Never say or do" hint="One per line">
          <Textarea value={value.restrictions} onChange={set("restrictions")} rows={3}
            placeholder={"Never give medical advice\nNever promise a same day appointment"} />
        </Field>
      </div>

      <details className="wiz-more">
        <summary>FAQs and policies <span className="wiz-more-note">Optional now: {faqCount} FAQ{faqCount === 1 ? "" : "s"}, {policyCount} polic{policyCount === 1 ? "y" : "ies"}. The owner can add them later.</span></summary>
        <Section title="FAQs" description="Questions customers often ask, with the business's real answers.">
          {prompts.length > 0 && (
            <div className="wiz-chip-row wiz-prompts">
              <span className="wiz-hint">Often asked:</span>
              {prompts.map((q) => (
                <button key={q} type="button" className="wiz-chip" onClick={() => onChange({ ...value, faqs: [...value.faqs, { question: q, answer: "" }] })}><Icon name="add" size="sm" />{q}</button>
              ))}
            </div>
          )}
          <ListEditor
            items={value.faqs}
            onChange={(items) => onChange({ ...value, faqs: items })}
            addLabel="Add FAQ"
            emptyText="No FAQs yet. Add the questions callers ask most, with the business's own answers."
            fields={[
              { key: "question", label: "Question", required: true, full: true },
              { key: "answer", label: "Answer", required: true, full: true, multiline: true },
            ]}
          />
        </Section>
        <Section title="Policies">
          <div className="owner-form-grid">
            {POLICIES.map(([key, label]) => (
              <Field key={key} label={label} full>
                <Textarea value={value.policies[key] || ""} onChange={(e) => onChange({ ...value, policies: { ...value.policies, [key]: e.target.value } })} />
              </Field>
            ))}
          </div>
        </Section>
        <Section title="Notes">
          <div className="owner-form-grid">
            <Field label="Extra communication instructions" full>
              <Textarea value={value.instructions} onChange={set("instructions")} placeholder="For example, always confirm the caller's name before ending the call." />
            </Field>
            <Field label={`${termFor(terminology, "appointment")} booking notes`} full>
              <Textarea value={value.bookingNotes} onChange={set("bookingNotes")} placeholder="For example, new customers need a 60 minute slot." />
            </Field>
          </div>
        </Section>
      </details>
    </>
  );
}
