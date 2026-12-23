-- Fixture (release rehearsal): NOT exact on purpose: does nothing; its declared rename names a column that isn't there.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
