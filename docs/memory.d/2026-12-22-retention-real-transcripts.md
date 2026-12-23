# 22 Dec 2026: the retention run took markers for transcripts

- **Fault (confirmed on a copy of production):** a call without a kept transcript holds a marker ("Not kept. ...").
  `zella_retention_candidates` listed it, `zella_recording_calls_trg` wrote the marker back, and one run took the same oldest
  1000 calls 50 times: 50,000 removals recorded, none made, and a real transcript of 100 days stayed. Production was not
  affected: `retention_purge_enabled` is off.
- **Fix:** `sql/zella_retention_real_transcripts.sql`, built, **not applied**. Apply it before that switch is turned on.
- **Rule:** the markers are known in one place, `zella_transcript_kept`. A new marker text must be added there;
  `tests/retention_real_transcripts/run.sh` reads the texts from the functions that write them and turns red otherwise.
- **Lesson:** a job that repeats "take what is due, until nothing is" needs its own way forward (start after the last row
  taken). It can't trust that its update makes a row no longer due: a trigger may write the value back.
- **Seen, not changed:** the admin's and the CRM's "has transcript" is also true for a marker, and the spot check may pick
  such a call.
