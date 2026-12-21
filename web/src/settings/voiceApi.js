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
// extra: { line } (a preview line, see voicePreview.js) or { line: "custom", text } (your own words, 5 a day). A
// function that doesn't know `line` yet plays its usual sample. Its refusal of a sixth custom preview comes back as
// { ok: false, error: "custom_limit" }.
export async function loadVoiceSample(voiceId, extra = {}) {
  const answer = await supabase.functions.invoke("voice-sample", { body: { voice_id: voiceId, ...extra } });
  if (answer.error && extra.line === "custom") {
    let detail = null;
    try { detail = await answer.error.context?.json?.(); } catch { detail = null; }
    if (detail?.error === "custom_limit" || detail?.error === "rate_limited") return { data: { ok: false, error: "custom_limit" }, error: null };
  }
  return answer;
}
