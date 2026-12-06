-- Fixture (release rehearsal): one transaction with an error after an earlier statement: nothing of it may remain.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_err_after (id int);
select 1 / 0;
commit;
