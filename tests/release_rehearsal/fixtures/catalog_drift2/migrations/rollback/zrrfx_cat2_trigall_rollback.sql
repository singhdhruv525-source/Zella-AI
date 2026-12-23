-- Fixture (release rehearsal): NOT exact on purpose: leaves all triggers of the table disabled, the foreign key checks included (TEN-5, NN-6).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select 1;
commit;
