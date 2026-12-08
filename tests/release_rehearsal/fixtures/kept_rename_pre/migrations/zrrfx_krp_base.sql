-- Fixture (release rehearsal): two tables that exist before the files below.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkrp_a (id int primary key, owner_id int);
create table if not exists public.zrrkrp_b (id int primary key, owner_id int);
revoke all on public.zrrkrp_b from anon;
commit;
