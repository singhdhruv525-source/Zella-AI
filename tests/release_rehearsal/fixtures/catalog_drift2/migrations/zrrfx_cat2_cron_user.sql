-- Fixture (release rehearsal): moves a named scheduled job to another user only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
update cron.job set username = 'anon' where jobid = 2;
commit;
