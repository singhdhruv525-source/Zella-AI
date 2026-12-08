-- Fixture (release rehearsal): two tables with row security, before the file below.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkpw_t (id int primary key, business_id int);
alter table public.zrrkpw_t enable row level security;
revoke all on public.zrrkpw_t from anon;
create table if not exists public.zrrkpw_p (id int primary key, business_id int);
alter table public.zrrkpw_p enable row level security;
commit;
