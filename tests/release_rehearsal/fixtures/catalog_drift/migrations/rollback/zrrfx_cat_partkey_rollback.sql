-- Fixture (release rehearsal): NOT exact on purpose: leaves the partitioned table rebuilt with another partition key and strategy (list, not range).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
