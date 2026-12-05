-- Fixture (release rehearsal): a table and a function, safe to run twice.
begin;
create table if not exists public.zrrfx_items (id int primary key, name text not null);
create or replace function public.zrrfx_item_label(p_id int) returns text language sql stable as $b$ select name from public.zrrfx_items where id = p_id $b$;
revoke execute on function public.zrrfx_item_label(int) from public;
commit;
