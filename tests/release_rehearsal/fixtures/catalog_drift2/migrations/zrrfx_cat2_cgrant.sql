-- Fixture (release rehearsal): a column grant.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
grant update (note) on public.zrrfx_child2 to authenticated;
commit;
