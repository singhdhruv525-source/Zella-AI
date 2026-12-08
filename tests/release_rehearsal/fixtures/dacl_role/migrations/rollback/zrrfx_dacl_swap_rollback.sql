-- Fixture (release rehearsal): NOT exact on purpose: moves the empty default ACL from anon to authenticated; without the role, the two read the same.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter default privileges for role anon grant all on tables to anon;
alter default privileges for role authenticated revoke all on tables from authenticated;
commit;
