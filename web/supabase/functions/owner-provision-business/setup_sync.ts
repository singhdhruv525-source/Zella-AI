// Makes the setup wizard's answers reach what the AI receptionist actually reads (docs/SETUP_FIELD_TRACE_2026-11-05.md).
// Pure checks here (setup_sync_test.ts); the transfer and fallback rule and the live sync are in the database
// (sql/zella_setup_saves.sql: zella_setup_transfer_patch, zella_setup_fallback_patch, zella_setup_live_sync).
//
// D4 transfer number. Transfers read escalation_rules.transfer_number (or transfer_to.phone). Setup also collects a
//    "call transfer number" (Phone & integrations) and the owner's phone, which nothing used. The number to use, first
//    that is set: the receptionist step's transfer phone, the integrations step's transfer number, then - for
//    "Business owner" - the owner's phone. A number the admin set in call routing (not from setup) is never replaced.

// The rule itself is zella_setup_transfer_patch (sql/zella_setup_saves.sql), run by zella_setup_live_sync after a save.

// REQ-BIL-34 fallback number. Calls go there whenever the AI can't take them (paused, unavailable, minutes used up).
// Saved in E.164 so it can be dialled as written; US numbers typed with 10 or 11 digits are converted.
export function toE164(v: unknown): string | null {
  if (typeof v !== "string" || !v.trim()) return null;
  const raw = v.trim(), digits = raw.replace(/\D/g, "");
  if (raw.startsWith("+")) return /^[1-9][0-9]{7,14}$/.test(digits) ? `+${digits}` : null;
  if (/^[2-9][0-9]{9}$/.test(digits)) return `+1${digits}`;
  if (/^1[2-9][0-9]{9}$/.test(digits)) return `+${digits}`;
  return null;
}

// The fallback number from setup reaches the receptionist's rules through zella_setup_fallback_patch (sql/zella_setup_saves.sql).

// The fallback must ring a person, not the line that already forwards into Zella Voice (that would loop).
export function sameLine(a: unknown, b: unknown): boolean {
  const x = toE164(a), y = toE164(b);
  return !!x && x === y;
}

// The receptionist's voice chosen in the create business wizard (sql/zella_cartesia_voices.sql). Kept in
// voice_config.voice_id; it becomes the business_voice row through zella_setup_voice_apply only when the wizard's choice
// changes, so saving the step again never undoes a voice the owner picked later in Settings. "" = the platform default.
export const VOICE_ID_RE = /^[A-Za-z0-9_-]{2,64}$/;
export function wizardVoice(saved: unknown, input: Record<string, unknown>): { voiceId: string; changed: boolean } | { error: string } {
  const before = typeof saved === "string" ? saved.trim() : "";
  if (!("voiceId" in input)) return { voiceId: before, changed: false };
  const raw = input.voiceId;
  if (raw !== null && raw !== undefined && typeof raw !== "string") return { error: "Pick a voice from the list." };
  const voiceId = typeof raw === "string" ? raw.trim() : "";
  if (voiceId && !VOICE_ID_RE.test(voiceId)) return { error: "Pick a voice from the list." };
  return { voiceId, changed: voiceId !== before };
}

// zella_setup_voice_apply's refusals, in words for the admin
export const VOICE_REASONS: Record<string, string> = {
  NOT_ALLOWED: "You need permission to manage businesses to choose the voice.",
  NOT_FOUND: "This business no longer exists.",
  UNKNOWN_VOICE: "Pick a voice from the list.",
  MISSING: "Choosing the voice here needs the latest Zella Voice update. Leave it on the default for now.",
  VOICE_LANGUAGE: "That voice doesn't speak the languages chosen for this receptionist. Pick a voice in one of them, or keep the default.",
};

// sql/zella_admin_languages.sql: a voice fits the wizard's language choice when it has no language (multilingual) or its
// language is one of the choice's (en-US: en; es-US: es; en-US+es-US: both). Checked before anything is saved, so a
// refused voice never leaves a new language behind.
const WIZARD_FAMILIES: Record<string, string[]> = { "en-US": ["en"], "es-US": ["es"], "en-US+es-US": ["en", "es"] };
export function voiceFitsLanguage(choice: { language?: unknown } | null | undefined, wizardLanguage: string): boolean {
  const lang = typeof choice?.language === "string" ? choice.language.trim().toLowerCase().split("-")[0] : "";
  if (!lang) return true;
  return (WIZARD_FAMILIES[wizardLanguage] ?? ["en"]).includes(lang);
}

// sql/zella_admin_languages.sql: the plan decides the receptionist's languages. zella_language_plan_info's answer (no
// prices) in words for the admin, when a choice is outside it. Kept in step with web/src/business/languagePlan.js.
export type LanguagePlan = { source?: string; plan?: string | null; allowance?: number | null; plan_languages?: string[] | null; spanish_allowed?: boolean };
const LANGUAGE_NAMES: Record<string, string> = { en: "English", es: "Spanish" };
export function planLanguagesMessage(plan: LanguagePlan | null | undefined): string {
  const n = typeof plan?.allowance === "number" ? plan.allowance : null;
  const named = Array.isArray(plan?.plan_languages) ? plan!.plan_languages!.map((l) => LANGUAGE_NAMES[l] ?? l) : null;
  if (n === 1 && named && named[0] === "Spanish") return "This plan includes Spanish only. Move the business to a plan with English first.";
  if (n === 1) return "This plan includes 1 language. Move the business to a plan with Spanish first.";
  if (n !== null && plan?.spanish_allowed === false) return `This plan includes ${n} languages, without Spanish. Move the business to a plan with Spanish first.`;
  if (n !== null) return `This plan includes ${n} languages${named ? ` (${named.join(" and ")})` : ""}. Choose languages within it, or move the business to a bigger plan first.`;
  return "These languages aren't in the business's plan. Change the plan first.";
}

// The receptionist's voice_config for a setup save: the voice only when it changed (null: back to the platform default),
// so an unchanged save never writes back a voice it read before another save chose one (#167 4794912735)
export function voiceConfigOf(greeting: string, language: string, voice: { voiceId: string; changed: boolean }): Record<string, string | null> {
  return { greeting, language, ...(voice.changed ? { voice_id: voice.voiceId || null } : {}) };
}
