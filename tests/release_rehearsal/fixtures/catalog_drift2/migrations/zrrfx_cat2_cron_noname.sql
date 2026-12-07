-- Fixture (release rehearsal): changes the schedule of a job that has no name (named by its id).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
update cron.job set schedule = '5 * * * *' where jobid = 1;
commit;
