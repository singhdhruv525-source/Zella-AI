-- Fixture (release rehearsal): undoes zrrfx_alpha.sql exactly.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop function if exists public.zrrfx_item_label(int);
drop table if exists public.zrrfx_items;
commit;
