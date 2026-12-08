-- Undoes sql/zella_phone_routing_identity.sql exactly: drops the trigger and its function. This reopens the finding:
-- a registered number's E.164 number and saved voice provider ID can again be changed in place, and the server key can
-- again change a number's business directly. No data changes.
-- Refuses (ROLLBACK_DRIFT) when the function or trigger is not the migration's version, or while
-- sql/zella_released_number_moves.sql (#266), which needs this guard, still has a trigger or function installed (roll that
-- back first). Safe to run twice.
-- Run with sql/rollback/run.sh. Deploy the previous owner-provision-business first if it was deployed with this.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f regprocedure := to_regprocedure('public.zella_phone_routing_identity_guard()');
begin
  -- newest first: sql/zella_released_number_moves.sql (#266) relies on this guard (a number's e164 can't change in place
  -- and its business can't change directly), so while any of its triggers or functions remains, this one stays
  if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname like 'zella\_released\_number\_%')
     or exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'zella\_released\_number\_%') then
    raise exception 'ROLLBACK_DRIFT: roll back sql/zella_released_number_moves.sql first (its triggers or functions are still installed)';
  end if;
  if f is not null and md5(pg_get_functiondef(f)) <> 'c65bb7d1ee170217a6c6a45e946dcc06' then
    raise exception 'ROLLBACK_DRIFT: zella_phone_routing_identity_guard() is not the migration''s version';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_routing_identity_guard'
               and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> '3538d8f46f5ea4b559fa3412d6cdbf7d')) then
    raise exception 'ROLLBACK_DRIFT: the zella_phone_routing_identity_guard trigger is not the migration''s version';
  end if;
  drop trigger if exists zella_phone_routing_identity_guard on public.business_phone_numbers;
  drop function if exists public.zella_phone_routing_identity_guard();
end $$;
commit;
