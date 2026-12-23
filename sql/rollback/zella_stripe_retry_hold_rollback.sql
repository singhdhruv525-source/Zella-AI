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
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["ad2e878111212bb6b6cb344d98aea900", "d4f0058bd7d79070309a254d47420a46"],
    "public.zella_stripe_cancel_check(billing_events,jsonb)": ["4bf22a3f909ae2514a9969057d8fd1f4", "a4a52b8a54cabb9c9194bf9d109a7d81"],
    "public.zella_stripe_cancel_resume(uuid)": ["6fe83167a97c7e0495a7f1a5f86e58ad", "f5ade67ff3b50d4bc0385c9def3cab40"]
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
