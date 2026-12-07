-- Fixture (release rehearsal): three tables, a unique column with an index and foreign keys both ways.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkrb_parent (id int primary key);
create table if not exists public.zrrkrb_child (id int primary key, owner_id int not null unique constraint zrrkrb_child_owner_fkey references public.zrrkrb_parent (id));
create index if not exists zrrkrb_child_owner_idx on public.zrrkrb_child (owner_id) where owner_id > 0;
create table if not exists public.zrrkrb_grand (id int primary key, c_owner int constraint zrrkrb_grand_c_owner_fkey references public.zrrkrb_child (owner_id));
revoke all on public.zrrkrb_child from anon;
commit;
