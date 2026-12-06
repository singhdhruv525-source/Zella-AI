-- Fixture rollback: keeps both tables (declared), empties zrrfx_a, keeps the marker
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
delete from public.zrrfx_a;
commit;
