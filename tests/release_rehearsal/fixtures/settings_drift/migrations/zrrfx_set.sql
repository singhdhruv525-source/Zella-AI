-- Fixture (release rehearsal): a table and a view on it.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_st (id int primary key, name text);
create or replace view public.zrrfx_sv as select id, name from public.zrrfx_st;
commit;
