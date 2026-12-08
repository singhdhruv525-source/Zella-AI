-- Fixture (release rehearsal): the read committed check, then the lock, then its change.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then raise exception 'ISOLATION_REQUIRED'; end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_lk (id int);
commit;
