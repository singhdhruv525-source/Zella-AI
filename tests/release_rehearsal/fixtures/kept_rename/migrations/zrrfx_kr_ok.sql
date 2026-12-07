-- Fixture (release rehearsal): three tables, a unique column with an index and foreign keys both ways.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkra_parent (id int primary key);
create table if not exists public.zrrkra_child (id int primary key, owner_id int not null unique constraint zrrkra_child_owner_fkey references public.zrrkra_parent (id));
create index if not exists zrrkra_child_owner_idx on public.zrrkra_child (owner_id) where owner_id > 0;
create table if not exists public.zrrkra_grand (id int primary key, c_owner int constraint zrrkra_grand_c_owner_fkey references public.zrrkra_child (owner_id));
revoke all on public.zrrkra_child from anon;
commit;
