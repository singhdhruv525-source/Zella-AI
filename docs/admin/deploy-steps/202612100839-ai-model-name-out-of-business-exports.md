## AI model name out of business exports (owner decision D-96, 5 Dec 2026)

`sql/zella_export_no_model.sql` changes only what a whole business export carries: `call_insights.model`,
`assistant_deliveries.problems` and `agent_config_versions.sync_error` are left out (`zella_export_platform_only`).
It needs `sql/zella_business_export.sql` (applied) and is independent of every other file pending on `main`; it can go
before or after `sql/zella_business_staff_notes.sql` (that file changes `zella_export_tables()`, this one
`zella_export_rows`). **It must be applied before `sql/zella_erase_customer_export_copies.sql` (pull request #692, not
merged yet)**, which changes `zella_export_rows` again: #692 accepts production's version or this file's, while this
file accepts only production's and refuses #692's (`VERSION_MISMATCH`). For the same reason #692's rollback runs before
this file's, which refuses #692's version (`ROLLBACK_DRIFT`). Two approvals (`NN-4`): one for the file (steps 1 and 2),
and one for the `business-export` deploy (step 3):

1. Before: no export is running or paused with copies (`select count(*) from public.business_export_jobs j where
   j.status = 'running' or (j.status = 'approved' and (j.progress <> '{}' or exists (select 1 from
   public.business_export_tables t where t.job_id = j.id)));` is 0), so one export is never written half with the old
   rule and half with the new. The file checks this itself under a lock on the export jobs and refuses with
   `EXPORT_RUNNING` otherwise. And no export the old exporter made can still be downloaded (`select count(*) from
   public.business_export_jobs where status = 'ready' and expires_at > now() - interval '10 minutes';` is 0; each
   expires 7 days after it was made; a download signs its links for the time its export had left when it read it, so
   a link signed in the last moments can outlast the export by as long as that call took, at most 400 seconds): the file
   refuses with `EXPORT_READY` until 10 minutes after the last expiry, so after it nothing made under the old rule is
   downloadable (CodeAnt on #283). Plan the apply for a day with no ready export left, or wait.
2. Apply at read committed. Verify: `select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure));`
   is `c35c7bc3e6fccea14805b970a03dd3b1`, and `select public.zella_export_platform_only('call_insights');` is `{model}`.
   Then record it in `sql/MANIFEST` and `docs/SCHEMA_STATUS.md`.
3. Then, with its own approval, deploy the `business-export` edge function from this pull request: its manifest's
   `left_out` now also names the platform only columns (the AI model name, `call_insights.model`; the receptionist's
   delivery diagnostics, `assistant_deliveries.problems` and `agent_config_versions.sync_error`; and any column named
   for an AI model or provider). Deploy it only after step 2, so a manifest never names a column the database still
   exports. Rolling back the file (step 4) means deploying the earlier `business-export` first.
4. Rollback if needed: `sql/rollback/zella_export_no_model_rollback.sql` (restores production's exporter from
   `zella_function_archive`, md5 `4adac74824a52691f0c50d87b4109dbb`, only when the archive row is that version whole:
   `ROLLBACK_DRIFT` otherwise, `ROLLBACK_ARCHIVE_MISSING` without it). Like the file, it refuses with `EXPORT_RUNNING`
   while an export is running or paused with copies. Run it after #692's rollback, when #692 is applied, and before
   `sql/rollback/zella_business_export_rollback.sql`, which refuses a changed exporter (`ROLLBACK_DRIFT`).
