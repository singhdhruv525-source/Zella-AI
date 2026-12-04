// deno test --no-lock web/supabase/functions/owner-provision-business/setup_sync_test.ts   (no network)
import { assertEquals } from "jsr:@std/assert@1";
import { VOICE_REASONS, planLanguagesMessage, sameLine, toE164, voiceFitsLanguage, wizardVoice } from "./setup_sync.ts";

// The transfer and fallback rule is zella_setup_transfer_patch and zella_setup_fallback_patch (sql/zella_setup_saves.sql);
// its cases, ported from here, are in tests/setup_saves/run.sh. toE164 and sameLine stay here (request checks, finish).
Deno.test("E.164 from what people type; one line or two", () => {
  assertEquals(toE164("(555) 210-3000"), "+15552103000");
  assertEquals(toE164("1 555 210 3000"), "+15552103000");
  assertEquals(toE164("+44 20 7946 0000"), "+442079460000");
  assertEquals(toE164("+0123456789"), null);
  assertEquals(toE164("0123456789"), null);
  assertEquals(toE164(""), null);
  assertEquals(sameLine("(555) 210-3000", "+15552103000"), true);
  assertEquals(sameLine("(555) 210-3000", "+15552103001"), false);
  assertEquals(sameLine("", ""), false);
});

Deno.test("wizard voice: kept when the request has none, changed only when it differs, checked", () => {
  assertEquals(wizardVoice("marissa", {}), { voiceId: "marissa", changed: false });
  assertEquals(wizardVoice(undefined, {}), { voiceId: "", changed: false });
  assertEquals(wizardVoice("marissa", { voiceId: "marissa" }), { voiceId: "marissa", changed: false });
  assertEquals(wizardVoice("marissa", { voiceId: "f786b574-daa5-4673-aa0c-cbe3e8534c02" }), { voiceId: "f786b574-daa5-4673-aa0c-cbe3e8534c02", changed: true });
  assertEquals(wizardVoice("marissa", { voiceId: "" }), { voiceId: "", changed: true });   // back to the platform default
  assertEquals(wizardVoice(null, { voiceId: null }), { voiceId: "", changed: false });
  assertEquals(wizardVoice(null, { voiceId: "bad voice!" }), { error: "Pick a voice from the list." });
  assertEquals(wizardVoice(null, { voiceId: 42 }), { error: "Pick a voice from the list." });
  assertEquals(VOICE_REASONS.UNKNOWN_VOICE, "Pick a voice from the list.");
});

Deno.test("languages outside the plan: the admin is told why, with no dashes (sql/zella_admin_languages.sql)", () => {
  assertEquals(planLanguagesMessage({ source: "business_plan", allowance: 1, plan_languages: ["en"], spanish_allowed: false }),
    "This plan includes 1 language. Move the business to a plan with Spanish first.");
  assertEquals(planLanguagesMessage({ source: "subscription_plan", allowance: 1, plan_languages: null, spanish_allowed: false }),
    "This plan includes 1 language. Move the business to a plan with Spanish first.");
  assertEquals(planLanguagesMessage({ allowance: 1, plan_languages: ["es"], spanish_allowed: true }),
    "This plan includes Spanish only. Move the business to a plan with English first.");
  assertEquals(planLanguagesMessage({ allowance: 2, plan_languages: ["en", "es"], spanish_allowed: true }),
    "This plan includes 2 languages (English and Spanish). Choose languages within it, or move the business to a bigger plan first.");
  assertEquals(planLanguagesMessage(null), "These languages aren't in the business's plan. Change the plan first.");
  assertEquals(VOICE_REASONS.VOICE_LANGUAGE.includes("languages chosen"), true);
  for (const m of [planLanguagesMessage({ allowance: 3, spanish_allowed: false }), VOICE_REASONS.VOICE_LANGUAGE]) assertEquals(/[-–—]/.test(m), false);
});

Deno.test("a wizard voice must speak the language chosen in the same save (checked before anything is saved)", () => {
  assertEquals(voiceFitsLanguage({ language: "es" }, "en-US"), false);
  assertEquals(voiceFitsLanguage({ language: "es" }, "en-US+es-US"), true);
  assertEquals(voiceFitsLanguage({ language: "en" }, "es-US"), false);
  assertEquals(voiceFitsLanguage({ language: "en-GB" }, "en-US"), true);
  assertEquals(voiceFitsLanguage({}, "es-US"), true);   // multilingual (ElevenLabs): always
  assertEquals(voiceFitsLanguage(null, "en-US"), true);
});

// #167 4794912735: an unchanged voice is not sent at all, so a save never writes back the voice it read before an
// explicit voice choice committed in between (the database's merge keeps the stored one)
Deno.test("voice_config carries voice_id only when the voice changed", async () => {
  const { voiceConfigOf } = await import("./setup_sync.ts");
  assertEquals(voiceConfigOf("Hi", "en-US", { voiceId: "marissa", changed: false }), { greeting: "Hi", language: "en-US" });
  assertEquals(voiceConfigOf("Hi", "en-US", { voiceId: "f786b574-daa5-4673-aa0c-cbe3e8534c02", changed: true }), { greeting: "Hi", language: "en-US", voice_id: "f786b574-daa5-4673-aa0c-cbe3e8534c02" });
  assertEquals(voiceConfigOf("Hi", "en-US", { voiceId: "", changed: true }), { greeting: "Hi", language: "en-US", voice_id: null });   // back to the default
});
