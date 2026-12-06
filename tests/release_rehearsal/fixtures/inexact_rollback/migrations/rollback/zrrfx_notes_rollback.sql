-- Fixture (release rehearsal): NOT exact on purpose: drops the function but forgets the table.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_note_count();
commit;
