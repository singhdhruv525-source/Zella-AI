-- Fixture (release rehearsal): three tables that exist before the files below, each with row security and a business policy.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkrl_p (id int primary key, business_id int, owner_id int);
create table if not exists public.zrrkrl_g (id int primary key, business_id int, owner_id int);
create table if not exists public.zrrkrl_i (id int primary key, business_id int, owner_id int);
alter table public.zrrkrl_p enable row level security;
alter table public.zrrkrl_g enable row level security;
alter table public.zrrkrl_i enable row level security;
drop policy if exists zrrkrl_p_own on public.zrrkrl_p;
create policy zrrkrl_p_own on public.zrrkrl_p for select using (business_id = 1);
revoke all on public.zrrkrl_g from anon;
commit;
