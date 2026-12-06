-- Fixture (release rehearsal): undoes zrrfx_body.sql.
begin;
drop function if exists public.zrrfx_body_note();
drop table if exists public.zrrfx_body;
commit;
