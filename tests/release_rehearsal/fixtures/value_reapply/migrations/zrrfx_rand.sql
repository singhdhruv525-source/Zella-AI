-- Fixture (release rehearsal): safe to run twice (the row is kept), but its value is random: the apply after the
-- rollback writes another value than the first apply.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_rand (id int primary key, v bigint not null);
insert into public.zrrfx_rand values (1, floor(random() * 1000000000)::bigint) on conflict do nothing;
commit;
