// Zella Voice - the voice sample's pure parts (logic_test.ts): the lines a sample can say, where a sample is cached, and
// the one text to speech request. Zella Voice uses Cartesia only (owner, 21 Dec 2026, D-335); ElevenLabs is gone.
//
// Request format, read from Cartesia's own SDK (not called anywhere in tests):
//   Cartesia   @cartesia/cartesia-js 5.2.0, resources/tts: POST https://api.cartesia.ai/tts/bytes, Authorization
//              Bearer <key>, header cartesia-version 2026-08-14, body TTSGenerateParams { model_id, transcript,
//              voice: { id }, output_format: MP3OutputFormat { container "mp3", sample_rate, bit_rate }, language }.
// It has not been tried against the real service from here; the first press after deploy is the first real call.

import { RECEPTIONIST } from "../_shared/receptionistName.ts";

// The preview lines (owner, 21 Dec 2026: like Cartesia's own preview menu; "answer" first, then customer service, sales
// and the rest). One English line and its Spanish twin each. {business} becomes the business's name when the person
// has one, otherwise "your business". Changing a line changes its cache file names.
export const LINE_KEYS = ["answer", "customer_service", "booking", "sales", "emergency", "after_hours"] as const;
export type LineKey = typeof LINE_KEYS[number] | "custom";
export const PRESET_LINES: Record<typeof LINE_KEYS[number], { en: string; es: string }> = {
  answer: {
    en: `Thanks for calling {business}, this is ${RECEPTIONIST}. How can I help you today?`,
    es: `Gracias por llamar a {business}, habla ${RECEPTIONIST}. ¿En qué puedo ayudarle hoy?`,
  },
  customer_service: {
    en: "I'm sorry about that. Let me look into it and get this fixed for you right away.",
    es: "Lamento mucho lo sucedido. Déjeme revisarlo y lo resolvemos de inmediato.",
  },
  booking: {
    en: "I have an opening on Thursday at 2:30 PM, or Friday morning at 10. Which works better for you?",
    es: "Tengo un espacio el jueves a las 2:30 de la tarde, o el viernes a las 10 de la mañana. ¿Cuál le queda mejor?",
  },
  sales: {
    en: "Thanks for your interest in {business}. Can I ask a couple of quick questions so we can give you an exact quote?",
    es: "Gracias por su interés en {business}. ¿Puedo hacerle un par de preguntas rápidas para darle un precio exacto?",
  },
  emergency: {
    en: "That sounds urgent. I'm putting you through to our on call team right now. Please stay on the line.",
    es: "Eso suena urgente. Le comunico ahora mismo con nuestro equipo de guardia. Por favor, no cuelgue.",
  },
  after_hours: {
    en: "We're closed right now, but I can book you for first thing tomorrow or take a message for the team.",
    es: "En este momento estamos cerrados, pero puedo agendarle a primera hora mañana o tomar un mensaje para el equipo.",
  },
};
export type SampleLanguage = "en" | "es";
export const DEFAULT_BUSINESS = { en: "your business", es: "su negocio" } as const;

// A voice's language as the approved list gives it ("es", "en"); anything else (or none) says the English line
export function sampleLanguage(language: unknown): SampleLanguage {
  const base = String(language ?? "").split("-")[0].toLowerCase();
  return base === "es" ? "es" : "en";
}

export const lineKey = (value: unknown): LineKey | null =>
  value === undefined || value === null || value === "" ? "answer"
    : value === "custom" || (LINE_KEYS as readonly unknown[]).includes(value) ? value as LineKey : null;

// A business name safe to speak: letters (any language), digits, spaces and a little punctuation, at most 60 characters
export function businessName(name: unknown): string | null {
  if (typeof name !== "string") return null;
  const n = name.replace(/\s+/g, " ").trim();
  return n && n.length <= 60 && /^[\p{L}\p{N} &'.,-]+$/u.test(n) ? n : null;
}

// The text a preset says, for this language and business
export function presetText(key: typeof LINE_KEYS[number], language: SampleLanguage, business: string | null): string {
  return PRESET_LINES[key][language].replaceAll("{business}", business ?? DEFAULT_BUSINESS[language]);
}

// "Write your own" (owner, 21 Dec 2026: yes, with limits). Plain text only, at most 120 characters; no links, no phone
// numbers, nothing from the small blocklist. Answers the cleaned text or the reason it is refused.
export const CUSTOM_MAX = 120;
const BLOCKLIST = /\b(fuck\w*|shit\w*|bitch\w*|cunt\w*|nigg\w*|fag\w*|retard\w*|kill (yourself|you)|bomb|terroris\w*|password|social security|credit card number|wire (the )?money|gift cards?)\b/i;
export type CustomCheck = { ok: true; text: string } | { ok: false; reason: "empty" | "too_long" | "link" | "phone_number" | "characters" | "not_allowed" };
export function checkCustom(value: unknown): CustomCheck {
  if (typeof value !== "string") return { ok: false, reason: "empty" };
  const text = value.replace(/\s+/g, " ").trim();
  if (!text) return { ok: false, reason: "empty" };
  if (text.length > CUSTOM_MAX) return { ok: false, reason: "too_long" };
  if (/(https?:|www\.|@|\b[a-z0-9-]+\.(com|net|org|io|co|us|info|biz|app|ai|me|ly|xyz)\b)/i.test(text)) return { ok: false, reason: "link" };
  if ((text.match(/\d/g) ?? []).length >= 7) return { ok: false, reason: "phone_number" };
  if (!/^[\p{L}\p{N} .,!?¿¡'"’:;()&%$-]+$/u.test(text)) return { ok: false, reason: "characters" };
  if (BLOCKLIST.test(text)) return { ok: false, reason: "not_allowed" };
  return { ok: true, text };
}
export const CUSTOM_WORDS: Record<string, string> = {
  empty: "Type a line for the voice to say.",
  too_long: "Keep it to 120 characters or fewer.",
  link: "Leave out links and email addresses.",
  phone_number: "Leave out phone numbers.",
  characters: "Use plain words and simple punctuation only.",
  not_allowed: "That line can't be used. Try another.",
  day_limit: "You've used your 5 custom previews for today.",
  minute_limit: "One custom preview a minute. Try again in a moment.",
};

// Voice ids as the approved list holds them (Cartesia UUIDs). Nothing that could leave the folder.
export const VOICE_ID = /^[A-Za-z0-9_-]{1,64}$/;
export const SUPPORTED = ["cartesia"] as const;
export type Provider = typeof SUPPORTED[number];
export const isSupported = (provider: unknown): provider is Provider => SUPPORTED.includes(provider as Provider);

// Cartesia's voice ids are UUIDs. Keep in step with canSample in web/src/settings/voiceChoices.js.
export function hasNativeId(_provider: Provider, voiceId: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(voiceId);
}

export async function hash8(text: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return [...digest.slice(0, 4)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// <provider>/<voice_id>-<hash of the line>.mp3 in the private voice-samples bucket: each line is made once per voice
// (and business name); a custom line is cached by its hash, never stored as text
export async function samplePath(provider: Provider, voiceId: string, text: string): Promise<string> {
  if (!VOICE_ID.test(voiceId)) throw new Error("bad voice id");
  return `${provider}/${voiceId}-${await hash8(text)}.mp3`;
}

export const CARTESIA_VERSION = "2026-08-14";
export type ProviderRequest = { url: string; init: RequestInit };

// The one request for a sample: Cartesia, with the model from voice_cartesia_model (required)
export function providerRequest(voiceId: string, language: SampleLanguage, key: string, model: string | null, transcript: string): ProviderRequest {
  if (!model) throw new Error("no model");
  return {
    url: "https://api.cartesia.ai/tts/bytes",
    init: {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "audio/mpeg", Authorization: `Bearer ${key}`, "cartesia-version": CARTESIA_VERSION },
      body: JSON.stringify({ model_id: model, transcript, voice: { id: voiceId }, output_format: { container: "mp3", sample_rate: 44100, bit_rate: 128000 }, language }),
    },
  };
}

export const MAX_SAMPLE_BYTES = 1_000_000;
// MP3 bytes start with an ID3 tag or a frame sync; anything else (an error page, JSON) is not stored
export function looksLikeMp3(bytes: Uint8Array): boolean {
  if (bytes.length < 4 || bytes.length > MAX_SAMPLE_BYTES) return false;
  if (bytes[0] === 0x49 && bytes[1] === 0x44 && bytes[2] === 0x33) return true;   // "ID3"
  return bytes[0] === 0xff && (bytes[1] & 0xe0) === 0xe0;
}

// Someone signing up may hear samples only while sign-up is open (self_signup_live on, "available") and their own
// application is still open (not approved, live, declined, refunded or abandoned): zella_signup_open_states.
export const SIGNUP_OPEN_STATES = ["started", "consented", "business_saved", "teach_saved", "receptionist_saved", "plan_chosen",
  "reviewed", "paid", "checklist_done", "submitted", "changes_requested"];
export function signupMayListen(status: unknown): boolean {
  if (!status || typeof status !== "object") return false;
  const s = status as { available?: unknown; application?: { status?: unknown } | null };
  return s.available === true && !!s.application && typeof s.application === "object"
    && SIGNUP_OPEN_STATES.includes(String(s.application.status));
}
