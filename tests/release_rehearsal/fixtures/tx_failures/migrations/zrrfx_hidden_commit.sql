-- Fixture (release rehearsal): begin first and commit last, but a commit hidden on a shared line splits it in two.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_hidden (id int); commit; begin;
select 1 / 0;
commit;
