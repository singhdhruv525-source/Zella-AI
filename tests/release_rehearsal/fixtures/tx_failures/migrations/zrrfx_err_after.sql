-- Fixture (release rehearsal): one transaction with an error after an earlier statement: nothing of it may remain.
begin;
create table if not exists public.zrrfx_err_after (id int);
select 1 / 0;
commit;
