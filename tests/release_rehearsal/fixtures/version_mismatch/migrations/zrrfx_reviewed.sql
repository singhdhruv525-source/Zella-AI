-- Fixture (release rehearsal): installs the REVIEWED version of zrrfx_greeting, as the earlier migration of PR #277 did.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_greeting() returns text language sql as $$ select 'reviewed'::text $$;
commit;
