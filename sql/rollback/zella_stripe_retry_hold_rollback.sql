-- Zella Voice: undo sql/zella_stripe_retry_hold.sql exactly. Its three replaced functions come back from zella_function_archive
-- (the versions it was applied over). No tables, columns or new functions. Refuses, changing nothing:
--   ROLLBACK_DRIFT            a function is neither that file's version nor the one before it
--   ROLLBACK_ARCHIVE_MISSING  that file's version is installed but its archived original is gone or changed
-- Run it before sql/rollback/zella_stripe_cancel_with_schedule_rollback.sql. Read committed only, under the zella_schema_change and
-- zella_billing_chain locks. Safe to run twice. Verify: tests/stripe_retry_hold/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
do $$
declare s text; v_live text; a record; m constant text := 'zella_stripe_retry_hold';
  known constant jsonb := '{
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["1bf2d3758a2a53914e1b2029f950609a", "4c48ef1b713513ce1af656df17f78822"],
    "public.zella_stripe_cancel_check(billing_events,jsonb)": ["fbfb923606af688cbaf3ff1582901a51", "ce2b447493bf52e2618ed6b7e24d9723"],
    "public.zella_stripe_cancel_resume(uuid)": ["ca7e63cc254cf3b16f022ce09859fbf4", "d74e4559878b70835ee6fa118da41755"]
  }';
begin
  -- everything is checked first, so a refusal changes nothing
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    v_live := md5(pg_get_functiondef(s::regprocedure));
    if v_live = known -> s ->> 1 then
      select definition, definition_md5 into a from public.zella_function_archive where migration = m and signature = s;
      if not found or a.definition_md5 is distinct from known -> s ->> 0 or md5(a.definition) is distinct from known -> s ->> 0 then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing or changed', s;
      end if;
    elsif v_live <> known -> s ->> 0 then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', s, v_live;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      select definition, definition_md5 into a from public.zella_function_archive where migration = m and signature = s;
      execute a.definition;
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = m;
end $$;
commit;
