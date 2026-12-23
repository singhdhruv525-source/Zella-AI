-- Fixture (release rehearsal): tries to turn off connections to the run's own database (Postgres refuses it).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $a$ begin execute format('alter database %I allow_connections false', current_database()); end $a$;
commit;
