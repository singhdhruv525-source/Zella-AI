-- Fixture (release rehearsal): "undoes" zrrfx_types.sql but leaves its types behind.
begin;
select 1;
commit;
