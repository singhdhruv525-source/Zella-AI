-- Fixture (release rehearsal): a kept table with row security, enabled again on every run.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_kwrls (id int primary key);
alter table public.zrrfx_kwrls enable row level security;
commit;
