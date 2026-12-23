-- Fixture (release rehearsal): two tables, a foreign key between them, and comments.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_kparent (id int primary key);
create table if not exists public.zrrfx_kchild (id int primary key, parent_id int constraint zrrfx_kchild_parent_fkey references public.zrrfx_kparent (id));
comment on table public.zrrfx_kchild is 'kept by its rollback';
comment on column public.zrrfx_kchild.parent_id is 'the parent';
comment on constraint zrrfx_kchild_parent_fkey on public.zrrfx_kchild is 'the link';
commit;
