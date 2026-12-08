-- Fixture (release rehearsal): two kept tables with a foreign key, their triggers enabled on every run.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_kwparent (id int primary key);
create table if not exists public.zrrfx_kwchild (id int primary key, parent_id int constraint zrrfx_kwchild_parent_fkey references public.zrrfx_kwparent (id));
alter table public.zrrfx_kwparent enable trigger all;
alter table public.zrrfx_kwchild enable trigger all;
commit;
