-- Zella Voice: undo sql/zella_number_release_expiry.sql exactly (#169 rebuild R3): removes the job
-- zella_number_release_expiry and drops zella_number_release_expire_due. Every order and audit row is kept (requests it
-- closed stay cancelled). A function that isn't this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe
-- to run twice, also without pg_cron. zella_number_orders_list goes back to sql/zella_number_order_approvers.sql's version
-- from the archive (ROLLBACK_ARCHIVE_MISSING / ROLLBACK_DRIFT as below). Read committed only, under the zella_schema_change lock.
-- Verify: tests/number_release_expiry/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f constant text := 'public.zella_number_release_expire_due(integer)';
begin
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> '86d7349530b0f99dfb574e39e2bef1cf' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_number_release_expiry.sql installed', f;
  end if;
end $$;
-- zella_number_orders_list back to sql/zella_number_order_approvers.sql's version: the archived text runs only when it is
-- exactly the paired original (its stored md5 and the md5 of its text); a missing archive row stops it with
-- ROLLBACK_ARCHIVE_MISSING, any other text with ROLLBACK_DRIFT; a missing or other function is never recreated or replaced.
do $$
declare s constant text := 'public.zella_number_orders_list(uuid,integer)';
  v_from constant text := 'c25a1977dc4dad1a8457a033e24baa96';
  v_to constant text := '6c634bd1c8fd92df3b647317ce0a022e';
  h text; a record;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if h = v_to then
    select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_number_release_expiry' and signature = s;
    if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % of zella_number_release_expiry is missing', s; end if;
    if a.definition_md5 is distinct from v_from or md5(a.definition) is distinct from v_from then
      raise exception 'ROLLBACK_DRIFT: the archived % is not % (stored %, text %)', s, v_from, a.definition_md5, md5(a.definition);
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(s::regprocedure)) <> v_from then raise exception 'ROLLBACK_DRIFT: % did not restore exactly', s; end if;
  elsif h <> v_from then
    raise exception 'ROLLBACK_DRIFT: % is not a version this file installed or replaced (md5 %)', s, h;
  end if;
  delete from public.zella_function_archive where migration = 'zella_number_release_expiry' and signature = s;
end $$;
do $$ begin
  if to_regnamespace('cron') is not null then
    if exists (select 1 from cron.job where jobname = 'zella_number_release_expiry') then
      perform cron.unschedule('zella_number_release_expiry');
    end if;
  end if;
end $$;
drop function if exists public.zella_number_release_expire_due(integer);
commit;
