# 21 Dec 2026: production copies get production's admin-set voice configuration (tests/lib/build_live.sh)

- `sql/zella_cartesia_only_voices.sql` was applied in production (log 20261221095502). Its guard needs production's
  values from before it (voice_tts_provider "11labs", voice_tts_model "eleven_v4_turbo", voice_tts_voice_id "burt",
  voice_cartesia_model "sonic-3", the 21-entry voice_tts_choices, md5 e3f64edf…), which the admin set and no migration
  makes. Without them, adding the file to sql/MANIFEST would break build_live, live_check and every zlive-based suite.
- `sql/live/production_settings.sql` (moved from tests/release_rehearsal/) holds those values. build_live runs it just
  before zella_cartesia_only_voices in the MANIFEST replay, or at the end while the file is pending; never for a state
  built --until an earlier file. A key a migration already changed is kept and reported. It is part of the template
  fingerprint (tests/lib/name_claim.sh), so a change rebuilds the templates. The release rehearsal reads the build's own
  log line instead of seeding a second time (a second seed after the file would try to put the old list back).
- Configuration only, read from production read only; never customer data.
