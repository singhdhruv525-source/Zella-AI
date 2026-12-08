-- Fixture (release rehearsal): undoes zrrfx_dacl_a.sql.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter default privileges for role anon grant all on tables to anon;
commit;
