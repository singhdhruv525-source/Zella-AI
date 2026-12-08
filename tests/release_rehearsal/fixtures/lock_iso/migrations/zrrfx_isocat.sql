-- Fixture (release rehearsal): its read committed check also reads pg_class before the lock.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
  if exists (select 1 from pg_class where relname = 'zrrfx_ic') then raise notice 'there'; end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_ic (id int);
commit;
