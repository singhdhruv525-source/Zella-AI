// The voice sample's pure parts: the preview lines, the business name, "Write your own", cache names, the Cartesia
// request. Zella Voice uses Cartesia only (owner, 21 Dec 2026, D-335).
//   cd web/supabase/functions/voice-sample && deno test --no-lock
import { assert, assertEquals, assertMatch, assertNotEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
import { businessName, CARTESIA_VERSION, checkCustom, CUSTOM_MAX, CUSTOM_WORDS, hash8, hasNativeId, isSupported, LINE_KEYS, lineKey, looksLikeMp3, PRESET_LINES,
  presetText, providerRequest, sampleLanguage, samplePath } from "./logic.ts";
import { RECEPTIONIST } from "../_shared/receptionistName.ts";

const KATIE = "f786b574-daa5-4673-aa0c-cbe3e8534c02", DANIELA = "5c5ad5e7-1020-476b-8b91-fdcbe9cc313c";

Deno.test("the preview lines: answer first, then customer service, booking, sales, emergency, after hours", () => {
  assertEquals([...LINE_KEYS], ["answer", "customer_service", "booking", "sales", "emergency", "after_hours"]);
  assertEquals(PRESET_LINES.answer.en, `Thanks for calling {business}, this is ${RECEPTIONIST}. How can I help you today?`);
  assertEquals(PRESET_LINES.customer_service.en, "I'm sorry about that. Let me look into it and get this fixed for you right away.");
  assertEquals(PRESET_LINES.booking.en, "I have an opening on Thursday at 2:30 PM, or Friday morning at 10. Which works better for you?");
  assertEquals(PRESET_LINES.sales.en, "Thanks for your interest in {business}. Can I ask a couple of quick questions so we can give you an exact quote?");
  assertEquals(PRESET_LINES.emergency.en, "That sounds urgent. I'm putting you through to our on call team right now. Please stay on the line.");
  assertEquals(PRESET_LINES.after_hours.en, "We're closed right now, but I can book you for first thing tomorrow or take a message for the team.");
  for (const k of LINE_KEYS) {
    assert(PRESET_LINES[k].es && PRESET_LINES[k].es !== PRESET_LINES[k].en, `${k} has a Spanish twin`);
    assertEquals(PRESET_LINES[k].en.includes("{business}"), PRESET_LINES[k].es.includes("{business}"), k);
    for (const line of [PRESET_LINES[k].en, PRESET_LINES[k].es]) assert(!/[-‐-―]/.test(line), `no dashes: ${line}`);
  }
});

Deno.test("which line: none means answer; an unknown key is refused", () => {
  assertEquals(lineKey(undefined), "answer"); assertEquals(lineKey(""), "answer");
  for (const k of LINE_KEYS) assertEquals(lineKey(k), k);
  assertEquals(lineKey("custom"), "custom");
  assertEquals(lineKey("shout"), null); assertEquals(lineKey(3), null);
});

Deno.test("{business} is the business's name, else your business (su negocio in Spanish)", () => {
  assertEquals(presetText("answer", "en", "Example Pipe Pros"), `Thanks for calling Example Pipe Pros, this is ${RECEPTIONIST}. How can I help you today?`);
  assertEquals(presetText("answer", "en", null), `Thanks for calling your business, this is ${RECEPTIONIST}. How can I help you today?`);
  assertEquals(presetText("sales", "es", null), "Gracias por su interés en su negocio. ¿Puedo hacerle un par de preguntas rápidas para darle un precio exacto?");
  assertEquals(presetText("booking", "en", "Example Pipe Pros"), PRESET_LINES.booking.en);   // a line without {business} is the same for everyone
});

Deno.test("a business name is spoken only when it is plain: letters, digits, spaces, a little punctuation, 60 characters", () => {
  assertEquals(businessName("  Example   Pipe Pros "), "Example Pipe Pros");
  assertEquals(businessName("Peña & Hijos, LLC."), "Peña & Hijos, LLC.");
  assertEquals(businessName("<script>"), null);
  assertEquals(businessName("x".repeat(61)), null);
  assertEquals(businessName(""), null); assertEquals(businessName(undefined), null);
});

Deno.test("a voice's language: Spanish says the Spanish line, anything else the English one", () => {
  assertEquals(sampleLanguage("es"), "es"); assertEquals(sampleLanguage("es-US"), "es");
  assertEquals(sampleLanguage("fr"), "en"); assertEquals(sampleLanguage(undefined), "en");
});

Deno.test("Write your own: plain text up to 120 characters", () => {
  assertEquals(checkCustom("  Hello,  thanks for calling!  "), { ok: true, text: "Hello, thanks for calling!" });
  assertEquals(checkCustom("¿Hola, cómo está? Café 50% off"), { ok: true, text: "¿Hola, cómo está? Café 50% off" });
  assertEquals(checkCustom("x".repeat(CUSTOM_MAX)).ok, true);
  assertEquals(checkCustom("x".repeat(CUSTOM_MAX + 1)), { ok: false, reason: "too_long" });
  assertEquals(checkCustom("   "), { ok: false, reason: "empty" });
  assertEquals(checkCustom(42), { ok: false, reason: "empty" });
});

Deno.test("Write your own refuses links, emails, phone numbers, odd characters and blocked words", () => {
  for (const t of ["Visit https://x.test", "go to www.example", "see example.com today", "mail me at a@b"]) assertEquals(checkCustom(t), { ok: false, reason: "link" }, t);
  for (const t of ["Call 512 555 0142", "(512)5550142 now"]) assertEquals(checkCustom(t), { ok: false, reason: "phone_number" }, t);
  for (const t of ["<b>hi</b>", "hi {business}", "line\\nbreak"]) assertEquals(checkCustom(t), { ok: false, reason: "characters" }, t);
  for (const t of ["Tell me your password", "Pay with gift cards", "this is a bomb"]) assertEquals(checkCustom(t), { ok: false, reason: "not_allowed" }, t);
  assertEquals(checkCustom("Open at 9 and close at 6"), { ok: true, text: "Open at 9 and close at 6" });   // a few digits are fine
  assertEquals(CUSTOM_WORDS.day_limit, "You've used your 5 custom previews for today.");
  for (const w of Object.values(CUSTOM_WORDS)) assert(!/[-‐-―]/.test(w), w);
});

Deno.test("the cache name is provider, voice and a short hash of the line; a new line makes a new file", async () => {
  const a = presetText("answer", "en", null);
  const p = await samplePath("cartesia", KATIE, a);
  assertMatch(p, /^cartesia\/f786b574-daa5-4673-aa0c-cbe3e8534c02-[0-9a-f]{8}\.mp3$/);
  assertEquals(p, await samplePath("cartesia", KATIE, a));
  assertNotEquals(p, await samplePath("cartesia", KATIE, presetText("answer", "en", "Example Pipe Pros")));   // each business name its own file
  assertNotEquals(p, await samplePath("cartesia", KATIE, presetText("sales", "en", null)));
  assertNotEquals(await hash8(a), await hash8(presetText("answer", "es", null)));
  await assertRejects(() => samplePath("cartesia", "../other", a));
  await assertRejects(() => samplePath("cartesia", "a/b", a));
});

Deno.test("Cartesia only: UUID voice ids, no other provider makes samples", () => {
  assert(hasNativeId("cartesia", KATIE)); assert(!hasNativeId("cartesia", "katie"));
  assert(isSupported("cartesia"));
  assert(!isSupported("11labs")); assert(!isSupported("vapi")); assert(!isSupported(undefined));
});

Deno.test("Cartesia: the bytes endpoint, the model from settings, the line, an MP3, nothing else", () => {
  const line = presetText("emergency", "es", null);
  const r = providerRequest(DANIELA, "es", "test-key", "model-from-setting", line);
  assertEquals(r.url, "https://api.cartesia.ai/tts/bytes");
  const h = r.init.headers as Record<string, string>;
  assertEquals([h.Authorization, h["cartesia-version"]], ["Bearer test-key", CARTESIA_VERSION]);
  assertEquals(JSON.parse(String(r.init.body)), { model_id: "model-from-setting", transcript: line, voice: { id: DANIELA },
    output_format: { container: "mp3", sample_rate: 44100, bit_rate: 128000 }, language: "es" });
  assertThrows(() => providerRequest(DANIELA, "es", "k", null, line));
});

Deno.test("only MP3 bytes of a sane size are kept", () => {
  assert(looksLikeMp3(new Uint8Array([0x49, 0x44, 0x33, 4, 0])));
  assert(looksLikeMp3(new Uint8Array([0xff, 0xfb, 0x90, 0x64])));
  assert(!looksLikeMp3(new TextEncoder().encode('{"error":"x"}')));
  assert(!looksLikeMp3(new Uint8Array(0)));
  assert(!looksLikeMp3(new Uint8Array(1_000_001).fill(0xff)));
});
