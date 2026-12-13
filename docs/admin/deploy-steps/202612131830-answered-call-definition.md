## One shared definition of an answered call (D-286, 13 Dec 2026)

`sql/zella_call_answered.sql` adds the server only `zella_call_answered` and `zella_call_answered_min_seconds`, and
changes one line of `zella_admin_industry_summary` (the admin Overview's "Answered today") to count with them. It needs
only applied files (`sql/zella_admin_industry_reads.sql`, applied 9 Dec 2026); no other pending file changes
`zella_admin_industry_summary`. No table, row or grant of a table changes; no edge function, workflow or web deploy is
needed (the web app already shows `calls_today`). One approval (`NN-4`, `DEC-1`):

1. Before (read only, the backup): save the output of
   `select pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure);` and check that
   `select md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure));` is
   `771fb8fa8101544c0bf7605a1ceef6a0` and that
   `select count(*) from pg_proc where proname in ('zella_call_answered', 'zella_call_answered_min_seconds');` is 0.
   The file checks both itself and refuses with `VERSION_MISMATCH` otherwise, changing nothing.
2. Apply the file at read committed, as one transaction (`psql -X -v ON_ERROR_STOP=1 -f sql/zella_call_answered.sql`,
   or the SQL editor with the whole file).
3. Verify (read only):
   - `select md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure));` is
     `9a11c9cf9c599090202f26db35045383`;
   - `select md5(pg_get_functiondef('public.zella_call_answered(text,text,timestamptz,integer,text,boolean,text,integer)'::regprocedure));`
     is `166a8edd96ba46c47a85069c5c11abde`, and for `public.zella_call_answered_min_seconds()` it is
     `33fc6ea91e3e2f18768a590f3c3c9088`;
   - `select has_function_privilege('authenticated', 'public.zella_call_answered_min_seconds()', 'execute');` is false;
   - a harmless real read: open the admin Overview as a platform admin; "Answered today" loads. For the record, how
     many of today's calls each rule counts (counts only, no personal data):
     `select count(*) filter (where answered_at is not null or ai_handled) as old_rule, count(*) filter (where public.zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, metadata ->> 'ended_reason', public.zella_call_answered_min_seconds())) as new_rule from public.calls where direction = 'inbound' and created_at >= date_trunc('day', now());`
4. Record it: append `zella_call_answered` to `sql/MANIFEST`, refresh `sql/live/production.fingerprint` read only,
   move the row of `docs/schema-status.d/202612131830-zella_call_answered.md` into `docs/SCHEMA_STATUS.md` as applied,
   and remove `docs/admin/deploy-order.d/202612131830-zella_call_answered.txt`.
5. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_call_answered_rollback.sql ...` puts the applied summary
   back byte for byte (it checks md5 `771fb8fa8101544c0bf7605a1ceef6a0` itself) and drops both functions. It refuses
   (`ROLLBACK_DRIFT`, nothing changed) if the summary or either function has changed, or while another function calls
   them. No data to restore.
