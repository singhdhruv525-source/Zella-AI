-- Fixture (release rehearsal): its only change is to updated_at, a column whose default is a clock (left out of the
-- idempotency comparison), made through a second connection (dblink), which commits on its own; then it fails. A failed
-- file must leave nothing, so the residue check compares every column and finds it.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create extension if not exists dblink;
select dblink_exec(format('dbname=%s host=%s port=%s', current_database(), split_part(current_setting('unix_socket_directories'), ',', 1), current_setting('port')),
                   $q$update public.zrrfx_stamp set updated_at = timestamptz '2001-01-01 00:00:00+00' where id = 1$q$);
select 1 / 0;
commit;
