-- Fixture (release rehearsal): NOT exact on purpose: drops the function but forgets the table.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_note_count();
commit;
