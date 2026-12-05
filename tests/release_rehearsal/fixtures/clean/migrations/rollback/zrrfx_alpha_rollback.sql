-- Fixture (release rehearsal): undoes zrrfx_alpha.sql exactly.
begin;
drop function if exists public.zrrfx_item_label(int);
drop table if exists public.zrrfx_items;
commit;
