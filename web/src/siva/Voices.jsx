// The receptionist's voice: the same carousel as Create Business and sign up (settings/VoiceSelect; owner, 16 and 24 Dec 2026). The card in the middle is
// the choice, the Zella Voice default first; a play button gives a sample and never chooses.
import "../settings/settings.css";
import { VoiceSelect } from "../settings/VoiceSelect";
import { defaultVoiceName } from "../settings/voiceChoices";

export function Voices({ voice, value, onChange, disabled, businessId, labelledBy }) {
  const choices = voice?.choices ?? [], gone = value && !choices.some((c) => c.id === value);
  if (!choices.length) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No voices to choose from yet. Zella Voice adds them.</p>;
  return (
    <div className="zs tw:min-w-0">
      <VoiceSelect value={value ?? ""} onChange={(e) => onChange(e.target.value || null)} choices={choices} languages={voice.languages} defaultName={defaultVoiceName(voice)} defaultId={voice.default_voice_id}
        disabled={disabled} labelledBy={labelledBy} businessId={businessId} />
      {gone && <p className="tw:m-0 tw:pt-2 tw:text-sm tw:text-destructive">The saved voice isn't offered any more. Choose another one.</p>}
    </div>
  );
}
