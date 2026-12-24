import { useEffect, useId, useRef } from "react";
import { supabase } from "../supabase";
import { useAsync, useForm } from "./SettingsKit";
import { PanelCard, PanelLoad, PanelNote, PanelSaveBar } from "@/components/zv/SettingsParts.jsx";
import { VoiceSelect } from "./VoiceSelect";
import { loadVoice } from "./voiceApi";
import { defaultVoiceName, unusedVoiceNote, voiceError, voiceLabel } from "./voiceChoices";

// The receptionist's voice for one business: Zella Voice's default, or one of the voices the platform approved
// (Cartesia only, D-335). Read and saved with zella_business_voice_get / _save (sql/zella_business_voice.sql,
// sql/zella_cartesia_voices.sql): owners, admins and managers of the business, or a Zella Voice admin, can change it;
// the server checks the voice is on the approved list. The admin create business wizard uses the same carousel; its
// play buttons ask the voice-sample function for a short sample.

function Editor({ businessId, data }) {
  const labelId = useId();
  const form = useForm({ voice: data.voice_id ?? "" });
  // read again (after a language save) the saved voice may have changed on the server: it becomes the saved value,
  // and a voice chosen here but not saved yet stays chosen and unsaved, so leaving still warns (UX-5)
  const savedVoice = data.voice_id ?? "";
  const seen = useRef(savedVoice);
  useEffect(() => {
    if (seen.current === savedVoice) return;
    seen.current = savedVoice;
    const typed = form.dirty ? form.values.voice : savedVoice;
    form.rebase({ voice: savedVoice });
    if (typed !== savedVoice) form.setValues({ voice: typed });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [savedVoice]);
  const choices = data.choices ?? [];
  const find = (id) => choices.find((c) => c.id === id);
  const defaultName = defaultVoiceName(data);
  const chosen = find(form.values.voice);
  const note = unusedVoiceNote(chosen, data.provider);

  async function save() {
    await form.save(async (values) => {
      const { data: next, error } = await supabase.rpc("zella_business_voice_save", { p_business_id: businessId, p_voice_id: values.voice || null });
      if (error) throw new Error(voiceError(error));
      return { voice: next?.voice_id ?? "" };
    }, "Saved. It's used the next time the AI receptionist's settings are sent to the phone line.");
  }

  return (
    <PanelCard title="Voice" sub="How the AI receptionist sounds on calls. Choose from the voices Zella Voice has approved, and press play to hear one.">
      {/* the carousel keeps its own look, which reads the settings tokens (zs) */}
      <div className="zs tw:flex tw:min-w-0 tw:flex-col tw:gap-2">
        <span id={labelId} className="tw:text-sm tw:font-medium tw:text-foreground">Voice</span>
        <VoiceSelect showProvider value={form.values.voice} disabled={!data.can_edit} onChange={form.set("voice")} choices={choices} defaultName={defaultName}
          defaultId={data.default_voice_id} labelledBy={labelId} businessId={businessId} />
        <span className="tw:text-sm tw:text-muted-foreground">{chosen ? voiceLabel(chosen) : form.values.voice ? "The saved voice isn't offered any more. Choose one to replace it."
          : data.unfit_voice_id && !form.values.voice ? `The saved voice doesn't speak this business's languages, so calls use Zella Voice's default${defaultName ? `, ${defaultName}` : ""}. Choose one to replace it.` : defaultName ? `Zella Voice's default is ${defaultName}.` : "Zella Voice's default voice isn't chosen yet."}</span>
      </div>
      {note && <PanelNote tone="warn">{note}</PanelNote>}
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Samples say one short line in the voice. A saved voice is used once the phone line's settings are updated with it; to hear it on a call, call the business's Zella Voice number.</p>
      {data.can_edit ? <PanelSaveBar form={form} onSave={save} /> : <PanelNote>You can see the voice but not change it. In the business app an owner or admin can change it; Zella Voice admins need permission to set up AI.</PanelNote>}
    </PanelCard>
  );
}

// reload: a number that changes when the list should be read again (a language save); the editor stays mounted, so
// an unsaved choice isn't lost (CodeAnt on #816)
export function VoicePanel({ businessId, reload = 0 }) {
  const state = useAsync(() => loadVoice(businessId), [businessId]);
  const refetch = state.reload;
  const asked = useRef(reload);
  useEffect(() => { if (asked.current !== reload) { asked.current = reload; refetch(); } }, [reload, refetch]);
  return <PanelLoad state={state} title="Voice" what="The voice">{(data) => <Editor businessId={businessId} data={data} />}</PanelLoad>;
}
