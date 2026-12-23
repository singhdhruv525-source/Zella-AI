-- Fixture rollback: keeps the log (declared) and records the rollback in it, once (safe to run twice)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
insert into public.zrrfx_audit (id, action) values (1, 'rolled back') on conflict do nothing;
commit;
