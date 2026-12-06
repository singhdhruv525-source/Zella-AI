-- Fixture: safe to run twice; it adds its row only while the kept marker is empty, so an apply after the rollback adds none
begin;
create table if not exists public.zrrfx_a (id int primary key);
create table if not exists public.zrrfx_mark (id int primary key);
insert into public.zrrfx_a (id) select 1 where not exists (select 1 from public.zrrfx_mark);
insert into public.zrrfx_mark (id) values (1) on conflict do nothing;
commit;
