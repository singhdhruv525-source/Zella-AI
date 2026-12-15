-- Zella Voice: puts back the tested text of zella_admin_scheduler_health() after a copying slip (15 Dec 2026).
-- Before: sql/zella_business_clock.sql was applied to production on 15 Dec 2026 (migration log 20261215152054) through
-- the Supabase connection, which needs the file's text sent by hand. One slip went in: the 'intent_only' line of
-- zella_admin_scheduler_health() reads "jsonb_each(v_jobs) e(k, v)" where the file has "jsonb_each(v_intents) e(k, v)".
-- Live md5 1cda0f9aa2e5e4718f5874f39ccfe583, tested md5 d48abcf888e7fcc35e387969d1891c11. Proved the only difference:
-- the stored migration text with that one substring put back hashes exactly as main's file. Effect: jsonb_each on an
-- array raises, so the admin Scheduler health view fails; and sql/rollback/zella_business_clock_rollback.sql refuses
-- (ROLLBACK_DRIFT) until this is fixed.
-- After: the function is exactly zella_business_clock.sql's (md5 d48abcf8...). One exact text change, made on the live
-- definition (nothing retyped). The function must be the slipped version or already the tested one, otherwise
-- VERSION_MISMATCH and nothing changes. The slipped version is archived in zella_function_archive for the exact rollback.
-- Already the tested version (as on an isolated copy built from the files): nothing changes and nothing is archived.
-- Safe to run twice. Who: no grant change (create or replace keeps them). Admin read only; nothing is sent (NN-3).
-- Needs the owner's approval before production (NN-4). Rollback: sql/rollback/zella_scheduler_health_fix_rollback.sql.
-- Tests: tests/scheduler_health_fix/run.sh. Verify:
--   select md5(pg_get_functiondef('public.zella_admin_scheduler_health()'::regprocedure));   -- d48abcf888e7fcc35e387969d1891c11
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; n integer;
  s constant text := 'public.zella_admin_scheduler_health()';
  c_slipped constant text := '1cda0f9aa2e5e4718f5874f39ccfe583';
  c_tested constant text := 'd48abcf888e7fcc35e387969d1891c11';
  c_old constant text := 'jsonb_each(v_jobs) e(k, v)';
  c_new constant text := 'jsonb_each(v_intents) e(k, v)';
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = c_tested then return; end if;   -- already the tested version
  if md5(d) <> c_slipped then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', s; end if;
  n := (length(d) - length(replace(d, c_old, ''))) / length(c_old);
  if n <> 1 then raise exception 'VERSION_MISMATCH: % has % slips, not 1', s, n; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_scheduler_health_fix', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, c_old, c_new);
  if md5(pg_get_functiondef(s::regprocedure)) <> c_tested then raise exception 'VERSION_MISMATCH: % came out different', s; end if;
end $$;

commit;
