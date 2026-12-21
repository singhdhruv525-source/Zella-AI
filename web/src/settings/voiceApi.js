import { supabase } from "../supabase";
import { sampleRequest, voiceError } from "./voiceChoices";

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
// spoken). A refusal of a sixth custom preview comes back as { ok: false, error: "custom_limit" }.
export async function loadVoiceSample(voiceId, options = {}) {
  const answer = await supabase.functions.invoke("voice-sample", { body: sampleRequest(voiceId, options) });
  if (answer.error && options.line === "custom") {
    let detail = null;
    try { detail = await answer.error.context?.json?.(); } catch { detail = null; }
    if (detail?.error === "custom_limit" || detail?.error === "rate_limited") return { data: { ok: false, error: "custom_limit" }, error: null };
  }
  return answer;
}
