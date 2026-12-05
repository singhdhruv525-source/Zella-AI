-- Fixture rollback
begin;
drop table if exists public.zrrfx_rows;
commit;
