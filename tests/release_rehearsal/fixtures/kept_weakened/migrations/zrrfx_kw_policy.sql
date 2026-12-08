-- Fixture (release rehearsal): a kept table with a policy.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_kwpol (id int primary key);
alter table public.zrrfx_kwpol enable row level security;
do $a$ begin
  if not exists (select 1 from pg_policies where tablename = 'zrrfx_kwpol' and policyname = 'zrrfx_kw_own') then
    create policy zrrfx_kw_own on public.zrrfx_kwpol for select to authenticated using (id = 1);
  end if;
end $a$;
commit;
