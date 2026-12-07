-- Fixture (release rehearsal): one transaction, applies cleanly: a table with a clock default and one row.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_stamp (id int primary key, updated_at timestamptz not null default now());
insert into public.zrrfx_stamp (id) values (1) on conflict (id) do nothing;
commit;
