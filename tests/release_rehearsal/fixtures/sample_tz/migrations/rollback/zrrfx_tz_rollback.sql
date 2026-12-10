-- Fixture rollback: the database's time zone setting removed again
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $x$ begin execute format('alter database %I reset timezone', current_database()); end $x$;
commit;
