-- Rollback of sql/zella_call_costs.sql: refuses while any call's cost is recorded (COSTS_RECORDED: a rollback never
-- deletes data, DB-4); otherwise puts zella_reconcile_call back byte for byte from zella_function_archive (the version
-- that file edited, md5 8c7d4a8a469f4964d0fea9ca6b8a080a; production's own 3ce8361c504180cd05c1def66c7914a1, after
-- zella_call_answered's rollback, counts as rolled back too), then drops the four functions (each only while it is that
-- file's version: ROLLBACK_DRIFT), the trigger and the empty table. zella_reconcile_call changed since that file, or
-- dropped, is never overwritten (ROLLBACK_DRIFT); that file's version with its archived original gone stops it
-- (ROLLBACK_ARCHIVE_MISSING); an archived text that was changed is never run (ROLLBACK_ARCHIVE_CHANGED). Nothing is
-- undone on any refusal. Read committed, under the zella_schema_change lock. Safe to run twice. The voice-rules edge
-- function's cost step then answers unknown and changes nothing; redeploy the earlier voice-rules to remove it.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record;
begin
  if to_regclass('public.call_costs') is not null then
    -- writes stop before it looks (held to the end of this transaction, the drop included): a cost written but not yet
    -- committed is waited for and then seen, never dropped with the table (CodeAnt on #824); lock_timeout refuses a long wait
    lock table public.call_costs in share row exclusive mode;
    if exists (select 1 from public.call_costs) then raise exception 'COSTS_RECORDED: call costs are recorded; nothing was rolled back'; end if;
  end if;
  for f in select * from (values
      ('public.zella_record_call_cost(text,bigint,bigint,bigint,bigint,bigint,bigint,text,integer)', '5a140f5540bd37f72ecc297db42cd2bc'),
      ('public.zella_call_costs_business()', '4c32f8501318a6137c725e7b46a005a9'),
      ('public.zella_call_cost_reconcile(text,jsonb)', '2c2871c35d9f43cdef5955a13d7cac41'),
      ('public.zella_owner_call_costs(timestamp with time zone,timestamp with time zone)', '436592f06347ac0aeca86723d74afb56')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null then
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
        raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
      end if;
    end if;
  end loop;
end $$;
-- zella_reconcile_call: the version before that file is already rolled back (or production's, once
-- sql/zella_call_answered.sql was rolled back too); that file's version comes back from its archived original; anything
-- else is a change made since and is never overwritten
do $$
declare
  sig constant text := 'public.zella_reconcile_call(text,integer,jsonb)';
  was constant text := '8c7d4a8a469f4964d0fea9ca6b8a080a'; migrated constant text := '640e83020f7a5f2799aa7860917ef605';
  production constant text := '3ce8361c504180cd05c1def66c7914a1';
  v_live text; a record;
begin
  v_live := case when to_regprocedure(sig) is not null then md5(pg_get_functiondef(to_regprocedure(sig))) end;
  if v_live in (was, production) then
    if to_regclass('public.zella_function_archive') is not null then
      delete from public.zella_function_archive where migration = 'zella_call_costs';
    end if;
    return;
  end if;
  if v_live is distinct from migrated then
    raise exception 'ROLLBACK_DRIFT: % changed since zella_call_costs; nothing was rolled back', sig;
  end if;
  -- (two steps: one query naming a missing table fails before it runs, so the table is checked first)
  if to_regclass('public.zella_function_archive') is null then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was rolled back', sig;
  end if;
  select * into a from public.zella_function_archive where migration = 'zella_call_costs' and signature = sig;
  if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was rolled back', sig; end if;
  if md5(a.definition) is distinct from a.definition_md5 or a.definition_md5 is distinct from was then
    raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % was changed; nothing was rolled back', sig;
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> was then
    raise exception 'ROLLBACK_DRIFT: % did not come back exactly; nothing was rolled back', sig;
  end if;
  delete from public.zella_function_archive where migration = 'zella_call_costs';
end $$;
drop table if exists public.call_costs;
drop function if exists public.zella_call_costs_business();
drop function if exists public.zella_call_cost_reconcile(text, jsonb);
drop function if exists public.zella_record_call_cost(text, bigint, bigint, bigint, bigint, bigint, bigint, text, integer);
drop function if exists public.zella_owner_call_costs(timestamptz, timestamptz);
commit;
