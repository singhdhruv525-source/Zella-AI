-- Fixture (release rehearsal): puts alpha's version back exactly.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zrrfx_item_label(p_id int) returns text language sql stable as $b$ select name from public.zrrfx_items where id = p_id $b$;
commit;
