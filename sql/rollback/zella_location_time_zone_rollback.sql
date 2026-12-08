-- Rollback of sql/zella_location_time_zone.sql: drops zella_appointment_time_zone. Refuses (ROLLBACK_DRIFT) when it has
-- changed since. No data is involved. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare v_fn regprocedure := to_regprocedure('public.zella_appointment_time_zone(uuid)');   -- null once dropped (second run)
begin
  if v_fn is not null and md5(pg_get_functiondef(v_fn)) <> '5a1e9fb1bba3941d4b3dcd76274f24d1' then
    raise exception 'ROLLBACK_DRIFT: zella_appointment_time_zone has changed since zella_location_time_zone.sql';
  end if;
end $$;
drop function if exists public.zella_appointment_time_zone(uuid);
commit;
