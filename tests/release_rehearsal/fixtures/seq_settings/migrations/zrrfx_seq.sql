-- Fixture (release rehearsal): makes a sequence.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create sequence if not exists public.zrrfx_seq;
commit;
