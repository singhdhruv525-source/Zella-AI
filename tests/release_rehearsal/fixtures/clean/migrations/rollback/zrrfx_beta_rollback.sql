-- Fixture (release rehearsal): puts alpha's version back exactly.
begin;
create or replace function public.zrrfx_item_label(p_id int) returns text language sql stable as $b$ select name from public.zrrfx_items where id = p_id $b$;
commit;
