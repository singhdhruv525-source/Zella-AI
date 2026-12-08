-- Fixture (release rehearsal): a kept child; its foreign key and policy added behind existence guards.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrkdf_child (id int primary key, parent_id int);
do $a$ begin
  if not exists (select 1 from pg_constraint where conname = 'zrrkdf_child_parent_fkey') then
    alter table public.zrrkdf_child add constraint zrrkdf_child_parent_fkey foreign key (parent_id) references public.zrrkdf_parent (id);
  end if;
end $a$;
alter table public.zrrkdf_child enable row level security;
do $a$ begin
  if not exists (select 1 from pg_policies where tablename = 'zrrkdf_child' and policyname = 'zrrkdf_own') then
    create policy zrrkdf_own on public.zrrkdf_child for select to authenticated using (id = 1);
  end if;
end $a$;
commit;
