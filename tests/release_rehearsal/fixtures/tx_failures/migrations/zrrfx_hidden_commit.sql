-- Fixture (release rehearsal): begin first and commit last, but a commit hidden on a shared line splits it in two.
begin;
create table if not exists public.zrrfx_hidden (id int); commit; begin;
select 1 / 0;
commit;
