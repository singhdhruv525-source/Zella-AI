// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { PhoneField } from "../formFields";
import { useId } from "react";
import { Icon } from "../BusinessUI";
import { VoiceSelect } from "../settings/VoiceSelect";
import { defaultVoiceName, languagesOf, unusedVoiceNote, voiceLabel } from "../settings/voiceChoices";
import { CheckGrid, Field, ListEditor, Section } from "./fields";
import { CAPABILITIES, ESCALATION_TRIGGERS, LANGUAGES, PERSONALITIES, POLICIES, TRANSFER_TYPES } from "./options";
import { termFor } from "./setupData";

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
    <Field label="Voice" full bare labelId={labelId} hint={note ?? (chosen ? `${voiceLabel(chosen)}. The owner can change it later in Settings.` : "Voices in the chosen language are listed first. Press play to hear a sample. The owner can change it later in Settings.")}>
      <VoiceSelect value={value.voiceId} onChange={(e) => onChange({ ...value, voiceId: e.target.value })} choices={choices}
        languages={languagesOf(value.language)} defaultName={defaultName} defaultId={data.default_voice_id} labelledBy={labelId} />
    </Field>
  );
}

export function ReceptionistStep({ value, onChange, terminology, showErrors, faqPrompts = [], voice }) {
  const set = (key) => (event) => onChange({ ...value, [key]: event.target.value });
  const asked = new Set(value.faqs.map((f) => f.question.trim().toLowerCase()));
  const prompts = faqPrompts.filter((q) => !asked.has(q.toLowerCase()));

  return (
    <>
      <Section title="Identity and voice" description="How the AI receptionist introduces itself and speaks.">
        <div className="owner-form-grid">
          <Field label="AI receptionist name"><input value={value.name} onChange={set("name")} /></Field>
          <Field label="Language" hint="Within the business's plan. Voices in a newly chosen language appear once this step is saved.">
            <select value={value.language} onChange={set("language")}>
              {LANGUAGES.map(([code, label]) => <option key={code} value={code}>{label}</option>)}
            </select>
          </Field>
          <VoiceField value={value} onChange={onChange} voice={voice} />
          <Field label="Greeting" full hint="The first thing callers hear. Say the business's name and that callers are speaking with its Zella Voice AI receptionist.">
            <textarea value={value.greeting} onChange={set("greeting")} placeholder="Thanks for calling Sunshine Dental Clinic. You're speaking with the Zella Voice AI receptionist. How can I help?" />
          </Field>
        </div>
        <div className="wiz-choice-row">
          {PERSONALITIES.map(([key, label, description]) => (
            <button
              type="button"
              key={key}
              className={`wiz-choice ${value.personality === key ? "selected" : ""}`}
              onClick={() => onChange({ ...value, personality: key })}
            >
              <strong>{label}</strong>
              <span>{description}</span>
            </button>
          ))}
        </div>
        <Field label="Extra communication instructions" full>
          <textarea value={value.instructions} onChange={set("instructions")} placeholder="For example, always confirm the caller's name before ending the call." />
        </Field>
      </Section>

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
              <textarea
                value={value.policies[key] || ""}
                onChange={(e) => onChange({ ...value, policies: { ...value.policies, [key]: e.target.value } })}
              />
            </Field>
          ))}
        </div>
      </Section>

      <Section title="What the AI receptionist can do">
        <CheckGrid options={CAPABILITIES} values={value.capabilities} onChange={(capabilities) => onChange({ ...value, capabilities })} />
        <Field label={`${termFor(terminology, "appointment")} booking notes`} full>
          <textarea value={value.bookingNotes} onChange={set("bookingNotes")} placeholder="For example, new patients need a 60 minute slot." />
        </Field>
      </Section>

      <Section title="When to hand over to a person">
        <CheckGrid
          options={ESCALATION_TRIGGERS}
          values={value.escalation.triggers}
          onChange={(triggers) => onChange({ ...value, escalation: { ...value.escalation, triggers } })}
        />
        <div className="owner-form-grid wiz-gap-top">
          <Field label="Transfer to">
            <select
              value={value.escalation.transferTo.type}
              onChange={(e) => onChange({ ...value, escalation: { ...value.escalation, transferTo: { ...value.escalation.transferTo, type: e.target.value } } })}
            >
              {TRANSFER_TYPES.map(([key, label]) => <option key={key} value={key}>{label}</option>)}
            </select>
          </Field>
          <Field label="Name">
            <input
              value={value.escalation.transferTo.name}
              onChange={(e) => onChange({ ...value, escalation: { ...value.escalation, transferTo: { ...value.escalation.transferTo, name: e.target.value } } })}
            />
          </Field>
          <Field label="Transfer phone number" full bare>
            <PhoneField
              value={value.escalation.transferTo.phone}
              showErrors={showErrors}
              label="Transfer phone number"
              onChange={(phone) => onChange({ ...value, escalation: { ...value.escalation, transferTo: { ...value.escalation.transferTo, phone } } })}
            />
          </Field>
        </div>
      </Section>

      <Section title="Things the AI receptionist must never say or do" description="One per line.">
        <textarea
          className="wiz-textarea"
          value={value.restrictions}
          onChange={set("restrictions")}
          placeholder={"Never give medical advice\nNever promise a same day appointment"}
        />
      </Section>
    </>
  );
}
