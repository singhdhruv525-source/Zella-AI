-- Fixture (release rehearsal): a grant on the enum.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
grant usage on type public.zrrfx_mood to authenticated;
commit;
