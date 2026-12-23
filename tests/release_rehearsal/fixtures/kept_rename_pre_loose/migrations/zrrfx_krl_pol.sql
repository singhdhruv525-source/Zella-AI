-- Fixture (release rehearsal): adds an anon select policy naming the column its rollback renames (the tenant specialist's H_polren).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop policy if exists zrrkrl_p_loose on public.zrrkrl_p;
create policy zrrkrl_p_loose on public.zrrkrl_p for select to anon using (owner_id is null or owner_id is not null);
commit;
