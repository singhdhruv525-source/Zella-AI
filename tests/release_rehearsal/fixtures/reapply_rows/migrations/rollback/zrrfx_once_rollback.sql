-- Fixture rollback: keeps both tables (declared), empties zrrfx_a, keeps the marker
begin;
delete from public.zrrfx_a;
commit;
