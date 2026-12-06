-- Rollback of sql/zella_merge_keeps_opt_out.sql: exact. zella_merge_customers goes back to the definition that file found
-- (from zella_function_archive). Opt-out rows a merge carried meanwhile stay: they are the business's consent records.
-- After it, a merge can again leave an opted-out customer contactable (the gap that file closed).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless the function and its archived original are exactly that file's
-- (applied) or the function is exactly what it found with no archive row (already rolled back). Checks the result.
-- Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  s constant text := 'public.zella_merge_customers(uuid,uuid,uuid)';
  v_from constant text := '08ab5747bb24046eb2e7af03bd623a72';
  v_to constant text := 'b108b0a1bea295dc5033f532a48de83c';
  cur text; a record;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', s; end if;
  cur := md5(pg_get_functiondef(s::regprocedure));
  select * into a from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out' and signature = s;
  if cur = v_from and a.definition is null then return; end if;   -- already rolled back
  if not (cur = v_to and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from) then
    raise exception 'ROLLBACK_DRIFT: % or its archived original is not what zella_merge_keeps_opt_out.sql made or found. Nothing was changed.', s;
  end if;
  execute a.definition;
  delete from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out';
  if md5(pg_get_functiondef(s::regprocedure)) <> v_from then raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', s; end if;
end $$;
commit;
