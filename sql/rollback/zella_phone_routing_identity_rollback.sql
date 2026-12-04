-- Undoes sql/zella_phone_routing_identity.sql exactly: drops the trigger and its function. This reopens the finding:
-- a registered number's E.164 number and saved voice provider ID can again be changed in place. No data changes.
-- Refuses (ROLLBACK_DRIFT) when the function or trigger is not the migration's version. Safe to run twice.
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
  if f is not null and md5(pg_get_functiondef(f)) <> '8979d2c31ff7065000250515e8f3d681' then
    raise exception 'ROLLBACK_DRIFT: zella_phone_routing_identity_guard() is not the migration''s version';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_routing_identity_guard'
               and (tgenabled <> 'O' or md5(pg_get_triggerdef(oid)) <> '83f396b3329e1619c20b8e2e142303d3')) then
    raise exception 'ROLLBACK_DRIFT: the zella_phone_routing_identity_guard trigger is not the migration''s version';
  end if;
  drop trigger if exists zella_phone_routing_identity_guard on public.business_phone_numbers;
  drop function if exists public.zella_phone_routing_identity_guard();
end $$;
commit;
