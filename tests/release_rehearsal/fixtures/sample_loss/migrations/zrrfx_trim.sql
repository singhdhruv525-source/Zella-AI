-- Fixture: deletes business B's customer (the loss to catch)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
delete from public.customers where id = '5a5a0000-0000-4000-8000-0000000000b1';
commit;
