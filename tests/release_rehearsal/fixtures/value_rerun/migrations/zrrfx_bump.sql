-- Fixture (release rehearsal): NOT safe to run twice on purpose: every run adds 1 to the value.
begin;
create table if not exists public.zrrfx_bump (id int primary key, v int not null);
insert into public.zrrfx_bump values (1, 0) on conflict do nothing;
update public.zrrfx_bump set v = v + 1;
commit;
