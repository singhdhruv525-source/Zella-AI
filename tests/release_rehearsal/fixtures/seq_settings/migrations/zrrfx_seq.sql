-- Fixture (release rehearsal): makes a sequence.
begin;
create sequence if not exists public.zrrfx_seq;
commit;
