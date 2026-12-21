import { supabase } from "../supabase";
import { voiceError } from "./voiceChoices";

// The voice and the approved list for one business (zella_business_voice_get), for Settings > Voice and the admin wizard
export async function loadVoice(businessId) {
  const { data, error } = await supabase.rpc("zella_business_voice_get", { p_business_id: businessId });
  if (error) throw new Error(voiceError(error));
  // no answer is an error, never an empty list with the default chosen
  if (!data || !Array.isArray(data.choices)) throw new Error("The voices couldn't be loaded. Please try again.");
  return data;
}

// A short sample of an approved voice (the voice-sample edge function): { ok, url } or { ok: false, state: "not_available" }.
// options: line (a preview line key, "answer" when left out, or "custom" with text) and businessId (its name is spoken)
export async function loadVoiceSample(voiceId, options = {}) {
  const body = { voice_id: voiceId };
  if (options.line) body.line = options.line;
  if (options.line === "custom") body.text = options.text ?? "";
  if (options.businessId) body.business_id = options.businessId;
  return supabase.functions.invoke("voice-sample", { body });
}
