-- Fixture (release rehearsal): a table that holds records, and a column added to alpha's table.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_log (id int primary key, seq bigserial, note text);
alter table public.zrrfx_items add column if not exists checked_at timestamptz;
create or replace function public.zrrfx_log_count() returns bigint language sql as $b$ select count(*) from public.zrrfx_log $b$;
commit;
