-- Fixture (release rehearsal): moves a named scheduled job to another database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
update cron.job set database = 'zrrother' where jobid = 2;
commit;
