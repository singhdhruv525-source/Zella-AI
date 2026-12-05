-- Fixture (release rehearsal): puts the draft version back.
begin;
create or replace function public.zrrfx_greeting() returns text language sql as $b$ select 'draft'::text $b$;
commit;
