-- Zella Voice: undo sql/zella_admin_business_limits.sql exactly (#169 rebuild R5): zella_plan_limit_state goes back to
-- sql/zella_extra_number_capacity.sql's version from the archive, and zella_admin_business_limits,
-- zella_plan_limit_state_read and the index number_orders_business_open_idx are dropped. No row is touched (DB-4).
-- Deploy the previous owner-provision-business first or after: business_detail reports the limits as not available and
-- the page says "Not known". A function that is neither that file's version nor the one it replaced stops it
-- (ROLLBACK_DRIFT) and nothing changes; so does a missing one (never recreated). The archived text runs only when it is
-- exactly the paired original (its stored md5 and the md5 of its text): a missing archive row stops it with
-- ROLLBACK_ARCHIVE_MISSING, any other archived text with ROLLBACK_DRIFT. Safe to run twice. Read committed only, under the zella_schema_change lock.
-- Verify: tests/admin_business_limits/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; d text; a record;
  known constant jsonb := '{
    "public.zella_plan_limit_state(uuid)": ["c7049449cbf85097b4f79cf5530d8c99", "a93c7738fe21e599efff25dc025a303c"]
  }';
  owned constant jsonb := '{
    "public.zella_plan_limit_state_read(uuid)": "e80cfe9581eee045222df9dde85e76a8",
    "public.zella_admin_business_limits(uuid,uuid)": "5729ee75dc28b9720279bc1d6b4349ba"
  }';
begin
  for s in select jsonb_object_keys(known) loop
    -- a missing function is never recreated
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not a version zella_admin_business_limits.sql knows', s; end if;
    if d = known -> s ->> 1 then
      -- the archived text runs only when it is exactly the paired original: its stored md5 and the md5 of its text
      select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_admin_business_limits' and signature = s;
      if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing', s; end if;
      if a.definition_md5 is distinct from known -> s ->> 0 or md5(a.definition) is distinct from known -> s ->> 0 then
        raise exception 'ROLLBACK_DRIFT: the archived % is not % (stored %, text %)', s, known -> s ->> 0, a.definition_md5, md5(a.definition);
      end if;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_admin_business_limits.sql made', s;
    end if;
  end loop;
  -- the members' read first (it calls the internal one), then the two new functions
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_admin_business_limits' and signature = s;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not restore exactly', s; end if;
  end loop;
  drop function if exists public.zella_admin_business_limits(uuid, uuid);
  drop function if exists public.zella_plan_limit_state_read(uuid);
  drop index if exists public.number_orders_business_open_idx;
  delete from public.zella_function_archive where migration = 'zella_admin_business_limits';
end $$;
commit;
