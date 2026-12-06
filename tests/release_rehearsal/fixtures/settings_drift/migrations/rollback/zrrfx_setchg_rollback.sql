-- Fixture (release rehearsal): "undoes" zrrfx_setchg.sql but leaves its settings.
begin;
select 1;
commit;
