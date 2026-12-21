# 21 Dec 2026: Cartesia-only voices applied, voice-sample v5 released (owner approved)

**Database:** `zella_cartesia_only_voices` (#918; migration log 20261221095502), after the owner saved the Cartesia key
in Vapi's dashboard. Production's voice values were checked read only before, and equal the file's guard (11labs,
eleven_v4_turbo, burt, sonic-3, the 21-entry list; 0 business voices). After: `voice_tts_provider` cartesia, the default
voice Katie, the approved list the six Cartesia voices (Katie, Kiefer, Jacqueline, Blake; Daniela, Pedro), and the
`zella_voice_cartesia_only` triggers on `platform_settings` and `business_voice`. All public functions equal an isolated
copy (2,003, `d71fe8a0`). Fingerprint 256 groups, 7,869 items, lines `93333534`, equal to the build (since #923,
build_live seeds production's pre-file voice values).

**Edge function:** `voice-sample` v5, deployed by the owner from `625749e7c`. Checked against that commit by its distinctive
content (Cartesia only, the custom line limits, the new preview lines, the Cartesia request), not byte for byte: the tool
returned it inline. Deno 42 passed, 0 failed.

**Not changed:** `owner-provision-business` stays v34 (option b; #918's edge changes there are cosmetic ElevenLabs removals
and go with v35). No test call was made: with `assistant_sync_url` empty, `dedicated_receptionist_live` and `calls_live`
off, no Vapi assistant picks up the new default yet. **Open item:** the first real voice test comes with the receptionist
sync, as its own owner-approved step.
