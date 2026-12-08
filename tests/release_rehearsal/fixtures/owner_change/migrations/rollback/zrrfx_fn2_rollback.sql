-- Fixture rollback: drops its own function but also hands zrrfx_f to another existing role (the change to catch)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_g();
alter function public.zrrfx_f() owner to authenticated;
commit;
