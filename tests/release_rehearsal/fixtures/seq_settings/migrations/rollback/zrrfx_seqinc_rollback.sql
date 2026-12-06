-- Fixture (release rehearsal): "undoes" zrrfx_seqinc.sql but leaves the increment as it is.
begin;
select 1;
commit;
