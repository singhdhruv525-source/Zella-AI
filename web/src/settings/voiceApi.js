import { supabase } from "../supabase";
import { sampleRefusal, sampleRequest, voiceError } from "./voiceChoices";

// The voice and the approved list for one business (zella_business_voice_get), for Settings > Voice and the admin wizard
export async function loadVoice(businessId) {
  const { data, error } = await supabase.rpc("zella_business_voice_get", { p_business_id: businessId });
  if (error) throw new Error(voiceError(error));
  // no answer is an error, never an empty list with the default chosen
  if (!data || !Array.isArray(data.choices)) throw new Error("The voices couldn't be loaded. Please try again.");
  return data;
}

// A short sample of an approved voice (the voice-sample edge function): { ok, url } or { ok: false, state: "not_available" }.
// options: line (a preview line key, "answer" when left out, or "custom" with text, 5 a day) and businessId (its name is
// spoken). A limit comes back in words of its own: { ok: false, error: "custom_limit" } (the sixth custom preview of the
// day), "custom_minute" (one custom preview a minute) or "too_many" (the per person and per voice sample limits).
export async function loadVoiceSample(voiceId, options = {}) {
  const answer = await supabase.functions.invoke("voice-sample", { body: sampleRequest(voiceId, options) });
  if (answer.error) {
    let detail = null;
    try { detail = await answer.error.context?.json?.(); } catch { detail = null; }
    const kind = sampleRefusal(detail);
    if (kind) return { data: { ok: false, error: kind }, error: null };
  }
  return answer;
}
