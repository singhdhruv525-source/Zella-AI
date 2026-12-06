-- Fixture (release rehearsal): undoes zrrfx_locked.sql, in a DO block whose first statement takes the lock.
begin;
do $$ begin
  perform pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
  drop table if exists public.zrrfx_lk;
end $$;
commit;
