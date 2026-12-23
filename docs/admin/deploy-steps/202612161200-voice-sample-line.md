## The voice sample says the owner's new line (owner, 16 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`web/supabase/functions/voice-sample/logic.ts`: every sample now says "Hi, I'm Zella Voice, your AI receptionist. How
can I help you today?" (Spanish: "Hola, soy Zella Voice, su recepcionista de IA. ¿En qué puedo ayudarle hoy?"). No
database change. Samples are kept by line, so the old ones are no longer used.

1. Before (read only): `select value from public.platform_settings where key = 'voice_samples_live';` gives `true`
   (16 Dec 2026). If it is false, a voice with no new sample says "Sample not available yet" until it is switched on.
2. Deploy `voice-sample` (its own approval) and check the deployed version equals the reviewed source.
3. Check: in Settings > Voice, press play on one Cartesia voice; it says the new line (this makes one sample with the
   provider, a small charge, the first time only).
4. Rollback if needed: redeploy the previous `voice-sample`; the old samples are still stored and play again.
