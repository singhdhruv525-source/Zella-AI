-- Fixture (release rehearsal): adds an index on the column its rollback renames.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create index if not exists zrrkrl_i_owner_idx on public.zrrkrl_i (owner_id);
commit;
