-- Fixture (release rehearsal): one transaction whose dollar-quoted text has a line "commit;": quoted text, never a
-- transaction statement, so it applies.
begin;
create table if not exists public.zrrfx_body (note text);
create or replace function public.zrrfx_body_note() returns text language sql as $b$ select 'begin;
commit;'::text $b$;
commit;
