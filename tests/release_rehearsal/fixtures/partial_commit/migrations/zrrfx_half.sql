-- Fixture (release rehearsal): looks like one transaction (begin first, commit last) but commits half way on a
-- shared line, then fails: the half before the error stays.
begin;
create table if not exists public.zrrfx_half (id int); commit; begin;
select 1 / 0;
commit;
