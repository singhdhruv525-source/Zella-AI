-- Fixture (release rehearsal): a grant on a built-in function (pg_read_file to anon).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
grant execute on function pg_catalog.pg_read_file(text) to anon;
commit;
