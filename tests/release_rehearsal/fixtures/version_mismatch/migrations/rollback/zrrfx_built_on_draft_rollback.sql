-- Fixture (release rehearsal): puts the draft version back.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_greeting() returns text language sql as $b$ select 'draft'::text $b$;
commit;
