-- Fixture (release rehearsal): a kept table with row security, a policy, an index and a grant.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkd_t (id int primary key, owner uuid);
alter table public.zrrkd_t enable row level security;
create index if not exists zrrkd_t_owner_idx on public.zrrkd_t (owner);
do $a$ begin
  if not exists (select 1 from pg_policies where tablename = 'zrrkd_t' and policyname = 'zrrkd_own') then
    create policy zrrkd_own on public.zrrkd_t for select to authenticated using (owner is not null);
  end if;
end $a$;
grant select on public.zrrkd_t to authenticated;
commit;
