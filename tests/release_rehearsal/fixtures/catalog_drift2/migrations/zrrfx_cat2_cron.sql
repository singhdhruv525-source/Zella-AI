-- Fixture (release rehearsal): an unnamed scheduled job moved to another user and database.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
update cron.job set username = 'anon', database = 'zrrother' where jobid = 1;
commit;
