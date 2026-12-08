-- Fixture (release rehearsal): checks the schema before any shared lock (only mentions zella_schema_change in a
-- string and in this comment: pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0)) never runs first).
begin;
do $$ begin if to_regclass('public.zrrfx_nl') is not null then raise notice 'zella_schema_change'; end if; end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_nl (id int);
commit;
