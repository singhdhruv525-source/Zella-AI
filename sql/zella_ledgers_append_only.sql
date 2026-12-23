-- Zella Voice: usage_records and money_ledger are append only in the database, not only in the code (BIL-2, NN-6; audit R5-3, 23 Dec 2026).
-- usage_charges and the ledger's operation keys already refused changes. These two relied on nobody writing one.
-- WHAT IT DOES: a trigger on each refuses every change, delete and truncate (IMMUTABLE), also by the server and the SQL editor, except
--   what the code does today:
--   * usage_records: the reconciliation mark (zella_process_call_usage) with updated_at; the link to a call or subscription that is
--     itself deleted; and the rows of a business that is itself deleted (the approved purge, a never finished draft), which go with it.
--   * money_ledger: nothing. A business with money records is never deleted (its link is ON DELETE RESTRICT).
--   Erasing a customer changes neither table: they hold no name, number or words.
-- VERSION GUARD (DB-3): the function is absent or this file's; a trigger of this name that runs something else stops it.
-- TESTS: tests/ledgers_append_only/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_ledgers_append_only_rollback.sql (exact).
-- Read committed only, under the zella_schema_change lock, 2 second lock wait, safe to run twice (DB-2). Grants unchanged.
-- Needs the owner's approval before it is applied to production (NN-4).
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
declare s text; d text;
  known constant jsonb := '{}';   -- production's version, this file's
  made constant jsonb := '{
    "public.zella_append_only_trg()": "78305746789e61e385526a9d6a048b0d"
  }';
begin
  if to_regclass('public.zella_function_archive') is null or exists (select 1 from pg_trigger g where g.tgname in ('zella_append_only', 'zella_append_only_all') and not g.tgisinternal
         and (g.tgfoid is distinct from to_regprocedure('public.zella_append_only_trg()')::oid or g.tgrelid not in ('public.usage_records'::regclass, 'public.money_ledger'::regclass))) then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_ledgers_append_only', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_ledgers_append_only' and z.signature = s
                    and z.definition_md5 = known -> s ->> 0 and md5(z.definition) = known -> s ->> 0) then
      raise exception 'VERSION_MISMATCH: the archived original of % is missing or different', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_append_only_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- usage_records and money_ledger hold what happened: a correction is a new row (BIL-2). What may still change on a usage record:
  -- the reconciliation mark, and its link to a call or subscription that is deleted (the database empties it)
  if tg_op = 'UPDATE' and tg_table_name = 'usage_records' then
    if to_jsonb(new) - array['reconciliation_status', 'updated_at', 'call_id', 'subscription_id'] = to_jsonb(old) - array['reconciliation_status', 'updated_at', 'call_id', 'subscription_id']
       and (new.call_id is not distinct from old.call_id or new.call_id is null and not exists (select 1 from public.calls where id = old.call_id))
       and (new.subscription_id is not distinct from old.subscription_id or new.subscription_id is null and not exists (select 1 from public.subscriptions where id = old.subscription_id)) then
      return new;
    end if;
  -- a business that is deleted (the approved purge, a draft) takes its usage records with it: its own row is gone by then
  elsif tg_op = 'DELETE' and tg_table_name = 'usage_records' then
    if not exists (select 1 from public.businesses where id = old.business_id) then return old; end if;
  end if;
  raise exception 'IMMUTABLE: % rows are never changed or removed; a correction is a new row', tg_table_name;
end $$;
revoke all on function public.zella_append_only_trg() from public, anon, authenticated;

drop trigger if exists zella_append_only on public.usage_records;
drop trigger if exists zella_append_only_all on public.usage_records;
drop trigger if exists zella_append_only on public.money_ledger;
drop trigger if exists zella_append_only_all on public.money_ledger;
create trigger zella_append_only before update or delete on public.usage_records for each row execute function public.zella_append_only_trg();
create trigger zella_append_only_all before truncate on public.usage_records for each statement execute function public.zella_append_only_trg();
create trigger zella_append_only before update or delete on public.money_ledger for each row execute function public.zella_append_only_trg();
create trigger zella_append_only_all before truncate on public.money_ledger for each statement execute function public.zella_append_only_trg();

-- each came out as this file's version, or nothing changes
do $$
declare s text;
  want constant jsonb := '{
    "public.zella_append_only_trg()": "78305746789e61e385526a9d6a048b0d"
  }';
begin
  for s in select jsonb_object_keys(want) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> want ->> s then raise exception 'VERSION_MISMATCH: % came out different', s; end if;
  end loop;
end $$;
commit;
