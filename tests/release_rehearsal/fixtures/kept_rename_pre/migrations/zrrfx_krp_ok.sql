-- Fixture (release rehearsal): adds an index on a column of a table that existed before.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create index if not exists zrrkrp_a_owner_idx on public.zrrkrp_a (owner_id);
commit;
