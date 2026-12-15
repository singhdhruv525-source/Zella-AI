-- Rollback of sql/zella_scheduler_health_fix.sql: puts zella_admin_scheduler_health() back exactly as archived (the
-- slipped version, md5 1cda0f9a...), when that file archived one. When the file changed nothing (the function was
-- already the tested version), nothing changes here either. Refuses (ROLLBACK_DRIFT) and changes nothing if the
-- function is neither version. No archive row means the file archived nothing (the function was already the tested
-- version) or this rollback already ran, as in every rollback here that reads zella_function_archive: the file writes
-- the row in the same transaction as its change, and deploy step 2 checks the row is there (count 1) right after the
-- apply. A row deleted by hand after that can't be told apart from an earlier rollback, so it is never deleted by hand.
-- No business row is touched (DB-4). Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; m text;
  s constant text := 'public.zella_admin_scheduler_health()';
  c_slipped constant text := '1cda0f9aa2e5e4718f5874f39ccfe583';
  c_tested constant text := 'd48abcf888e7fcc35e387969d1891c11';
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  m := md5(pg_get_functiondef(s::regprocedure));
  if m not in (c_slipped, c_tested) then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s; end if;
  select a.definition into d from public.zella_function_archive a
   where a.migration = 'zella_scheduler_health_fix' and a.signature = s and a.definition_md5 = c_slipped;
  if m = c_tested and d is not null then
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> c_slipped then raise exception 'ROLLBACK_DRIFT: % came out different', s; end if;
  end if;
  delete from public.zella_function_archive where migration = 'zella_scheduler_health_fix';
end $$;

commit;
