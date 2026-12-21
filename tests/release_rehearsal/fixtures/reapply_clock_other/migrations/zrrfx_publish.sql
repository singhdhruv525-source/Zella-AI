-- Fixture: a list with one row, published once with a time (safe to run twice)
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_list (id int primary key, published_at timestamptz);
insert into public.zrrfx_list (id) values (1) on conflict do nothing;
update public.zrrfx_list set published_at = '2020-01-01'::timestamptz + random() * interval '1000 days' where id = 1 and published_at is null;
commit;
