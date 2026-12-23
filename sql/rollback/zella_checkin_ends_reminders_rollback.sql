-- Exact rollback of sql/zella_checkin_ends_reminders.sql: both functions go back to the versions before it, from the archive.
-- Reminders already cancelled stay cancelled. Refuses (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE) when something changed since. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare s text; d text; v_users text;
  known constant jsonb := '{
    "public.zella_appointment_after()": [
        "f92499b1f61c7e85860a79a680116abc",
        "f82790b91ca458fd2c799fd0d900a62b"
    ],
    "public.zella_claim_reminders(integer,text)": [
        "8d7677bcc94527403006067512e9ecf8",
        "b7a18ec7aa54dc9803efa4ba07ca1bb6"
    ]
  }';   -- the version before, that file's
  made constant jsonb := '{}';
begin
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
    select string_agg(p.oid::regprocedure::text, ', ') into v_users from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prosrc like '%' || substring(s from 'public\.(\w+)') || '%' and p.proname not in ('zella_appointment_after', 'zella_claim_reminders');
    if v_users is not null then raise exception 'ROLLBACK_DRIFT: % use(s) %; roll that back first', v_users, s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := case when to_regprocedure(s) is not null then md5(pg_get_functiondef(s::regprocedure)) end;
    if d is null or not (known -> s ? d) then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    continue when md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0;
    select definition into d from public.zella_function_archive where migration = 'zella_checkin_ends_reminders' and signature = s;
    if d is null or md5(d) <> known -> s ->> 0 then raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', s; end if;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not come back as it was', s; end if;
  end loop;
  for s in select jsonb_object_keys(made) loop execute 'drop function if exists ' || s; end loop;
  delete from public.zella_function_archive where migration = 'zella_checkin_ends_reminders';
end $$;
commit;
