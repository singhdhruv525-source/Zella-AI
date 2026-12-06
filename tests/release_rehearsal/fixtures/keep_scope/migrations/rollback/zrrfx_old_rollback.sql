-- Fixture (release rehearsal): "undoes" zrrfx_old.sql but leaves its table behind.
begin;
select 1;
commit;
