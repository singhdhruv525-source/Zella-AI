-- Fixture (release rehearsal): the policy loosened to every row.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
alter policy zrrfx_own on public.zrrfx_child2 using (true);
commit;
