-- Exact rollback of sql/zella_ledgers_append_only.sql: its four triggers and their function are dropped; no row changes. Refuses
-- (ROLLBACK_DRIFT) when the function or a trigger of that name isn't that file's. Read committed only, safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$ begin
  if exists (select 1 from pg_trigger g where g.tgname in ('zella_append_only', 'zella_append_only_all') and not g.tgisinternal
               and (g.tgfoid is distinct from to_regprocedure('public.zella_append_only_trg()')::oid or g.tgrelid not in ('public.usage_records'::regclass, 'public.money_ledger'::regclass))) then
    raise exception 'ROLLBACK_DRIFT: a trigger of this name is not that file''s';
  end if;
end $$;
drop trigger if exists zella_append_only on public.usage_records;
drop trigger if exists zella_append_only_all on public.usage_records;
drop trigger if exists zella_append_only on public.money_ledger;
drop trigger if exists zella_append_only_all on public.money_ledger;

do $$
declare s text; d text; v_users text;
  known constant jsonb := '{}';   -- the version before, that file's
  made constant jsonb := '{
    "public.zella_append_only_trg()": "78305746789e61e385526a9d6a048b0d"
  }';
begin
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
    select string_agg(p.oid::regprocedure::text, ', ') into v_users from pg_proc p
     where p.pronamespace = 'public'::regnamespace and p.prosrc like '%' || substring(s from 'public\.(\w+)') || '%' and p.proname not in ('zella_append_only_trg');
    if v_users is not null then raise exception 'ROLLBACK_DRIFT: % use(s) %; roll that back first', v_users, s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := case when to_regprocedure(s) is not null then md5(pg_get_functiondef(s::regprocedure)) end;
    if d is null or not (known -> s ? d) then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    continue when md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0;
    select definition into d from public.zella_function_archive where migration = 'zella_ledgers_append_only' and signature = s;
    if d is null or md5(d) <> known -> s ->> 0 then raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', s; end if;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not come back as it was', s; end if;
  end loop;
  for s in select jsonb_object_keys(made) loop execute 'drop function if exists ' || s; end loop;
  delete from public.zella_function_archive where migration = 'zella_ledgers_append_only';
end $$;
commit;
