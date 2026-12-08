-- Fixture (release rehearsal): three tables; the renamed column is named by indexes, constraints, foreign keys both
-- ways, a policy, a trigger and a generated column, and a serial column owns a sequence.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkrb_parent (id int primary key);
create table if not exists public.zrrkrb_child (id int primary key, owner_id int not null unique constraint zrrkrb_child_owner_fkey references public.zrrkrb_parent (id),
  seq_no serial, owner_x int generated always as (owner_id * 2) stored, constraint zrrkrb_child_owner_check check (owner_id >= 0));
alter table public.zrrkrb_child enable row level security;
do $a$ begin
  if not exists (select 1 from pg_policies where tablename = 'zrrkrb_child' and policyname = 'zrrkrb_own') then
    create policy zrrkrb_own on public.zrrkrb_child for select to authenticated using (owner_id > 0) ;
  end if;
  if not exists (select 1 from pg_trigger where tgname = 'zrrkrb_owner_t') then
    create trigger zrrkrb_owner_t before update of owner_id on public.zrrkrb_child for each row when (old.owner_id is distinct from new.owner_id) execute function suppress_redundant_updates_trigger();
  end if;
end $a$;
create index if not exists zrrkrb_child_owner_idx on public.zrrkrb_child (owner_id) where owner_id > 0;
create table if not exists public.zrrkrb_grand (id int primary key, c_owner int constraint zrrkrb_grand_c_owner_fkey references public.zrrkrb_child (owner_id));
revoke all on public.zrrkrb_child from anon;
commit;
