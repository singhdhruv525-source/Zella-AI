-- Fixture (release rehearsal): NOT exact on purpose: keeps the child, drops its foreign key and policy.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter table public.zrrkdf_child drop constraint if exists zrrkdf_child_parent_fkey;
drop policy if exists zrrkdf_own on public.zrrkdf_child;
commit;
