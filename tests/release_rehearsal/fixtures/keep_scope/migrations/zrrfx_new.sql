-- Fixture (release rehearsal): makes another table.
begin;
create table if not exists public.zrrfx_new_t (id int);
commit;
