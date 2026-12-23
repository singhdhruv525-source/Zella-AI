# Cartesia voices only (D-335; 21 Dec 2026)

**Needs the owner's approval of this exact change at deploy** (NN-3, NN-4): it changes the voice every business without a
voice of its own uses on calls, from "Burt" (an ElevenLabs voice through Vapi) to "Katie" (Cartesia).

Before applying:
1. **Vapi needs its own Cartesia key.** Calls reach Cartesia through Vapi, the voice provider, and Vapi uses the Cartesia
   key saved in the Vapi dashboard (Provider keys), not the `CARTESIA_API_KEY` edge function secret (that one is only for
   the voice samples in the picker; see the header of `sql/zella_cartesia_voices.sql`). The owner saves the Cartesia key in
   Vapi's dashboard first, never in chat or code. Without it, calls with a Cartesia voice fail.
2. Check production still has the values this file was written for (it refuses with `VERSION_MISMATCH` otherwise):
   `select key, value from public.platform_settings where key in ('voice_tts_provider','voice_tts_model','voice_tts_voice_id','voice_cartesia_model');`
   gives "11labs", "eleven_v4_turbo", "burt", "sonic-3"; `select count(*) from public.business_voice where provider <> 'cartesia';` is 0.

Apply:
3. Apply `sql/zella_cartesia_only_voices.sql` at read committed.
4. Deploy `voice-sample` (Cartesia only; the preview lines and Write your own) and `owner-provision-business` (the Providers
   checks no longer ask ElevenLabs) in the same window.
5. Check: `select public.zella_voice_choices();` lists Katie, Kiefer, Jacqueline, Blake, Daniela and Pedro only, and
   `select value from public.platform_settings where key = 'voice_tts_voice_id';` is Katie's id.
6. **One test call** (with the owner's approval of that call, NN-3) to a test business with no voice of its own: the
   receptionist answers in Katie's voice. If it fails, roll back.

Notes:
- Changing the default records an M24 notice to each owner without a voice of their own ("Burt" to "Katie"); while
  `email_live` is off it is recorded, not sent.
- The `ELEVENLABS_API_KEY` edge function secret, if one was ever added, is no longer read and can be removed by the owner.

Rollback: `sql/rollback/zella_cartesia_only_voices_rollback.sql` (exact; `ROLLBACK_DRIFT` if the settings changed since),
then the previous voice-sample and owner-provision-business.
