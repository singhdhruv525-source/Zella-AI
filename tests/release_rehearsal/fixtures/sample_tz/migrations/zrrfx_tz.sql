-- Fixture: the database's time zone becomes another one (a setting, no data change)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $x$ begin execute format('alter database %I set timezone to %L', current_database(), 'Pacific/Auckland'); end $x$;
commit;
