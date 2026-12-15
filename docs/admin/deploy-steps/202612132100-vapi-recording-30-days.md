## No own copy of recordings; Vapi's copy deleted when the recording period passes (owner, 13 Dec 2026, D-291)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Applied through the Supabase connection, only after the owner's approval of that exact batch.
Apply after `sql/zella_retention_30_days.sql` (its deploy steps: `202612131950-retention-30-days.md`).

`sql/zella_vapi_recording_30_days.sql` adds `zella_recording_period_days(business)`, the one place a business's
recording period is decided (the call_recordings policy, 30 days; the plan's `recording_retention_days` in the price
list, Apex 90 and Custom 365; 365 with the `recording_storage_1_year` add-on), and `zella_recording_past_period`. With
them: `zella_retention_candidates` lists a recording for removal only past its business's period; the daily job
(`zella_retention_auto_run`) queues a call's deletion at Vapi once it is past that period with no recording link left
here, no longer after both the recording and the transcript periods (our transcript keeps its own 90 days); and
`calls_view` and `zella_get_call_recording` no longer offer a recording past its period. No row is written. Legal hold
still wins; `vapi_deletion_live` and `retention_purge_enabled` stay off, so nothing is purged or sent. No edge
function deploy is needed.

1. Before (read only): how many recordings there are, and how many each business's period would make due once deletion
   is switched on (recording is off, so 0 is expected):
   `select count(*) filter (where recording_url is not null), count(*) filter (where recording_url is not null and coalesce(ended_at, created_at) < now() - interval '30 days') from public.calls;`
2. Apply at read committed. Verify:
   `select md5(prosrc) from pg_proc where oid in ('public.zella_retention_candidates(text,timestamp with time zone)'::regprocedure, 'public.zella_retention_auto_run()'::regprocedure, 'public.zella_get_call_recording(uuid)'::regprocedure) order by oid::regprocedure::text;`
   gives `a2341f7b659aa908bec6d0cce6d6bfb1`, `0c394263bae5701206d9a3c31f77b312`, `729da95407656d0cd3715b64aa7884f7`;
   `select md5(pg_get_viewdef('public.calls_view'::regclass));` is `f4639c304f716753d0a565daad66e4fa`; and
   `select public.zella_recording_period_days(null);` is `30`. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612132100-zella_vapi_recording_30_days.txt`, refresh `sql/live/production.fingerprint`
   read only.
3. Rollback if needed: `sql/rollback/zella_vapi_recording_30_days_rollback.sql` restores the three functions and
   `calls_view` exactly (the view from the text the file kept, with its grants and options) and drops the two new
   functions; deletions already queued at Vapi stay queued. It refuses (`ROLLBACK_DRIFT`) if a definition changed since.
   Run it before `sql/rollback/zella_retention_30_days_rollback.sql`.
