# Deploy steps: retention removes real transcripts only (`sql/zella_retention_real_transcripts.sql`)

Each step needs the owner's approval for that step (NN-4). Applying it removes nothing.

1. **When:** any time, but before `retention_purge_enabled` is turned on. It doesn't depend on another pending file.
2. **Check first (read only):** `md5(pg_get_functiondef(...))` is production's version this file was written against:
   `zella_retention_candidates(text,timestamptz)` `ff113528f6cb3638216e8d9ccad55f26`, `zella_retention_auto_run()`
   `28be9e3396fbe993c2925160a9424db5`. Otherwise the file refuses with VERSION_MISMATCH and changes nothing.
3. **Apply** `sql/zella_retention_real_transcripts.sql`. No job has to be stopped and no table is locked.
4. **Check after (read only):** the two are `676e0ec9566fd3d43cebcd5d8158819a` and `6c517b8953125620b79408d9ec584854`, and
   `zella_transcript_kept(text)` is `8be27c5a02e34453ada4e10d1bef6d28`. The dry run in Settings, Data and privacy counts only
   calls that still hold words.

**Rollback:** `sql/rollback/zella_retention_real_transcripts_rollback.sql` puts both functions back exactly and drops the new
one (ROLLBACK_DRIFT if one changed since). The fault returns with it, so keep `retention_purge_enabled` off then.
