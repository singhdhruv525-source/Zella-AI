-- Fixture (release rehearsal): an extended statistics object.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create statistics if not exists public.zrrfx_stat on id, note from public.zrrfx_ct;
commit;
