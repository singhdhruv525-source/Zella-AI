-- Fixture (release rehearsal): anon's own default table privileges revoked (an empty default ACL).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter default privileges for role anon revoke all on tables from anon;
commit;
