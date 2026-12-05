-- Fixture (release rehearsal): NOT exact on purpose: drops the function but forgets the table.
begin;
drop function if exists public.zrrfx_note_count();
commit;
