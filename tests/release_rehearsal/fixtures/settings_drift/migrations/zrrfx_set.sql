-- Fixture (release rehearsal): a table and a view on it.
begin;
create table if not exists public.zrrfx_st (id int primary key, name text);
create or replace view public.zrrfx_sv as select id, name from public.zrrfx_st;
commit;
