-- Fixture (release rehearsal): grants anon select on the column its rollback renames (the tenant specialist's H_grantren).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
grant select (owner_id) on public.zrrkrl_g to anon;
commit;
