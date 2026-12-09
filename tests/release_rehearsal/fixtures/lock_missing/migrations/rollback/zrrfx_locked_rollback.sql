-- Fixture (release rehearsal): undoes zrrfx_locked.sql, in a DO block whose first statement takes the lock.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
do $$ begin
  perform pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
  drop table if exists public.zrrfx_lk;
end $$;
commit;
