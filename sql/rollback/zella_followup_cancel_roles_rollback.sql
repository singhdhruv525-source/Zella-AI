-- Exact rollback of sql/zella_followup_cancel_roles.sql: zella_cancel_followup_task goes back to the version before it, from the
-- archive. With it any member, viewers included, can cancel a follow-up again (a security rule is undone: DB-4). Safe to run twice.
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
    "public.zella_cancel_followup_task(uuid)": [
        "b10d95d9c62a1e4e7228adb621ffe3c9",
        "dd345e12fe2554e01d73399134285be9"
    ]
  }';   -- the version before, that file's
  made constant jsonb := '{}';
begin
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
    select string_agg(p.oid::regprocedure::text, ', ') into v_users from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prosrc like '%' || substring(s from 'public\.(\w+)') || '%' and p.proname not in ('zella_cancel_followup_task');
    if v_users is not null then raise exception 'ROLLBACK_DRIFT: % use(s) %; roll that back first', v_users, s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := case when to_regprocedure(s) is not null then md5(pg_get_functiondef(s::regprocedure)) end;
    if d is null or not (known -> s ? d) then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    continue when md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0;
    select definition into d from public.zella_function_archive where migration = 'zella_followup_cancel_roles' and signature = s;
    if d is null or md5(d) <> known -> s ->> 0 then raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', s; end if;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not come back as it was', s; end if;
  end loop;
  for s in select jsonb_object_keys(made) loop execute 'drop function if exists ' || s; end loop;
  delete from public.zella_function_archive where migration = 'zella_followup_cancel_roles';
end $$;
commit;
